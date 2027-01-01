import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/services.dart' show appFlavor;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/acceptance_timing.dart';
import '../data/catalog_repository.dart';
import '../data/device_repository.dart';
import '../data/store_cache_repository.dart';
import '../domain/catalog.dart';
import '../domain/store_cache.dart';
import '../domain/store_matching.dart';
import '../domain/store_link.dart';
import 'store_state.dart';

export 'store_state.dart';

typedef _ExternalStore = ({String id, int revision});

typedef _LocationPlan = ({
  Phase? guidance,
  _ExternalStore? saved,
  Future<LocateResult>? pending,
});

void _debug(int generation, String Function() fields) {
  if (!(kDebugMode && appFlavor == 'development') || generation <= 0) return;
  try {
    debugPrint('First1Debug gen=$generation ${fields()}');
  } catch (_) {
    // 診断の失敗で表示や保存を中断させない。
  }
}

/// 店舗画面で使用する端末操作の窓口。
final deviceProvider = Provider((ref) => DeviceRepository());

/// 店舗台帳の取得元。
final repositoryProvider = Provider((ref) => CatalogRepository());

/// 端末の単独店舗キャッシュを管理する。
final cacheProvider = Provider((ref) => const StoreCacheRepository());

/// 掲載期限の判定に使用する時計。
final clockProvider = Provider((ref) => CatalogClock(DateTime.now));

/// 店舗検索の進行状況と表示内容を公開する。
final storeProvider = NotifierProvider<StoreViewModel, StoreState>(
  StoreViewModel.new,
);

/// 測位と台帳の有効性を管理し、店舗画面の状態を決定する。
class StoreViewModel extends Notifier<StoreState> {
  late DeviceRepository _device;
  int _generation = 0;
  Catalog? _catalog;
  Fix? _fix;
  _ExternalStore? _external;
  Timer? _expiry;
  bool _away = false, _linkPending = false;

