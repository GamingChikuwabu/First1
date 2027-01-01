import 'package:flutter/foundation.dart' show listEquals;

import '../data/device_repository.dart' show LocateFailureReason;
import '../domain/catalog.dart';

/// 店舗画面で表示する案内または検索結果の種類。
enum Phase {
  loading,
  denied,
  appSettings,
  off,
  unavailable,
  saveFailed,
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

  /// 測位不能のときだけ表示する補足理由。
  final LocateFailureReason? locationFailureReason;

  /// [phase] とその段階で必要な情報をまとめる。
  const StoreState(
    this.phase, {
    this.candidates = const [],
    this.store,
    this.restored = false,
    this.notice,
    LocateFailureReason? locationFailureReason,
  }) : locationFailureReason = phase == Phase.unavailable
           ? locationFailureReason
           : null;

  /// 表示中の店舗と候補の並びを含めて比較する。
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StoreState &&
          phase == other.phase &&
          store == other.store &&
          restored == other.restored &&
          notice == other.notice &&
          locationFailureReason == other.locationFailureReason &&
          listEquals(candidates, other.candidates);

  /// 候補の順序を含む画面状態のハッシュ値。
  @override
  int get hashCode => Object.hash(
    phase,
    store,
    restored,
    notice,
    locationFailureReason,
    Object.hashAll(candidates),
  );
}
