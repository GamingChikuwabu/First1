import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:first1/features/store/domain/catalog.dart';
import 'package:first1/features/store/data/catalog_repository.dart';
import 'package:first1/features/store/data/device_repository.dart';
import 'package:first1/features/store/domain/store_matching.dart';
import 'package:first1/features/store/domain/store_link.dart';
import 'package:first1/features/store/data/store_cache_repository.dart';
import 'package:first1/features/store/data/device_service.dart';
import 'package:first1/main.dart';
import 'package:first1/features/store/presentation/store_view_model.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryChannel extends DeviceService {
  String? payload;
  final calls = <String>[];
  Future<Object?>? write, delete, read;
  @override
  Future<Object?> call(String name, [Map<String, Object>? args]) async {
    calls.add(name);
    switch (name) {
      case 'readStoreCache':
        return read ??
            Future.value({
              'status': payload == null ? 'empty' : 'ok',
              'payload': payload,
            });
      case 'writeStoreCache':
        final status = await (write ?? Future.value('saved'));
        if (status == 'saved') payload = args!['payload'] as String;
        return status;
      case 'deleteStoreCache':
        final status = await (delete ?? Future.value('deleted'));
        if (status == 'deleted') payload = null;
        return status;
      default:
        throw StateError(name);
    }
  }
}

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
  final cancelled = <int>[];
  String? opened;
  String openResult = 'opened';
  Future<Reading>? next;
  @override
  Future<String> permission({bool request = false}) async => grant;
  @override
  Future<bool> enabled() async => service;
  @override
  Future<void> cancel(int generation) async {
    cancelled.add(generation);
  }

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
  late _MemoryChannel cache;
  late FakeDevice device;
  late MemoryCatalog repo;
  late ProviderContainer container;
  late StoreViewModel vm;
  var now = DateTime.utc(2026, 12, 29);
  setUp(() {
    cache = _MemoryChannel();
    device = FakeDevice();
    repo = MemoryCatalog();
    now = DateTime.utc(2026, 12, 29);
    container = ProviderContainer(
      overrides: [
        cacheProvider.overrideWithValue(StoreCacheRepository(cache)),
        deviceProvider.overrideWithValue(device),
        repositoryProvider.overrideWithValue(repo),
        clockProvider.overrideWithValue(CatalogClock(() => now)),
      ],
    );
    vm = container.read(storeProvider.notifier);
  });
  tearDown(() => container.dispose());
  StoreState current() => container.read(storeProvider);
  Future<void> flush() => Future<void>.delayed(Duration.zero);

  test(
    'location starts before cache, no details until saved, hit never rewrites',
    () async {
      final reading = Completer<Object?>(), writing = Completer<Object?>();
      cache.read = reading.future;
      cache.write = writing.future;
      final pending = vm.refresh();
      await flush();
      expect(device.calls, 1);
      expect(cache.calls, ['readStoreCache']);
      reading.complete({'status': 'empty', 'payload': null});
      await flush();
      expect(cache.calls.last, 'writeStoreCache');
      expect(current(), const StoreState(Phase.loading));
      writing.complete('saved');
      await pending;
      expect(current().store?.id, 'demo-a');
      cache.read = null;
      final hit = vm.refresh();
      expect(current(), const StoreState(Phase.loading));
      await hit;
      expect(current().store?.id, 'demo-a');
      expect(cache.calls, [
        'readStoreCache',
        'writeStoreCache',
        'readStoreCache',
      ]);
      vm.background();
      expect(current(), const StoreState(Phase.loading));
    },
  );

  test(
    'switch deletes before saving and leaving range deletes the last store',
    () async {
      final raw = jsonDecode(repo.source);
      raw['stores'].add({
        ...raw['stores'][0] as Map,
        'id': 'b',
        'buildingId': 'b',
        'lat': 35.001,
      });
      repo.source = jsonEncode(raw);
      await vm.refresh();
      cache.calls.clear();
      device.next = Future.value((
        fix: (lat: 35.001, lon: 139.0, accuracy: 8.0),
        status: 'ok',
      ));
      await vm.refresh();
      expect(cache.calls, [
        'readStoreCache',
        'deleteStoreCache',
        'writeStoreCache',
      ]);
      expect(current().store?.id, 'b');
      device.next = Future.value((
        fix: (lat: 36.0, lon: 139.0, accuracy: 8.0),
        status: 'ok',
      ));
      await vm.refresh();
      expect(current().phase, Phase.empty);
      expect(cache.payload, isNull);
    },
  );

  test('denied and off wait for deletion and prioritize I/O failure', () async {
    device.grant = 'denied';
    cache.read = Future.value({'status': 'corrupt', 'payload': null});
    final deleting = Completer<Object?>();
    cache.delete = deleting.future;
    final pending = vm.refresh();
    await flush();
    expect(current().phase, Phase.loading);
    expect(cache.calls.last, 'deleteStoreCache');
    deleting.complete('deleted');
    await pending;
    expect(current().phase, Phase.denied);
    device.grant = 'fine';
    device.service = false;
    cache.delete = Future.value('ioError');
    repo.source = '{}';
    await vm.refresh();
    expect(current().phase, Phase.saveFailed);
    expect(device.calls, 0);
  });

  test(
    'wrong flavor and changed dish are purged even without permission',
    () async {
      for (final change in ['flavor', 'dish']) {
        device.grant = 'fine';
        await vm.refresh();
        final data = jsonDecode(cache.payload!);
        if (change == 'flavor') {
          data['flavor'] = 'development';
        } else {
          data['store']['dish'] = 'old';
        }
        cache.payload = jsonEncode(data);
        device.grant = 'denied';
        await vm.refresh();
        expect(cache.payload, isNull);
        expect(current().phase, Phase.denied);
      }
    },
  );

  test('expiry during save deletes without showing details', () async {
    final writing = Completer<Object?>();
    cache.write = writing.future;
    final pending = vm.refresh();
    await flush();
    now = DateTime.utc(2027);
    writing.complete('saved');
    await pending;
    expect(current(), const StoreState(Phase.expired));
    expect(cache.calls.last, 'deleteStoreCache');
    expect(cache.payload, isNull);
  });

  test(
    'clock rollback hides details synchronously while deletion is pending',
    () async {
      await vm.refresh();
      final deleting = Completer<Object?>();
      cache.delete = deleting.future;
      now = DateTime.utc(2025);
      await vm.open(StoreLink.post);
      expect(current(), const StoreState(Phase.loading));
      expect(device.opened, isNull);
      deleting.complete('ioError');
      await flush();
      expect(current().phase, Phase.saveFailed);
    },
  );

  testWidgets('save failure offers a fresh location and save attempt', (
    tester,
  ) async {
    cache.write = Future.value('ioError');
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const MainApp()),
    );
    await tester.pumpAndSettle();
    expect(find.text('店舗情報を保存できませんでした'), findsOneWidget);
    expect(find.text('端末の空き容量を確認して再試行してください'), findsOneWidget);
    expect(current().store, isNull);
    cache.write = null;
    await tester.tap(find.text('再試行'));
    await tester.pumpAndSettle();
    expect(device.calls, 2);
    expect(current().phase, Phase.detail);
    vm.background();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'competitor expiry obtains a fresh fix before automatic promotion',
    (tester) async {
      final raw = jsonDecode(repo.source);
      raw['stores'].add({
        ...raw['stores'][0] as Map,
        'id': 'b',
        'buildingId': 'b',
        'validUntil': '2026-12-29T00:00:01Z',
      });
      repo.source = jsonEncode(raw);
      await vm.refresh();
      expect(current().phase, Phase.candidates);
      final location = Completer<Reading>();
      device.next = location.future;
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(device.calls, 2);
      expect(current(), const StoreState(Phase.loading));
      location.complete(good);
      await tester.pump();
      expect(current().phase, Phase.detail);
      expect(cache.calls.last, 'writeStoreCache');
      vm.background();
    },
  );

  test(
    'invalid catalog cancels the fix while the cache read is still pending',
    () async {
      repo.source = '{}';
      final reading = Completer<Object?>();
      cache.read = reading.future;
      device.next = Completer<Reading>().future;
      final pending = vm.refresh();
      await flush();
      expect(device.cancelled, [1]);
      reading.complete({'status': 'empty', 'payload': null});
      await pending;
      expect(current().phase, Phase.corrupt);
      expect(cache.calls, ['readStoreCache', 'deleteStoreCache']);
    },
  );

  test('background suppresses a late saved response', () async {
    final writing = Completer<Object?>();
    cache.write = writing.future;
    final pending = vm.refresh();
    await flush();
    expect(cache.calls.last, 'writeStoreCache');
    vm.background();
    writing.complete('saved');
    await pending;
    expect(current(), const StoreState(Phase.loading));
  });

  test('a competing store invalidates a previously unique hit before manual selection', () async {
    final raw = jsonDecode(repo.source);
    raw['stores'].add({
      ...raw['stores'][0] as Map,
      'id': 'b',
      'buildingId': 'b',
      'lat': 35.00021,
    });
    repo.source = jsonEncode(raw);
    device.next = Future.value((
      fix: (lat: 35.0, lon: 139.0, accuracy: 3.0),
      status: 'ok',
    ));
    await vm.refresh();
    expect(current().phase, Phase.detail);
    device.next = null;
    cache.calls.clear();
    await vm.refresh();
    expect(current().phase, Phase.candidates);
    vm.select('b');
    expect(current().store?.id, 'b');
    expect(cache.calls, ['readStoreCache', 'deleteStoreCache']);
    expect(cache.payload, isNull);
  });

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
      expect(cache.calls, ['readStoreCache']);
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
