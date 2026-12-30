import '../domain/store_matching.dart';
import 'device_service.dart';

/// 端末の応答を検証し、利用可能な測位結果と操作の成否を提供する。
class DeviceRepository {
  /// 検証対象の端末サービスを指定する。
  const DeviceRepository([this._service = const DeviceService()]);
  final DeviceService _service;

  /// [request] が真のときだけ権限を要求し、許可の範囲を返す。
  Future<String> permission({bool request = false}) async {
    final value = await _service.call(
      request ? 'requestPermission' : 'permission',
    );
    return {'fine', 'coarse', 'blocked'}.contains(value)
        ? value as String
        : 'denied';
  }

  /// 位置情報サービスが有効か確認する。
  Future<bool> enabled() async => await _service.call('serviceEnabled') == true;

  /// [target] の設定画面を開けたか返す。
  Future<bool> settings(String target) async =>
      await _service.call('openSettings', {'target': target}) == true;

  /// [generation] に対応する測位を中止する。
  Future<void> cancel(int generation) async {
    await _service.call('cancel', {'generation': generation});
  }

  /// [url] の起動結果を既知のステータスに変換する。
  Future<String> open(String url) async {
    final value = await _service.call('openUrl', {'url': url});
    return {'opened', 'noHandler', 'blocked'}.contains(value)
        ? value as String
        : 'invalid';
  }

  /// [generation] で測位し、座標と精度の検証を通った結果だけを返す。
  Future<({Fix? fix, String status})> locate(int generation) async {
    final v = await _service.call('locate', {'generation': generation});
    if (v is Map) {
      final lat = v['lat'], lon = v['lon'], a = v['accuracyM'];
      if (lat is double &&
          lat.abs() <= 90 &&
          lon is double &&
          lon.abs() <= 180 &&
          a is double &&
          a > 0 &&
          a <= 20 &&
          v['elapsedRealtimeNanos'] is int) {
        return (fix: (lat: lat, lon: lon, accuracy: a), status: 'ok');
      }
    }
    return (
      fix: null,
      status: {'denied', 'coarse', 'off', 'timeout', 'cancelled'}.contains(v)
          ? v as String
          : 'unavailable',
    );
  }
}