  /// 端末操作の依存先を購読し、破棄時に測位と期限監視を終了する。
  @override
  StoreState build() {
    final device = ref.watch(deviceProvider);
    _device = device;

    if (kDebugMode && appFlavor == 'development') {
      listenSelf((previous, next) {
        if (previous?.phase == next.phase) return;

        _debug(_generation, () => 'phase=${next.phase.name}');
        if (const {
          Phase.saveFailed,
          Phase.clock,
          Phase.expired,
          Phase.corrupt,
        }.contains(next.phase)) {
          _debug(_generation, () => 'outcome=failed');
        }
      });
    }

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

  bool _isStale(int generation) => !ref.mounted || generation != _generation;

  /// [request] で権限要求、[restore] で直前の店舗の復元を指定して再検索する。
  Future<void> refresh({bool request = false, bool restore = false}) async {
    final old = _generation++;
    final generation = _generation;
    final saved = _resetSearch(restore: restore);

    if (old > 0) await _device.cancel(old);
    if (_isStale(generation)) return;

    // 権限の回答を待つ間に台帳とキャッシュを並行して読み込む。
    final loading = _load();
    final reading = ref.read(cacheProvider).read();

    final permissionTimer = startMeasurement();
    final permission = await _device.permission(request: request);
    if (_isStale(generation)) return;
    finishMeasurement('permission', permissionTimer);

    final enabled = permission == 'fine' && await _device.enabled();
    if (_isStale(generation)) return;

    final guidance = _guidance(generation, permission, enabled);
    final pending = enabled && saved == null
        ? _device.locate(generation)
        : null;

    return _checkCatalogAndCache(
      generation,
      loading: loading,
      reading: reading,
      plan: (guidance: guidance, saved: saved, pending: pending),
    );
  }

  _ExternalStore? _resetSearch({required bool restore}) {
    if (kDebugMode &&
        appFlavor == 'development' &&
        state.phase == Phase.loading) {
      _debug(_generation, () => 'phase=loading');
    }

    final saved = restore ? _external : null;
    _external = null;
    _linkPending = false;
    _expiry?.cancel();
    _fix = null;
    _catalog = null;
    state = const StoreState(Phase.loading);
    return saved;
  }

  Phase? _guidance(int generation, String permission, bool enabled) {
    _debug(
      generation,
      () => switch (permission) {
        'fine' => 'perm=fine service=${enabled ? "on" : "off"}',
        'coarse' => 'perm=coarse',
        'blocked' => 'perm=blocked',
        _ => 'perm=denied',
      },
    );

    return switch (permission) {
      'fine' => enabled ? null : Phase.off,
      'denied' => Phase.denied,
      _ => Phase.appSettings,
    };
  }

  Future<void> _checkCatalogAndCache(
    int generation, {
    required Future<Catalog?> loading,
    required Future<CacheRead> reading,
    required _LocationPlan plan,
  }) async {
    final catalog = await loading;
    if (_isStale(generation)) return;

    final pending = plan.pending;
    _catalog = catalog;
    final initialFailure = _assess().failure;
    if (initialFailure != null && pending != null) {
      unawaited(_device.cancel(generation));
    }

    // 読み取り中に掲載期限を過ぎる場合があるため、最初の失敗を保持して再判定する。
    final read = await reading;
    if (_isStale(generation)) return;

    final check = _assess();
    final failure = initialFailure ?? check.failure;
    if (failure != null) {
      if (initialFailure == null && pending != null) {
        unawaited(_device.cancel(generation));
      }
      return _invalidate(plan.guidance ?? failure);
    }

    final resolved = read.cache?.check(catalog!, check.now!);
    final invalid = resolved?.invalid ?? read.invalid;
    if (invalid != CacheInvalid.none) {
      _debug(generation, () => 'cache=invalid cache_invalid=${invalid.code}');
      final deleted = await ref.read(cacheProvider).delete();
      if (_isStale(generation)) return;
      if (!deleted) {
        if (pending != null) unawaited(_device.cancel(generation));
        state = const StoreState(Phase.saveFailed);
        return;
      }
    }

    return _restoreOrLocate(generation, catalog!, resolved?.store, plan);
  }

  Future<void> _restoreOrLocate(
    int generation,
    Catalog catalog,
    Store? cached,
    _LocationPlan plan,
  ) async {
    final (:guidance, :saved, :pending) = plan;
    if (guidance != null) {
      _debug(generation, () => 'cache=skipped outcome=failed');
      state = StoreState(guidance);
      return;
    }

    if (saved != null && saved.revision == catalog.revision) {
      final row = catalog.byId[saved.id];
      final restored = _assess();
      if (restored.failure != null) return _invalidate(restored.failure);
      final now = restored.now!;
      if (row != null && now.isBefore(row.validUntil)) {
        _debug(generation, () => 'outcome=restored');
        _showDetail(row, restored: true);
        _schedule(now);
        return;
      }
    }

    final result = await (pending ?? _device.locate(generation));
    if (_isStale(generation)) return;

    final current = _assess();
    if (current.failure != null) return _invalidate(current.failure);

    final fix = result.fix;
    if (fix == null) {
      return _locationFailed(generation, result, cached, current.now!);
    }

    _fix = fix;
    return _identify(generation, catalog, fix, current.now!, cached);
  }

  Future<void> _locationFailed(
    int generation,
    LocateResult result,
    Store? cached,
    DateTime now,
  ) async {
    _debug(generation, () {
      final reason =
          result.reason?.code ??
          switch (result.status) {
            'coarse' || 'denied' || 'off' || 'cancelled' => result.status,
            _ => 'invalid_response',
          };
      return 'reason=$reason outcome=failed';
    });

    final phase = switch (result.status) {
      'denied' => Phase.denied,
      'coarse' => Phase.appSettings,
      'off' => Phase.off,
      _ => Phase.unavailable,
    };
    if (cached != null && !now.isBefore(cached.validUntil)) {
      _debug(generation, () => 'cache=invalid cache_invalid=expired');
      return _invalidate(phase, reason: result.reason);
    }
    state = StoreState(phase, locationFailureReason: result.reason);
  }

  ({DateTime? now, Phase? failure}) _assess() {
    final catalog = _catalog;
    if (catalog == null) return (now: null, failure: Phase.corrupt);

    final now = ref.read(clockProvider).evaluate(catalog);
    if (now == null) return (now: null, failure: Phase.clock);
    if (!catalog.byId.values.any((s) => now.isBefore(s.validUntil))) {
      return (now: null, failure: Phase.expired);
    }
    return (now: now, failure: null);
  }

  Future<void> _identify(
    int generation,
    Catalog catalog,
    Fix fix,
    DateTime now,
    Store? cached,
  ) async {
    final timer = startMeasurement();
    final hit = cached != null && cacheHit(catalog, cached, fix, now);
    recordCacheOutcome(hit);
    _debug(
      generation,
      () => hit ? 'cache=hit outcome=cache_hit' : 'cache=miss',
    );
    if (hit) {
      finishMeasurement('match', timer);
      _showDetail(cached);
      _schedule(now);
      return;
    }

    final match = matchStores(catalog, fix, now);
    finishMeasurement('match', timer);

    return _applyMatch(
      generation,
      catalog,
      fix,
      now,
      match,
      clearCache: cached != null,
    );
  }

  Future<void> _applyMatch(
    int generation,
    Catalog catalog,
    Fix fix,
    DateTime now,
    StoreMatch match, {
    required bool clearCache,
  }) async {
    final cache = ref.read(cacheProvider);
    if (clearCache) {
      final deleted = await cache.delete();
      if (_isStale(generation)) return;
      if (!deleted) {
        state = const StoreState(Phase.saveFailed);
        return;
      }

      // 削除待ちに候補の期限が変わり得るため、再判定してから保存する。
      final current = _assess();
      if (current.failure != null) {
        state = StoreState(current.failure!);
        return;
      }

      if (match.candidates.any(
        (row) => !current.now!.isBefore(row.validUntil),
      )) {
        match = matchStores(catalog, fix, current.now!);
      }
      now = current.now!;
    }

    final store = match.automatic;
    if (store == null) {
      _showCandidates(match.candidates, now);
      return;
    }

    return _saveAutomatic(
      generation,
      cache,
      catalog,
      store,
      match.candidates.length,
    );
  }

  Future<void> _saveAutomatic(
    int generation,
    StoreCacheRepository cache,
    Catalog catalog,
    Store store,
    int candidateCount,
  ) async {
    final written = await cache.write(catalog, store);
    if (_isStale(generation)) return;

    if (!written) {
      state = const StoreState(Phase.saveFailed);
      return;
    }

    final current = _assess();
    if (current.failure != null || !current.now!.isBefore(store.validUntil)) {
      return _invalidate(current.failure);
    }

    _debug(generation, () => 'candidates=$candidateCount outcome=auto_detail');
    _showDetail(store);
    _schedule(current.now!);
  }

  Future<void> _invalidate(
    Phase? failure, {
    LocateFailureReason? reason,
  }) async {
    final generation = _generation;
    _expiry?.cancel();
    _external = null;
    _fix = null;
    state = const StoreState(Phase.loading);

    final deleted = await ref.read(cacheProvider).delete();
    if (_isStale(generation)) return;

    if (!deleted) {
      state = const StoreState(Phase.saveFailed);
      return;
    }

    if (failure == null) return refresh();
    state = StoreState(failure, locationFailureReason: reason);
  }

  void _showCandidates(List<Store> rows, DateTime now) {
    _debug(
      _generation,
      () =>
          'candidates=${rows.length} outcome=${rows.isEmpty ? "empty" : "candidates"}',
    );
    state = StoreState(
      rows.isEmpty ? Phase.empty : Phase.candidates,
      candidates: List.unmodifiable(rows),
    );
    _schedule(now);
  }

  void _evaluate() {
    final check = _assess();
    final now = check.now;
    final old = state.store;
    if (now == null || (old != null && !now.isBefore(old.validUntil))) {
      unawaited(_invalidate(check.failure));
      return;
    }

    if (old != null) {
      _schedule(now);
      return;
    }

    final match = matchStores(_catalog!, _fix!, now);
    if (match.automatic != null) {
      unawaited(refresh());
      return;
    }
    _showCandidates(match.candidates, now);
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
    if (state.phase != Phase.candidates) return;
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
    if (_isStale(generation)) return;
    _linkPending = false;
    if (result == 'opened') return;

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
    if (!_away) return;

    _away = false;
    unawaited(refresh(restore: true));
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
    if (_isStale(generation)) return;
    if (!opened) {
      state = StoreState(state.phase, notice: StoreNotice.openSettingsManually);
    }
  }
}
