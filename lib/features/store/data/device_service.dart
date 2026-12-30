import 'package:flutter/services.dart';

/// Android の端末機能にアクセスする。
class DeviceService {
  /// 端末との通信窓口を作成する。
  const DeviceService();

  /// Android 側と共有する通信チャネル。
  static const channel = MethodChannel('first1/device');

  /// [name] を [args] で呼び出し、通信に失敗した場合は `null` を返す。
  Future<Object?> call(String name, [Map<String, Object>? args]) async {
    try {
      return await channel.invokeMethod<Object?>(name, args);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
