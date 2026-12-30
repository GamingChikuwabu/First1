/// 店舗から開ける外部リンクの用途。
enum StoreLink { post, map }

/// [raw] を [type] 用に正規化し、許可されないリンクには [FormatException] を投げる。
String normalizeLink(String raw, StoreLink type) {
  Never invalid() => throw const FormatException('Invalid link');
  final uri = Uri.tryParse(raw);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.port != 443 ||
      uri.authority.contains('@') ||
      raw.contains(r'\')) {
    invalid();
  }
  final args = Map.of(uri.queryParametersAll)
    ..removeWhere((k, _) => k.startsWith('utm_'));
  if (type == StoreLink.post) {
    if (uri.host != 'www.instagram.com' ||
        !RegExp(r'^/(p|reel)/[A-Za-z0-9_-]+/$').hasMatch(uri.path) ||
        args.isNotEmpty) {
      invalid();
    }
    return 'https://www.instagram.com${uri.path}';
  }
  if (uri.host != 'www.google.com' ||
      uri.path != '/maps/search/' ||
      args.length != 3 ||
      args['api']?.singleOrNull != '1') {
    invalid();
  }
  String value(String key) {
    final s = args[key]?.singleOrNull;
    if (s == null || s.trim().isEmpty) invalid();
    return Uri.encodeComponent(s);
  }

  return 'https://www.google.com/maps/search/?api=1&query=${value('query')}&query_place_id=${value('query_place_id')}';
}
