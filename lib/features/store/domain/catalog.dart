import 'dart:convert';

import 'store_link.dart';

/// 台帳の不正を [FormatException] として報告する。
Never invalid() => throw const FormatException('Invalid catalog');

/// [source] の重複キーを拒否して JSON を復号する。
Object? strictJson(String source) {
  final decoded = jsonDecode(source);
  // jsonDecode validates grammar but collapses repeated keys. Inspect object keys
  // in the original token stream, including equivalent Unicode escapes.
  final scopes = <Set<String>>[];
  final tokens = RegExp(r'"(?:\\.|[^"\\])*"|[{}:]').allMatches(source).iterator;
  String? previous;
  while (tokens.moveNext()) {
    final token = tokens.current[0]!;
    if (token == '{') scopes.add({});
    if (token == '}') scopes.removeLast();
    if (token == ':' && !scopes.last.add(jsonDecode(previous!) as String)) {
      invalid();
    }
    previous = token;
  }
  return decoded;
}

/// 秒単位の UTC 表記に厳密に一致する [value] を日時に変換する。
DateTime utcSecond(Object? value) {
  if (value is! String ||
      !RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$').hasMatch(value)) {
    invalid();
  }
  final time = DateTime.tryParse(value);
  if (time == null ||
      time.toIso8601String().replaceFirst('.000Z', 'Z') != value) {
    invalid();
  }
  return time;
}

/// [value] のキーが空白区切りの [names] と完全に一致することを確認する。
Map<String, dynamic> fields(Object? value, String names) {
  final expected = names.split(' ');
  if (value is! Map<String, dynamic> ||
      value.length != expected.length ||
      !expected.every(value.containsKey)) {
    invalid();
  }
  return value;
}

/// 空文字と前後に空白のある文字列を拒否し、[value] を返す。
String clean(Object? value) {
  if (value is! String || value.isEmpty || value.trim() != value) invalid();
  return value;
}

double _number(Object? value, double min, double max) {
  if (value is! num || !value.isFinite || value < min || value > max) invalid();
  return value.toDouble();
}

/// 掲載期限と出典を含む検証済みの店舗情報。
class Store {
  /// 店舗と所在地の識別情報。
  final String id, name, buildingId, floor;

  /// 登録済みの場合に表示する料理と外部リンク。
  final String? dish, postUrl, mapUrl;

  /// 店舗の中心座標とメートル単位の判定半径。
  final double lat, lon, radiusM;

  /// 精度を考慮して範囲内なら自動選択できるか。
  final bool exclusive;

  /// 掲載を終了する UTC 時刻。
  final DateTime validUntil;

  /// 表示が必要な出典の一覧。
  final List<String> attribution;
  Store._(
    this.id,
    this.name,
    this.buildingId,
    this.floor,
    this.lat,
    this.lon,
    this.radiusM,
    this.exclusive,
    this.dish,
    this.postUrl,
    this.mapUrl,
    this.validUntil,
    this.attribution,
  );

  /// 端末への保存を許可した公開項目だけを返す。
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'buildingId': buildingId,
    'floor': floor,
    'lat': lat,
    'lon': lon,
    'radiusM': radiusM,
    'exclusive': exclusive,
    'dish': dish,
    'postUrl': postUrl,
    'mapUrl': mapUrl,
    'validUntil': validUntil.toIso8601String().replaceFirst('.000Z', 'Z'),
    'attribution': attribution,
  };

  /// 台帳とキャッシュで共通の公開店舗行を検証する。
  factory Store.parse(Object? raw) {
    final m = fields(
      raw,
      'id name buildingId floor lat lon radiusM exclusive dish postUrl mapUrl validUntil attribution',
    );
    String? link(String key, StoreLink type) {
      if (m[key] == null) return null;
      final url = clean(m[key]);
      if (normalizeLink(url, type) != url) invalid();
      return url;
    }

    final radius = _number(m['radiusM'], 0, double.maxFinite);
    if (radius == 0 || m['exclusive'] is! bool || m['attribution'] is! List) {
      invalid();
    }
    return Store._(
      clean(m['id']),
      clean(m['name']),
      clean(m['buildingId']),
      clean(m['floor']),
      _number(m['lat'], -90, 90),
      _number(m['lon'], -180, 180),
      radius,
      m['exclusive'] as bool,
      m['dish'] == null ? null : clean(m['dish']),
      link('postUrl', StoreLink.post),
      link('mapUrl', StoreLink.map),
      utcSecond(m['validUntil']),
      List.unmodifiable((m['attribution'] as List).map(clean)),
    );
  }
}

/// 店舗 ID と建物ごとに索引を持つ配布用台帳。
class Catalog {
  /// 台帳の生成時刻。
  final DateTime builtAt;

  /// 外部アプリからの復帰時に照合する版番号。
  final int revision;

  /// 店舗 ID から店舗を引く索引。
  final Map<String, Store> byId;

  /// 建物ごとにまとめた店舗。
  final Map<String, List<Store>> buildings;
  Catalog._(this.builtAt, this.revision, this.byId, this.buildings);

  /// [source] を検証し、不正な行や重複があれば [FormatException] を投げる。
  factory Catalog.parse(String source) {
    final m = fields(
      strictJson(source),
      'schemaVersion revision builtAt stores',
    );
    final revision = m['revision'];
    if (m['schemaVersion'] is! int ||
        m['schemaVersion'] != 1 ||
        revision is! int ||
        revision < 1) {
      invalid();
    }
    final builtAt = utcSecond(m['builtAt']);
    final rows = m['stores'];
    if (rows is! List || rows.isEmpty) invalid();
    final byId = <String, Store>{};
    final buildings = <String, List<Store>>{};
    final units = <(String, String, String)>{};
    for (final row in rows) {
      final s = Store.parse(row);
      if (!builtAt.isBefore(s.validUntil) ||
          byId.containsKey(s.id) ||
          !units.add((s.buildingId, s.floor, s.name))) {
        invalid();
      }
      byId[s.id] = s;
      (buildings[s.buildingId] ??= []).add(s);
    }
    for (final group in buildings.values) {
      if (group.length > 1 && group.any((s) => s.exclusive)) invalid();
    }
    return Catalog._(
      builtAt,
      revision,
      Map.unmodifiable(byId),
      Map.unmodifiable(
        buildings.map((k, v) => MapEntry(k, List<Store>.unmodifiable(v))),
      ),
    );
  }
}

/// 端末時計の巻き戻しを検出して掲載期限の判定を保護する。
class CatalogClock {
  final DateTime Function() _wall;
  final Stopwatch _elapsed;
  DateTime? _anchor;

  /// 端末の現在時刻を返す関数を指定する。
  CatalogClock(this._wall) : _elapsed = Stopwatch();

  /// 次の判定時に時刻の基準を取り直す。
  void reset() {
    _anchor = null;
    _elapsed.reset();
  }

  /// [catalog] の生成前や時計の巻き戻し時には UTC 時刻の代わりに `null` を返す。
  DateTime? evaluate(Catalog catalog) {
    final now = _wall().toUtc();
    if (_anchor == null) {
      _anchor = now;
      _elapsed
        ..reset()
        ..start();
    }
    if (now.isBefore(catalog.builtAt) ||
        _anchor!.add(_elapsed.elapsed).difference(now) >
            const Duration(seconds: 2)) {
      return null;
    }
    return now;
  }
}
