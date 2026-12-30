import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:first1/features/store/domain/catalog.dart';
import 'package:first1/features/store/data/catalog_repository.dart';
import 'package:first1/features/store/data/device_repository.dart';
import 'package:first1/features/store/domain/store_matching.dart';
import 'package:first1/main.dart';
import 'package:first1/features/store/presentation/store_view_model.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class MemoryCatalog extends CatalogRepository {
  String source = File('test/fixtures/catalog.json').readAsStringSync();
  @override
  Future<Catalog> load() async => Catalog.parse(source);
}

typedef Reading = ({Fix? fix, String status});
const good = (fix: (lat: 35.0, lon: 139.0, accuracy: 8.0), status: 'ok');

class FakeDevice extends DeviceRepository {
  String grant = 'fine';
  bool service = true;
  int calls = 0;
  String? opened;
  String openResult = 'opened';
  Future<Reading>? next;
  @override
  Future<String> permission({bool request = false}) async => grant;
  @override
  Future<bool> enabled() async => service;
  @override
  Future<void> cancel(int generation) async {}
  @override
  Future<Reading> locate(int generation) async {
    calls++;
    return next ?? Future.value(good);
  }

  @override
  Future<String> open(String url) async {
    opened = url;
    return openResult;
  }
}

void main() {
  late FakeDevice device;
  late MemoryCatalog repo;
  late ProviderContainer container;
  late StoreViewModel vm;
  var now = DateTime.utc(2026, 12, 29);
  setUp(() {
    device = FakeDevice();
    repo = MemoryCatalog();
    now = DateTime.utc(2026, 12, 29);
    container = ProviderContainer(
      overrides: [
        deviceProvider.overrideWithValue(device),
        repositoryProvider.overrideWithValue(repo),
        clockProvider.overrideWithValue(CatalogClock(() => now)),
      ],
    );
    vm = container.read(storeProvider.notifier);
  });
  tearDown(() => container.dispose());
  test('ignore a location result after provider disposal', () async {
    final delayed = Completer<Reading>();
    device.next = delayed.future;
    final pending = vm.refresh();
    await Future<void>.delayed(Duration.zero);
    expect(device.calls, 1);
    container.invalidate(storeProvider);
    delayed.complete(good);
    await pending;
    expect(container.read(storeProvider).phase, Phase.loading);
  });

  test('compare candidate lists by contents and include notices', () async {
    final store = (await repo.load()).byId.values.single;
    final a = StoreState(Phase.candidates, candidates: [store]);
    final b = StoreState(Phase.candidates, candidates: [store]);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(
      const StoreState(Phase.off),
      isNot(
        const StoreState(Phase.off, notice: StoreNotice.openSettingsManually),
      ),
    );
  });

  testWidgets('link failure changes the notice while preserving detail', (
    tester,
  ) async {
    device.openResult = 'noHandler';
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const MainApp()),
    );
    await tester.pumpAndSettle();
    final title = find.text(container.read(storeProvider).store!.name);
    final before = tester.widget(title);
    await tester.tap(find.text('Instagram投稿'));
    await tester.pumpAndSettle();
    expect(container.read(storeProvider).notice, StoreNotice.noHandler);
    expect(find.text('開けるアプリがありません'), findsOneWidget);
    expect(tester.widget(title), same(before));
    await tester.pumpWidget(const SizedBox());
    vm.background();
  });

  test('permission and service failures never call locate', () async {
    for (final (grant, phase) in [
      ('denied', Phase.denied),
      ('blocked', Phase.appSettings),
      ('coarse', Phase.appSettings),
    ]) {
      device.grant = grant;
      await vm.refresh();
      expect(container.read(storeProvider).phase, phase);
    }
    device.grant = 'fine';
    device.service = false;
    await vm.refresh();
    expect(container.read(storeProvider).phase, Phase.off);
    expect(device.calls, 0);
  });
  test('discard old fix after a new generation', () async {
    final delayed = Completer<Reading>();
    device.next = delayed.future;
    final old = vm.refresh();
    await Future<void>.delayed(Duration.zero);
    device.next = null;
    await vm.refresh();
    delayed.complete((fix: null, status: 'timeout'));
    await old;
    expect(container.read(storeProvider).store?.id, 'demo-a');
  });
  test(
    'whole catalog corruption, clock, expiry, timeout and zero candidates',
    () async {
      final source = repo.source;
      repo.source = '{}';
      await vm.refresh();
      expect(container.read(storeProvider).phase, Phase.corrupt);
      repo.source = source;
      now = DateTime.utc(2025);
      await vm.refresh();
      expect(container.read(storeProvider).phase, Phase.clock);
      now = DateTime.utc(2028);
      await vm.refresh();
      expect(container.read(storeProvider).phase, Phase.expired);
      now = DateTime.utc(2026, 12, 29);
      container.read(clockProvider).reset();
      device.next = Future.value((fix: null, status: 'timeout'));
      await vm.refresh();
      expect(container.read(storeProvider).phase, Phase.unavailable);
      device.next = Future.value((
        fix: (lat: 0.0, lon: 0.0, accuracy: 5.0),
        status: 'ok',
      ));
      await vm.refresh();
      expect(container.read(storeProvider).phase, Phase.empty);
    },
  );
  testWidgets(
    'select a floor and reopen the same store after an external link',
    (tester) async {
      final m = jsonDecode(repo.source);
      m['stores'][0]['exclusive'] = false;
      m['stores'].add({
        ...m['stores'][0],
        'id': 'second',
        'floor': '2階',
        'dish': null,
        'postUrl': 'https://www.instagram.com/p/second/',
      });
      repo.source = jsonEncode(m);
      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const MainApp()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('2階'));
      await tester.pump();
      expect(find.text('看板メニューは未登録'), findsOneWidget);
      await tester.tap(find.text('Instagram投稿'));
      await tester.pump();
      expect(device.opened, 'https://www.instagram.com/p/second/');
      vm.background();
      vm.resume();
      await tester.pumpAndSettle();
      expect(find.text('直前に確認した店舗'), findsOneWidget);
      expect(device.calls, 1);
      vm.background();
      vm.resume();
      await tester.pumpAndSettle();
      expect(device.calls, 2);
      expect(find.textContaining('2階'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      vm.background();
    },
  );
}
