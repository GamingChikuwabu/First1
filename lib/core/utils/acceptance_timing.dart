import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 処理時間を測る [Stopwatch] を開始して返す。
///
/// `acceptance` フレーバー以外では `null` を返す。
Stopwatch? startMeasurement() =>
    appFlavor == 'acceptance' ? (Stopwatch()..start()) : null;

/// [watch] が有効な場合だけ [phase] の経過時間をマイクロ秒で記録する。
void finishMeasurement(String phase, Stopwatch? watch) {
  if (watch != null) {
    debugPrintSynchronously(
      'First1Timing ${phase}_us=${watch.elapsedMicroseconds}',
    );
  }
}

/// 受入試験だけで店舗を識別しない判定結果を記録する。
void recordCacheOutcome(bool hit) {
  if (appFlavor == 'acceptance') {
    debugPrintSynchronously(
      'First1Timing cache_outcome=${hit ? 'hit' : 'miss'}',
    );
  }
}
