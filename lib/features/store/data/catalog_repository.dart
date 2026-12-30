import '../domain/catalog.dart';
import 'catalog_asset_service.dart';

/// 配布用アセットから検証済みの台帳を提供する。
class CatalogRepository {
  /// 台帳の取得元を指定する。
  const CatalogRepository([this._service = const CatalogAssetService()]);
  final CatalogAssetService _service;

  /// 台帳全体を検証し、不正な場合は [FormatException] を投げる。
  Future<Catalog> load() async => Catalog.parse(await _service.load());
}
