import 'dart:convert';

import 'catalog.dart';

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
    if (m['cacheSchemaVersion'] is! int ||
        m['cacheSchemaVersion'] != 1 ||
        !_flavors.contains(flavor) ||
        m['flavor'] != flavor ||
        revision is! int ||
        revision < 1) {
      invalid();
    }
    final built = utcSecond(m['catalogBuiltAt']);
    final store = Store.parse(m['store']);
    if (!store.exclusive || !built.isBefore(store.validUntil)) invalid();
    return StoreCache._(flavor, revision, built, store);
  }

  /// 版と正規化済みの全項目が一致した有効な台帳行だけを返す。
  Store? resolve(Catalog catalog, DateTime now) {
    final row = catalog.byId[_store.id];
    if (row == null ||
        _revision != catalog.revision ||
        _builtAt != catalog.builtAt ||
        now.isBefore(_builtAt) ||
        !now.isBefore(row.validUntil) ||
        jsonEncode(row) != jsonEncode(_store)) {
      return null;
    }
    return row;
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
