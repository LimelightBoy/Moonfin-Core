import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Lenny: a website saved in Settings > Lenny > Websites, shown as a tile.
class PlusWebsite {
  const PlusWebsite({required this.name, required this.url});

  final String name;
  final String url;

  Map<String, String> toJson() => {'name': name, 'url': url};

  /// The site's name from its address, when none was given.
  static String nameFor(String url) {
    final host = Uri.tryParse(url)?.host ?? url;
    final bare = host.startsWith('www.') ? host.substring(4) : host;
    final first = bare.split('.').first;
    return first.isEmpty ? url : first[0].toUpperCase() + first.substring(1);
  }
}

class PlusWebsites {
  PlusWebsites._();

  static const _key = 'plus_websites';

  static Future<List<PlusWebsite>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return [];
      return [
        for (final e in jsonDecode(raw) as List)
          if (e is Map && e['url'] is String)
            PlusWebsite(
              name: '${e['name'] ?? ''}'.isEmpty
                  ? PlusWebsite.nameFor(e['url'] as String)
                  : '${e['name']}',
              url: e['url'] as String,
            ),
      ];
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(List<PlusWebsite> sites) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode([for (final s in sites) s.toJson()]),
    );
  }

  static Future<void> add(String name, String url) async {
    final sites = await load();
    final link = url.contains('://') ? url : 'https://$url';
    sites.add(
      PlusWebsite(
        name: name.trim().isEmpty ? PlusWebsite.nameFor(link) : name.trim(),
        url: link,
      ),
    );
    await save(sites);
  }
}


/// Lenny: each website's own logo, for its tile on Home and the corner badge
/// on titles saved from it. The best icon a page offers is kept when you
/// visit it in Lenny's browser; until then Google's copy of its icon is used.
class PlusSiteLogos {
  PlusSiteLogos._();

  static const _key = 'lenny_site_logos';
  static Map<String, String> _known = {};
  static bool _loaded = false;

  static String hostOf(String url) {
    final host = (Uri.tryParse(url)?.host ?? '').toLowerCase();
    return host.startsWith('www.') ? host.substring(4) : host;
  }

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      if (raw != null) {
        _known = {
          for (final e in (jsonDecode(raw) as Map).entries) '${e.key}': '${e.value}',
        };
      }
    } catch (_) {}
  }

  /// The logo for [url]'s site, or null when it has no address.
  static String? logoFor(String url) {
    final host = hostOf(url);
    if (host.isEmpty) return null;
    return _known[host] ??
        'https://www.google.com/s2/favicons?domain=$host&sz=256';
  }

  /// Keeps the icon a page offered, for the site it's on.
  static Future<void> remember(String pageUrl, String iconUrl) async {
    final host = hostOf(pageUrl);
    if (host.isEmpty || iconUrl.isEmpty || _known[host] == iconUrl) return;
    _known[host] = iconUrl;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, jsonEncode(_known));
    } catch (_) {}
  }
}
