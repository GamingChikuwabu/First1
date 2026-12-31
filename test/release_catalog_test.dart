import 'package:flutter_test/flutter_test.dart';

import '../tool/validate_catalog.dart' as release;

void main() {
  final built = DateTime.utc(2026, 12, 29);
  final values = <String, Object?>{
    'id': 'approved-1',
    'name': 'Store',
    'buildingId': 'building-1',
    'floor': '1F',
    'lat': 35.0,
    'lon': 139.0,
    'radiusM': 15,
    'exclusive': true,
    'dish': null,
    'postUrl': null,
    'mapUrl': null,
  };
  final store = {
    'storeId': 'approved-1',
    'editor': 'editor',
    'approver': 'reviewer',
    'approvalIds': ['a'],
    'confirmedAt': '2026-12-20T00:00:00Z',
    'dishEndDate': '2027-01-03T00:00:00Z',
    'origin': 'fieldVerified',
    'values': values,
  };
  final term = {
    'approvalId': 'a',
    'storeId': 'approved-1',
    'providerItemKey': 'store-data',
    'sourceUrl': 'https://example.org/permission',
    'checkedAt': '2026-12-20T00:00:00Z',
    'licenseExpiry': '2027-01-02T00:00:00Z',
    'redistributionAllowed': true,
    'deviceStorageAllowed': true,
    'immediateRemovalRequired': false,
    'deletionConditions': 'Remove on expiry',
    'attribution': ['店舗提供'],
    'values': values,
  };
  test(
    'all terms require explicit redistribution, storage and removal flags',
    () {
      for (final key in [
        'redistributionAllowed',
        'deviceStorageAllowed',
        'immediateRemovalRequired',
      ]) {
        for (final value in [
          null,
          !(term[key] as bool),
          term[key].toString(),
          1,
        ]) {
          final invalid = {...term, key: value};
          expect(
            () => release.buildRows([store], [invalid], built),
            throwsFormatException,
          );
          expect(
            () => release.buildRows(
              [store],
              [
                term,
                {...invalid, 'approvalId': 'unused'},
              ],
              built,
            ),
            throwsFormatException,
          );
        }
        expect(
          () => release.buildRows(
            [store],
            [
              {...term}..remove(key),
            ],
            built,
          ),
          throwsFormatException,
        );
      }
    },
  );
  test(
    'public row includes only approved fields, credits and earliest deadline',
    () {
      final row = release.buildRows([store], [term], built).single;
      expect(row['validUntil'], '2027-01-02T00:00:00Z');
      expect(row['attribution'], ['店舗提供']);
      expect(row.containsKey('approvalId'), isFalse);
    },
  );
  test(
    'release rejects placeholder IDs and text even with matching approvals',
    () {
      for (final change in [
        for (final key in ['id', 'buildingId'])
          for (final prefix in ['DeV', 'demo', 'FIXTURE', 'test', 'mock'])
            for (final suffix in ['', '-1', '_1']) {key: '$prefix$suffix'},
        for (final word in ['仮店舗', '仮料理', '青葉街区', '開発用ダミー'])
          {'floor': '1F・$word'},
      ]) {
        final updated = {...values, ...change};
        final shared = {'storeId': updated['id'], 'values': updated};
        expect(
          () => release.buildRows(
            [
              {...store, ...shared},
            ],
            [
              {...term, ...shared},
            ],
            built,
          ),
          throwsFormatException,
          reason: change.toString(),
        );
      }
    },
  );
  test('release rejects fixtures, missing approvals, altered values and expired permissions', () {
    for (final (s, t) in [
      ({...store, 'origin': 'fixture'}, term),
      ({...store, 'approvalIds': []}, term),
      ({...store, 'editor': 'reviewer'}, term),
      (
        store,
        {
          ...term,
          'values': {...values, 'dish': 'Unapproved'},
        },
      ),
      (store, {...term, 'deviceStorageAllowed': false}),
      (store, {...term, 'licenseExpiry': '2026-12-29T00:00:00Z'}),
    ]) {
      expect(() => release.buildRows([s], [t], built), throwsFormatException);
    }
  });
}
