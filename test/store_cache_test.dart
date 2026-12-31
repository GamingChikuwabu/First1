import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:first1/features/store/domain/catalog.dart';
import 'package:first1/features/store/domain/store_cache.dart';
import 'package:first1/features/store/domain/store_matching.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final source = File('test/fixtures/catalog.json').readAsStringSync();
  final catalog = Catalog.parse(source);
  final row = catalog.byId.values.single;
  final now = DateTime.utc(2026, 12, 29);
  final payload = StoreCache.fromCatalog(catalog, row, 'production').encode();
  final data = jsonDecode(payload) as Map<String, dynamic>;
  StoreCache parse(String raw) => StoreCache.parse(raw, 'production');

  test(
    'only approved fields round trip and resolve to the live catalog row',
    () {
      expect(
        data.keys,
        unorderedEquals([
          'cacheSchemaVersion',
          'flavor',
          'catalogRevision',
          'catalogBuiltAt',
          'store',
        ]),
      );
      expect(data['store'], jsonDecode(source)['stores'].single);
      expect(parse(payload).resolve(catalog, now), same(row));
      expect(parse(payload).resolve(catalog, row.validUntil), isNull);
      for (final key in ['revision', 'builtAt']) {
        final revised = jsonDecode(source);
        revised[key] = key == 'revision' ? 2 : '2026-12-28T01:00:00Z';
        expect(
          parse(payload).resolve(Catalog.parse(jsonEncode(revised)), now),
          isNull,
        );
      }
      for (final entry in <String, dynamic>{
        'id': 'b',
        'name': 'b',
        'buildingId': 'b',
        'floor': '2',
        'lat': 34,
        'lon': 138,
        'radiusM': 19,
        'dish': null,
        'postUrl': null,
        'mapUrl': null,
        'attribution': ['other'],
        'validUntil': '2027-02-01T00:00:00Z',
      }.entries) {
        final changed = jsonDecode(payload);
        changed['store'][entry.key] = entry.value;
        expect(
          parse(jsonEncode(changed)).resolve(catalog, now),
          isNull,
          reason: entry.key,
        );
      }
    },
  );

  test('reject extra fields, duplicate keys, invalid types, editions and UTF-8 overflow', () {
    for (final value in [
      payload.replaceFirst('{', r'{"flav\u006fr":"production",'),
      payload.replaceFirst('"id":', '"id":"x","id":'),
      jsonEncode({...data, 'savedAt': null}),
      jsonEncode({...data, 'cacheSchemaVersion': 1.0}),
      jsonEncode({...data, 'catalogRevision': 0}),
      jsonEncode({...data, 'catalogBuiltAt': data['store']['validUntil']}),
      jsonEncode({...data, 'flavor': 'development'}),
      for (final patch in [
        {'exclusive': false},
        {'maxSeenUtc': 1},
        {'dish': 'あ' * 22000},
        {'postUrl': 'https://evil.invalid'},
      ])
        jsonEncode({
          ...data,
          'store': {...row.toJson(), ...patch},
        }),
    ]) {
      expect(() => parse(value), throwsFormatException);
    }
    expect(
      () => StoreCache.parse(payload, 'acceptance'),
      throwsFormatException,
    );
  });

  test('fast path agrees with full matching across boundaries, competitors and expirations', () {
    final random = Random(15);
    for (final latitude in [-90.0, 0.0, 35.0, 89.9999]) {
      for (final delta in [0.0, 26 / 6371000 * 180 / pi, 0.001, 10.0]) {
        final raw = jsonDecode(source);
        final a = raw['stores'][0];
        a['lat'] = latitude;
        a['lon'] = 180.0;
        raw['stores'].add({
          ...a as Map,
          'id': 'b',
          'buildingId': 'b',
          'lat': latitude + delta <= 90 ? latitude + delta : latitude - delta,
          'validUntil': '2026-12-30T00:00:00Z',
        });
        final c = Catalog.parse(jsonEncode(raw));
        final cached = c.byId['demo-a']!;
        for (final time in [now, DateTime.utc(2026, 12, 30), row.validUntil]) {
          for (final fix in [
            (lat: latitude, lon: 180.0, accuracy: 18.0),
            (lat: latitude, lon: -180.0, accuracy: 8.0),
            for (var i = 0; i < 40; i++)
              (
                lat: min(90.0, latitude + random.nextDouble() * 0.0002),
                lon: 179.99999,
                accuracy: 1 + random.nextDouble() * 19,
              ),
          ]) {
            expect(
              cacheHit(c, cached, fix, time),
              matchStores(c, fix, time).automatic == cached,
            );
          }
        }
      }
    }
  });
}
