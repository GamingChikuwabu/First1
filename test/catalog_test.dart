import 'dart:convert';
import 'dart:io';

import 'package:first1/features/store/domain/catalog.dart';
import 'package:first1/features/store/domain/store_matching.dart';
import 'package:first1/features/store/domain/store_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final source = File('test/fixtures/catalog.json').readAsStringSync();
  final now = DateTime.utc(2026, 12, 29);
  const center = (lat: 35.0, lon: 139.0, accuracy: 10.0);
  Map<String, dynamic> data() => jsonDecode(source);
  test('reject escaped duplicate keys, invalid schema, dates and inconsistent rows', () {
    expect(
      () => Catalog.parse(
        source.replaceFirst('"revision"', r'"re\u0076ision":2,"revision"'),
      ),
      throwsFormatException,
    );
    for (final change in <void Function(Map<String, dynamic>)>[
      (m) => m['schemaVersion'] = 1.0,
      (m) => m['extra'] = 1,
      (m) => m.remove('revision'),
      (m) => m['stores'] = [],
      (m) => m['builtAt'] = '2026-02-30T00:00:00Z',
      (m) => m['builtAt'] = m['stores'][0]['validUntil'],
      (m) => m['stores'].add(m['stores'][0]),
      (m) => m['stores'].add({...m['stores'][0], 'id': 'other', 'floor': 'B1'}),
      (m) => m['stores'][0]['lat'] = 91,
      (m) => m['stores'][0]['postUrl'] = 'https://www.instagram.com/user/',
    ]) {
      final m = data();
      change(m);
      expect(() => Catalog.parse(jsonEncode(m)), throwsFormatException);
    }
  });
  test('containment, uncertainty boundary, building expansion and expiry', () {
    final m = data();
    final catalog = Catalog.parse(source);
    expect(matchStores(catalog, center, now).automatic?.id, 'demo-a');
    expect(
      matchStores(catalog, (
        lat: 35.0,
        lon: 139.0,
        accuracy: 20.0,
      ), now).automatic,
      isNull,
    );
    final row = m['stores'][0] as Map;
    row['exclusive'] = false;
    m['stores'].add({...row, 'id': 'other', 'floor': '2階', 'lat': 35.001});
    final multi = Catalog.parse(jsonEncode(m));
    expect(matchStores(multi, center, now).candidates.map((s) => s.id), [
      'demo-a',
      'other',
    ]);
    expect(matchStores(multi, center, DateTime.utc(2027)).candidates, isEmpty);
  });
  test('clock rollback tolerance and explicit recovery', () {
    var wall = now;
    final clock = CatalogClock(() => wall);
    final c = Catalog.parse(source);
    expect(clock.evaluate(c), wall);
    wall = wall.subtract(const Duration(seconds: 3));
    expect(clock.evaluate(c), isNull);
    clock.reset();
    expect(clock.evaluate(c), wall);
  });
  test(
    'canonical links discard tracking and reject ambiguous destinations',
    () {
      expect(
        normalizeLink(
          'https://WWW.instagram.com/p/x/?utm_source=a#z',
          StoreLink.post,
        ),
        'https://www.instagram.com/p/x/',
      );
      for (final url in [
        'https://user@www.instagram.com/p/x/',
        'https://www.instagram.com/p/x/?x=1',
        'https://www.instagram.com:8443/p/x/',
      ]) {
        expect(() => normalizeLink(url, StoreLink.post), throwsFormatException);
      }
      expect(
        () => normalizeLink(
          'https://www.google.com/maps/search/?api=1&api=1&query=A&query_place_id=B',
          StoreLink.map,
        ),
        throwsFormatException,
      );
    },
  );
}
