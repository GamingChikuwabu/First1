import 'dart:convert';

import 'catalog.dart';

/// キャッシュを破棄する原因を個別データを含まないコードで表す。
enum CacheInvalid {
  schema,
  flavor,
  revision,
  builtAt,
  expired,
  missingInCatalog,
  mismatch,
  corrupt,
  none;

  /// 診断用の固定コード。
  String get code => switch (this) {
    builtAt => 'built_at',
    missingInCatalog => 'missing_in_catalog',
    _ => name,
  };
}

/// 構造を読み取れたキャッシュの版や配布先の不一致。
class CacheFormatException extends FormatException {
  /// 生データを保持せずに [reason] を伝える。
  const CacheFormatException(this.reason);

  /// 再利用できない理由。
  final CacheInvalid reason;
}

/// 自動確定した単独店舗と、その出典となる配布台帳の版。
class StoreCache {
  static const _flavors = {'production', 'acceptance', 'development'};
  final String _flavor;
  final int _revision;
  final DateTime _builtAt;
  final Store _store;

  StoreCache._(this._flavor, this._revision, this._builtAt, this._store);

  /// 現台帳に含まれる自動確定対象だけを保存対象にする。
  factory StoreCache.fromCatalog(Catalog catalog, Store store, String flavor) {
    if (!_flavors.contains(flavor) ||
        !store.exclusive ||
        catalog.byId[store.id] != store) {
      invalid();
    }
    return StoreCache._(flavor, catalog.revision, catalog.builtAt, store);
  }

  static void _checkSize(String payload) {
    if (payload.isEmpty || utf8.encode(payload).length > 65536) invalid();
  }

  /// 未知キー、重複キー、別フレーバーおよび期限の矛盾を拒否する。
  factory StoreCache.parse(String payload, String flavor) {
    _checkSize(payload);
    final m = fields(
      strictJson(payload),
      'cacheSchemaVersion flavor catalogRevision catalogBuiltAt store',
    );
    final revision = m['catalogRevision'];
    if (m['cacheSchemaVersion'] is! int || m['cacheSchemaVersion'] != 1) {
      throw const CacheFormatException(CacheInvalid.schema);
    }
    if (!_flavors.contains(flavor) || m['flavor'] != flavor) {
      throw const CacheFormatException(CacheInvalid.flavor);
    }
    if (revision is! int || revision < 1) {
      throw const CacheFormatException(CacheInvalid.revision);
    }
    final built = utcSecond(m['catalogBuiltAt']);
    final store = Store.parse(m['store']);
    if (!store.exclusive || !built.isBefore(store.validUntil)) invalid();
    return StoreCache._(flavor, revision, built, store);
  }

  /// 版と正規化済みの全項目が一致した有効な台帳行だけを返す。
  Store? resolve(Catalog catalog, DateTime now) => check(catalog, now).store;

  /// 再利用できる行または不一致の理由を返す。
  ({Store? store, CacheInvalid invalid}) check(Catalog catalog, DateTime now) {
    final invalid = _invalidation(catalog, now);
    return (
      store: invalid == CacheInvalid.none ? catalog.byId[_store.id] : null,
      invalid: invalid,
    );
  }

  CacheInvalid _invalidation(Catalog catalog, DateTime now) {
    if (_revision != catalog.revision) return CacheInvalid.revision;
    if (_builtAt != catalog.builtAt || now.isBefore(_builtAt)) {
      return CacheInvalid.builtAt;
    }
    final row = catalog.byId[_store.id];
    if (row == null) return CacheInvalid.missingInCatalog;
    if (!now.isBefore(row.validUntil)) return CacheInvalid.expired;
    if (jsonEncode(row) != jsonEncode(_store)) return CacheInvalid.mismatch;
    return CacheInvalid.none;
  }

  /// ネイティブ境界のサイズ上限を満たす JSON を作る。
  String encode() {
    final payload = jsonEncode({
      'cacheSchemaVersion': 1,
      'flavor': _flavor,
      'catalogRevision': _revision,
      'catalogBuiltAt': _builtAt.toIso8601String().replaceFirst('.000Z', 'Z'),
      'store': _store,
    });
    _checkSize(payload);
    return payload;
  }
}
