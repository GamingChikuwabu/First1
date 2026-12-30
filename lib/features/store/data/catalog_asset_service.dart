import 'package:flutter/services.dart';

/// 同梱台帳の読み込みを担当する。
class CatalogAssetService {
  /// アプリのアセットバンドルを使用する。
  const CatalogAssetService();

  /// キャッシュを使わずに台帳の JSON を取得する。
  Future<String> load() =>
      rootBundle.loadString('assets/catalog.json', cache: false);
}
