import 'package:flutter/services.dart' show appFlavor;

import '../../../core/utils/acceptance_timing.dart';
import '../domain/catalog.dart';
import '../domain/store_cache.dart';
import 'device_service.dart';

/// 読み取り結果と物理削除が必要な破損を区別する。
typedef CacheRead = ({StoreCache? cache, CacheInvalid invalid});

/// 端末の単一ファイルを検証し、確定した操作結果だけを返す。
class StoreCacheRepository {
  final DeviceService _service;
  final String _flavor;

  /// 実行中のフレーバーが未指定なら本番用として照合する。
  const StoreCacheRepository([
    this._service = const DeviceService(),
    String? flavor = appFlavor,
  ]) : _flavor = flavor ?? 'production';

  /// 読込不能または形式不正の場合は確実な削除を要求する。
  Future<CacheRead> read() async {
    final timer = startMeasurement();
    try {
      final result = await _service.call('readStoreCache');
      if (result case {'status': 'empty', 'payload': null}) {
        return (cache: null, invalid: CacheInvalid.none);
      }
      if (result case {'status': 'ok', 'payload': final String payload}) {
        return (
          cache: StoreCache.parse(payload, _flavor),
          invalid: CacheInvalid.none,
        );
      }
      return (cache: null, invalid: CacheInvalid.corrupt);
    } on CacheFormatException catch (error) {
      return (cache: null, invalid: error.reason);
    } on FormatException {
      return (cache: null, invalid: CacheInvalid.corrupt);
    } finally {
      finishMeasurement('cache_read', timer);
    }
  }

  /// ファイルと親ディレクトリの同期まで成功した場合だけ真を返す。
  Future<bool> write(Catalog catalog, Store store) async {
    final timer = startMeasurement();
    try {
      final payload = StoreCache.fromCatalog(catalog, store, _flavor).encode();
      return await _service.call('writeStoreCache', {'payload': payload}) ==
          'saved';
    } on FormatException {
      return false;
    } finally {
      finishMeasurement('cache_write', timer);
    }
  }

  /// 一時ファイルを含めて削除を確認する。
  Future<bool> delete() async {
    final timer = startMeasurement();
    try {
      return await _service.call('deleteStoreCache') == 'deleted';
    } finally {
      finishMeasurement('cache_delete', timer);
    }
  }
}
