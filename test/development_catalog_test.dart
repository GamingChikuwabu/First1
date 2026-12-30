import 'dart:convert';
import 'dart:io';

import 'package:first1/features/store/data/catalog_asset_service.dart';
import 'package:first1/features/store/domain/catalog.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/validate_catalog.dart' as tool;

/// 開発台帳の選択、検証、更新の境界を確認する。
void main() {
  const path = 'assets/development/catalog.json';
  final source = File(path).readAsStringSync();
  final catalog = Catalog.parse(source);
  final built = catalog.builtAt;
  final end = catalog.byId.values.single.validUntil;
  final warnings = <String>[];
  const tick = Duration(microseconds: 1);

  test('only development selects the dummy catalog', () {
    expect(CatalogAssetService.assetPath('development'), path);
    for (final flavor in ['production', 'acceptance', null, 'unknown']) {
      expect(CatalogAssetService.assetPath(flavor), 'assets/catalog.json');
    }
  });

  test(
    'valid from builtAt up to but excluding expiry, warns below 30 days',
    () {
      void verify(DateTime now) =>
          tool.verifyDevelopment(source, now, warnings.add);
      expect(() => verify(built.subtract(tick)), throwsFormatException);
      verify(built);
      final threshold = end.subtract(const Duration(days: 30));
      verify(threshold);
      expect(warnings, isEmpty);
      verify(threshold.add(tick));
      expect(warnings.single, contains('refresh-dev'));
      expect(() => verify(end), throwsFormatException);
    },
  );

  test(
    'rejects invalid links, non-development IDs, shared or long-lived data',
    () {
      final late = built.add(const Duration(days: 365, seconds: 1));
      for (final change in [
        {'postUrl': 'https://example.org/'},
        {'mapUrl': 'http://www.google.com/'},
        {'id': 'solo'},
        {'buildingId': 'solo'},
        {'exclusive': false},
        {'validUntil': late.toIso8601String().replaceFirst('.000Z', 'Z')},
      ]) {
        final data = jsonDecode(source) as Map<String, dynamic>;
        (data['stores'] as List).single.addAll(change);
        expect(
          () => tool.verifyDevelopment(jsonEncode(data), built, warnings.add),
          throwsFormatException,
        );
      }
      final rows = jsonDecode(source) as Map<String, dynamic>;
      final stores = rows['stores'] as List;
      stores.add({
        ...stores.single as Map,
        'id': 'dev-2',
        'buildingId': 'dev-2',
      });
      expect(
        () => tool.verifyDevelopment(jsonEncode(rows), built, warnings.add),
        throwsFormatException,
      );
    },
  );

  test(
    'refresh renews an expired catalog for exactly 365 days from UTC midnight',
    () {
      final now = end.add(const Duration(days: 1, hours: 12));
      final refreshed = tool.refreshDevelopment(source, now);
      tool.verifyDevelopment(refreshed, now, warnings.add);
      final next = Catalog.parse(refreshed);
      expect(next.revision, catalog.revision + 1);
      expect(next.builtAt, DateTime.utc(now.year, now.month, now.day));
      expect(
        next.byId.values.single.validUntil.difference(next.builtAt),
        const Duration(days: 365),
      );
    },
  );
}
