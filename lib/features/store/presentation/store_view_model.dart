import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/acceptance_timing.dart';
import '../data/catalog_repository.dart';
import '../data/device_repository.dart';
import '../domain/catalog.dart';
import '../domain/store_matching.dart';
import '../domain/store_link.dart';

/// 店舗画面で使用する端末操作の窓口。
final deviceProvider = Provider((ref) => DeviceRepository());

/// 店舗台帳の取得元。
final repositoryProvider = Provider((ref) => CatalogRepository());

/// 掲載期限の判定に使用する時計。
final clockProvider = Provider((ref) => CatalogClock(DateTime.now));

/// 店舗検索の進行状況と表示内容を公開する。
final storeProvider = NotifierProvider<StoreViewModel, StoreState>(
  StoreViewModel.new,
);

/// 店舗画面で表示する案内または検索結果の種類。
enum Phase {
  loading,
  denied,
  appSettings,
  off,
  unavailable,
  empty,
  corrupt,
  expired,
  clock,
  candidates,
  detail,
}

/// 画面に補足表示する端末操作の失敗理由。
enum StoreNotice { noHandler, blocked, invalidLink, openSettingsManually }

/// 店舗画面の一時点の表示内容。
class StoreState {
  /// 現在の表示段階。
  final Phase phase;

  /// 選択画面の表示順に並べた店舗。
  final List<Store> candidates;

  /// 詳細を表示している店舗。
  final Store? store;

  /// 外部アプリから復帰して選択を復元したか。
  final bool restored;

  /// 操作に失敗したときの補足案内。
  final StoreNotice? notice;

  /// [phase] とその段階で必要な情報をまとめる。
  const StoreState(
    this.phase, {
    this.candidates = const [],
    this.store,
    this.restored = false,
    this.notice,
  });

  /// 表示中の店舗と候補の並びを含めて比較する。
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StoreState &&
          phase == other.phase &&
          store == other.store &&
          restored == other.restored &&
          notice == other.notice &&
          listEquals(candidates, other.candidates);

  /// 候補の順序を含む画面状態のハッシュ値。
  @override
  int get hashCode =>
      Object.hash(phase, store, restored, notice, Object.hashAll(candidates));
}

/// 測位と台帳の有効性を管理し、店舗画面の状態を決定する。
class StoreViewModel extends Notifier<StoreState> {
  late DeviceRepository _device;
  int _generation = 0;
  Catalog? _catalog;
  Fix? _fix;
  ({String id, int revision})? _external;
  Timer? _expiry;
  bool _away = false, _linkPending = false;

  /// 端末操作の依存先を購読し、破棄時に測位と期限監視を終了する。
  @override
  StoreState build() {
    final device = ref.watch(deviceProvider);
    _device = device;
    ref.onDispose(() {
      _expiry?.cancel();
      unawaited(device.cancel(_generation++));
      _catalog = null;
      _fix = null;
      _external = null;
      _linkPending = false;
    });
    return const StoreState(Phase.loading);
  }

  Future<Catalog?> _load() async {
    final timer = startMeasurement();
    try {
      final catalog = await ref.read(repositoryProvider).load();
      if (!ref.mounted) return null;
      return catalog;
    } catch (_) {
      return null;
    } finally {
      finishMeasurement('catalog', timer);
    }
  }

  /// [request] で権限要求、[restore] で直前の店舗の復元を指定して再検索する。
  Future<void> refresh({bool request = false, bool restore = false}) async {
    final old = _generation++;
    final generation = _generation;
    final saved = restore ? _external : null;
    _external = null;
    _linkPending = false;
    _expiry?.cancel();
    _fix = null;
    _catalog = null;
    state = const StoreState(Phase.loading);
    if (old > 0) await _device.cancel(old);
    if (!ref.mounted || generation != _generation) return;
    final loading = _load();
    final permissionTimer = startMeasurement();
    final permission = await _device.permission(request: request);
    if (!ref.mounted || generation != _generation) return;
    finishMeasurement('permission', permissionTimer);
    if (permission != 'fine') {
      state = StoreState(
        permission == 'denied' ? Phase.denied : Phase.appSettings,
      );
      return;
    }
    final enabled = await _device.enabled();
    if (!ref.mounted || generation != _generation) return;
    if (!enabled) {
      state = const StoreState(Phase.off);
      return;
    }
    // Start a fresh fix while the bundle is being decoded on cold starts.
    final pending = saved == null ? _device.locate(generation) : null;
    final catalog = await loading;
    if (!ref.mounted || generation != _generation) return;
    _catalog = catalog;
    if (!_usable()) {
      return _device.cancel(generation);
    }
    if (saved != null && saved.revision == catalog!.revision) {
      final s = catalog.byId[saved.id];
      final now = ref.read(clockProvider).evaluate(catalog);
      if (s != null && now != null && now.isBefore(s.validUntil)) {
        _showDetail(s, restored: true);
        _schedule(now);
        return;
      }
    }
    final result = await (pending ?? _device.locate(generation));
    if (!ref.mounted || generation != _generation) return;
    if (result.fix == null) {
      state = StoreState(switch (result.status) {
        'denied' => Phase.denied,
        'coarse' => Phase.appSettings,
        'off' => Phase.off,
        _ => Phase.unavailable,
      });
      return;
    }
    _fix = result.fix;
    _evaluate();
  }

