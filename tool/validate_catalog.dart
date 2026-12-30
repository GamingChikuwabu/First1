import 'dart:convert';
import 'dart:io';

import 'package:first1/features/store/domain/catalog.dart';
import 'package:first1/features/store/domain/store_link.dart';

/// リポジトリ直下で [args] に従って配布用台帳を生成または検証する。
///
/// `generate PREVIOUS_REVISION NEW_REVISION` は生成時刻を一度だけ取得する。
/// `verify PREVIOUS_REVISION` は生成記録と最新の承認内容を配布物と照合する。
void main(List<String> args) {
  try {
    if (args.length < 2) invalid();
    final previous = int.parse(args[1]);
    const root = 'private/catalog';
    final record = File('$root/build.json');
    final asset = File('assets/catalog.json');
    final generate = args.first == 'generate';
    if (!generate && args.first != 'verify') invalid();
    final DateTime built;
    final int revision;
    if (generate && args.length == 3) {
      final now = DateTime.now().toUtc();
      built = DateTime.fromMillisecondsSinceEpoch(
        now.millisecondsSinceEpoch ~/ 1000 * 1000,
        isUtc: true,
      );
      revision = int.parse(args[2]);
    } else if (!generate && args.length == 2) {
      final m = fields(
        strictJson(record.readAsStringSync()),
        'revision builtAt',
      );
      built = utcSecond(m['builtAt']);
      revision = m['revision'] as int;
    } else {
      invalid();
    }
    if (previous < 0 || revision <= previous) invalid();
    final date = built.toIso8601String().replaceFirst('.000Z', 'Z');
    final stores =
        strictJson(File('$root/stores.json').readAsStringSync()) as List;
    final terms =
        strictJson(File('$root/terms.json').readAsStringSync()) as List;
    final rows = buildRows(stores, terms, built);
    final payload = {
      'schemaVersion': 1,
      'revision': revision,
      'builtAt': date,
      'stores': rows,
    };
    final output = '${const JsonEncoder.withIndent('  ').convert(payload)}\n';
    Catalog.parse(output);
    if (generate) {
      asset.writeAsStringSync(output, flush: true);
      record.writeAsStringSync(
        jsonEncode({'revision': revision, 'builtAt': date}),
        flush: true,
      );
    }
    if (asset.readAsStringSync() != output ||
        Catalog.parse(asset.readAsStringSync()).byId.values
            .any((s) => !DateTime.now().toUtc().isBefore(s.validUntil))) {
      invalid();
    }
  } catch (_) {
    stderr.writeln(
      'Catalog validation failed. Check the private approvals, release record and public asset.',
    );
    exitCode = 1;
  }
}

/// [stores] と承認記録 [terms] を照合し、[built] 時点で配布できる行を作る。
List<Map<String, dynamic>> buildRows(
  List<dynamic> stores,
  List<dynamic> terms,
  DateTime built,
) {
  final approvals = <String, Map<String, dynamic>>{};
  for (final raw in terms) {
    final t = fields(
      raw,
      'approvalId storeId providerItemKey sourceUrl checkedAt licenseExpiry redistributionAllowed deviceStorageAllowed immediateRemovalRequired deletionConditions attribution values',
    );
    final id = clean(t['approvalId']);
    if (approvals.containsKey(id)) invalid();
    approvals[id] = t;
  }
  final rows = <Map<String, dynamic>>[];
  for (final raw in stores) {
    final s = fields(
      raw,
      'storeId editor approver approvalIds confirmedAt dishEndDate origin values',
    );
    final id = clean(s['storeId']);
    final values = fields(
      s['values'],
      'id name buildingId floor lat lon radiusM exclusive dish postUrl mapUrl',
    );
    if (s['origin'] != 'fieldVerified' ||
        values['id'] != id ||
        clean(s['editor']) == clean(s['approver']) ||
        RegExp(
          r'^(demo|fixture|test|mock)([-_]|$)',
          caseSensitive: false,
        ).hasMatch(id) ||
        RegExp('仮店舗|仮料理|青葉街区').hasMatch(jsonEncode(values))) {
      invalid();
    }
    final confirmed = utcSecond(s['confirmedAt']);
    if (confirmed.isAfter(built)) invalid();
    final deadlines = [
      confirmed.add(const Duration(days: 30)),
      if (s['dishEndDate'] != null) utcSecond(s['dishEndDate']),
    ];
    final covered = <String>{};
    final credits = <String>{};
    for (final key in s['approvalIds'] as List) {
      final t = approvals[key];
      if (t == null ||
          t['storeId'] != id ||
          t['redistributionAllowed'] != true ||
          t['deviceStorageAllowed'] != true ||
          t['immediateRemovalRequired'] != false ||
          utcSecond(t['checkedAt']).isAfter(built)) {
        invalid();
      }
      clean(t['providerItemKey']);
      clean(t['deletionConditions']);
      final uri = Uri.parse(clean(t['sourceUrl']));
      if (!uri.isScheme('https') || uri.host.isEmpty) invalid();
      final approved = t['values'] as Map<String, dynamic>;
      for (final entry in approved.entries) {
        if (!values.containsKey(entry.key) ||
            entry.value != values[entry.key]) {
          invalid();
        }
        covered.add(entry.key);
      }
      credits.addAll((t['attribution'] as List).map(clean));
      deadlines.add(utcSecond(t['licenseExpiry']));
    }
    if (!values.keys.every(covered.contains)) invalid();
    final end = deadlines.reduce((a, b) => a.isBefore(b) ? a : b);
    if (!built.isBefore(end)) invalid();
    rows.add({
      ...values,
      for (final (key, type) in [
        ('postUrl', StoreLink.post),
        ('mapUrl', StoreLink.map),
      ])
        if (values[key] != null) key: normalizeLink(clean(values[key]), type),
      'validUntil': end.toIso8601String().replaceFirst('.000Z', 'Z'),
      'attribution': credits.toList(),
    });
  }
  return rows;
}
