import 'dart:math' as math;

import 'catalog.dart';

/// 緯度・経度とメートル単位の水平精度を持つ測位結果。
typedef Fix = ({double lat, double lon, double accuracy});

// Dart's default string ordering uses UTF-16 code units. Use Unicode scalar
// order for floor and store labels, including supplementary characters.
int _unicodeOrder(String left, String right) {
  final a = left.runes.iterator;
  final b = right.runes.iterator;
  while (a.moveNext()) {
    if (!b.moveNext()) return 1;
    final order = a.current.compareTo(b.current);
    if (order != 0) return order;
  }
  return b.moveNext() ? -1 : 0;
}

double _distance(Fix fix, Store store) {
  const radians = math.pi / 180;
  final a =
      math.pow(math.sin((store.lat - fix.lat) * radians / 2), 2) +
      math.cos(fix.lat * radians) *
          math.cos(store.lat * radians) *
          math.pow(math.sin((store.lon - fix.lon) * radians / 2), 2);
  return 2 * 6371000 * math.asin(math.sqrt(a.clamp(0, 1)));
}

/// [catalog] から [now] に有効な [fix] 周辺の候補と自動選択可能な店舗を求める。
({List<Store> candidates, Store? automatic}) matchStores(
  Catalog catalog,
  Fix fix,
  DateTime now,
) {
  final distances = <String, double>{};
  final buildings = <String>{};
  for (final store in catalog.byId.values) {
    if (!now.isBefore(store.validUntil)) continue;
    final d = _distance(fix, store);
    distances[store.id] = d;
    if (d <= store.radiusM + fix.accuracy) buildings.add(store.buildingId);
  }
  final candidates = [
    for (final id in buildings)
      ...catalog.buildings[id]!.where((s) => distances.containsKey(s.id)),
  ];
  candidates.sort((a, b) {
    for (final order in [
      distances[a.id]!.compareTo(distances[b.id]!),
      _unicodeOrder(a.floor, b.floor),
      _unicodeOrder(a.name, b.name),
      _unicodeOrder(a.id, b.id),
    ]) {
      if (order != 0) return order;
    }
    return 0;
  });
  final s = candidates.singleOrNull;
  return (
    candidates: candidates,
    automatic:
        s != null && s.exclusive && distances[s.id]! + fix.accuracy <= s.radiusM
        ? s
        : null,
  );
}
