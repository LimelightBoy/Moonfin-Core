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