  bool _usable() {
    final catalog = _catalog;
    if (catalog == null) {
      state = const StoreState(Phase.corrupt);
      return false;
    }
    final now = ref.read(clockProvider).evaluate(catalog);
    if (now == null) {
      state = const StoreState(Phase.clock);
      return false;
    }
    if (!catalog.byId.values.any((s) => now.isBefore(s.validUntil))) {
      state = const StoreState(Phase.expired);
      return false;
    }
    return true;
  }

  void _evaluate() {
    if (!_usable()) return;
    final catalog = _catalog!;
    final now = ref.read(clockProvider).evaluate(catalog);
    if (now == null) {
      state = const StoreState(Phase.clock);
      return;
    }
    final old = state.store;
    final fix = _fix;
    if (old != null && now.isBefore(old.validUntil)) {
      _schedule(now);
      return;
    }
    if (fix == null) {
      unawaited(refresh());
      return;
    }
    final matchTimer = startMeasurement();
    final match = matchStores(catalog, fix, now);
    finishMeasurement('match', matchTimer);
    if (match.automatic case final store?) {
      _showDetail(store);
    } else {
      state = StoreState(
        match.candidates.isEmpty ? Phase.empty : Phase.candidates,
        candidates: List.unmodifiable(match.candidates),
      );
    }
    _schedule(now);
  }

  void _schedule(DateTime now) {
    _expiry?.cancel();
    final deadlines = _catalog!.byId.values
        .map((s) => s.validUntil)
        .where((t) => now.isBefore(t));
    if (deadlines.isNotEmpty) {
      final next = deadlines.reduce((a, b) => a.isBefore(b) ? a : b);
      _expiry = Timer(next.difference(now), _evaluate);
    }
  }

  /// 掲載期限を再確認して候補中の [id] を選択する。
  void select(String id) {
    _evaluate();
    for (final s in state.candidates) {
      if (s.id == id) {
        _showDetail(s);
        return;
      }
    }
  }

  void _showDetail(Store s, {bool restored = false, StoreNotice? notice}) {
    state = StoreState(
      Phase.detail,
      store: s,
      restored: restored,
      notice: notice,
    );
  }

  /// 表示中の店舗に紐づく [type] のリンクを開く。
  Future<void> open(StoreLink type) async {
    if (_linkPending || state.phase != Phase.detail) return;
    _evaluate();
    final s = state.store;
    if (s == null) return;
    final url = type == StoreLink.post ? s.postUrl : s.mapUrl;
    if (url == null) return;
    _linkPending = true;
    _external = (id: s.id, revision: _catalog!.revision);
    final generation = _generation;
    final result = await _device.open(url);
    if (!ref.mounted || generation != _generation) return;
    _linkPending = false;
    if (result != 'opened') {
      _external = null;
      if (state.store?.id != s.id) return;
      _evaluate();
      if (state.store?.id != s.id) return;
      _showDetail(
        s,
        restored: state.restored,
        notice: switch (result) {
          'noHandler' => StoreNotice.noHandler,
          'blocked' => StoreNotice.blocked,
          _ => StoreNotice.invalidLink,
        },
      );
    }
  }

  /// 測位を停止し、[detached] の場合は復元情報も破棄する。
  void background({bool detached = false}) {
    if (state.phase == Phase.clock || state.phase == Phase.expired) {
      ref.read(clockProvider).reset();
    }
    if (detached) {
      _external = null;
      ref.read(clockProvider).reset();
    }
    if (_away) return;
    _away = true;
    _expiry?.cancel();
    unawaited(_device.cancel(_generation++));
    _catalog = null;
    _fix = null;
    state = const StoreState(Phase.loading);
  }

  /// バックグラウンドからの復帰時に店舗を再確認する。
  void resume() {
    if (_away) {
      _away = false;
      unawaited(refresh(restore: true));
    }
  }

  /// 端末時計の基準を取り直して再検索する。
  void recheckClock() {
    ref.read(clockProvider).reset();
    unawaited(refresh());
  }

  /// [target] の設定画面を開き、失敗時には手動操作を案内する。
  Future<void> settings(String target) async {
    final generation = _generation;
    final opened = await _device.settings(target);
    if (!ref.mounted || generation != _generation) return;
    if (!opened) {
      state = StoreState(state.phase, notice: StoreNotice.openSettingsManually);
    }
  }
}
