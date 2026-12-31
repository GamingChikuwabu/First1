import 'dart:convert';
import 'dart:io';

import 'package:first1/features/store/domain/catalog.dart';
import 'package:first1/features/store/domain/store_link.dart';

/// リポジトリ直下で [args] に従って配布用または開発用台帳を生成・検証する。
///
/// `generate PREVIOUS_REVISION NEW_REVISION` は生成時刻を一度だけ取得する。
/// `verify PREVIOUS_REVISION` は生成記録と最新の承認内容を配布物と照合する。
void main(List<String> args) {
  if (args.length == 1 &&
      const {'verify-dev', 'refresh-dev'}.contains(args.first)) {
    try {
      final asset = File('assets/development/catalog.json');
      final now = DateTime.now().toUtc();
      if (args.first == 'refresh-dev') {
        asset.writeAsStringSync(
          refreshDevelopment(asset.readAsStringSync(), now),
          flush: true,
        );
      }
      verifyDevelopment(asset.readAsStringSync(), now, stderr.writeln);
    } catch (_) {
      stderr.writeln(
        'Invalid development catalog. Check schema, IDs and validity. Run refresh-dev for expiry.',
      );
      exitCode = 1;
    }
    return;
  }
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

const _lifetime = Duration(days: 365);

Catalog _developmentCatalog(String source) {
  final catalog = Catalog.parse(source);
  if (catalog.byId.length != 1) invalid();
  final store = catalog.byId.values.single;
  if (!store.exclusive ||
      !store.id.startsWith('dev-') ||
      !store.buildingId.startsWith('dev-')) {
    invalid();
  }
  return catalog;
}

/// [nowUtc] 時点で開発台帳を検証し、残り 30 日未満なら [warn] に通知する。
void verifyDevelopment(
  String source,
  DateTime nowUtc,
  void Function(String) warn,
) {
  final catalog = _developmentCatalog(source);
  final end = catalog.byId.values.single.validUntil;
  if (nowUtc.isBefore(catalog.builtAt) ||
      !nowUtc.isBefore(end) ||
      end.difference(catalog.builtAt) > _lifetime) {
    invalid();
  }
  if (end.difference(nowUtc) < const Duration(days: 30)) {
    warn('Development catalog expires in less than 30 days. Run refresh-dev.');
  }
}

/// 失効済みの台帳も更新できるよう、[nowUtc] の日付から新しい有効期間を設定する。
String refreshDevelopment(String source, DateTime nowUtc) {
  final catalog = _developmentCatalog(source);
  final built = DateTime.utc(nowUtc.year, nowUtc.month, nowUtc.day);
  final data = jsonDecode(source) as Map<String, dynamic>;
  data['revision'] = catalog.revision + 1;
  data['builtAt'] = built.toIso8601String().replaceFirst('.000Z', 'Z');
  (data['stores'] as List).single['validUntil'] = built
      .add(_lifetime)
      .toIso8601String()
      .replaceFirst('.000Z', 'Z');
  return '${const JsonEncoder.withIndent('  ').convert(data)}\n';
}

final _placeholderId = RegExp(
  r'^(dev|demo|fixture|test|mock)([-_]|$)',
  caseSensitive: false,
);
final _placeholderText = RegExp('仮店舗|仮料理|青葉街区|開発用ダミー');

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
    if (approvals.containsKey(id) ||
        t['redistributionAllowed'] != true ||
        t['deviceStorageAllowed'] != true ||
        t['immediateRemovalRequired'] != false) {
      invalid();
    }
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
        _placeholderId.hasMatch(id) ||
        _placeholderId.hasMatch(clean(values['buildingId'])) ||
        _placeholderText.hasMatch(jsonEncode(values))) {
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
