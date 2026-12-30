import 'package:flutter/services.dart';

/// 同梱台帳の読み込みを担当する。
class CatalogAssetService {
  /// アプリのアセットバンドルを使用する。
  const CatalogAssetService();

  /// [flavor] が開発専用の場合だけダミー台帳を選ぶ。
  static String assetPath(String? flavor) => flavor == 'development'
      ? 'assets/development/catalog.json'
      : 'assets/catalog.json';

  /// キャッシュを使わずに台帳の JSON を取得する。
  Future<String> load() =>
      rootBundle.loadString(assetPath(appFlavor), cache: false);
}
