import 'package:server_core/server_core.dart';

import '../models/aggregated_item.dart';
import 'plus_favourites.dart';
import 'plus_streaming.dart';
import 'plus_trending.dart';
import 'plus_websites.dart';

/// Lenny: forgiving matching for search, so typos, missing words and
/// punctuation still find things ("bold beautful", "beyond gates").
class PlusFuzzy {
  PlusFuzzy._();

  static List<String> _words(String text) => text
      .toLowerCase()
      .replaceAll('&', ' and ')
      .replaceAll(RegExp(r"['’]"), '')
      .split(RegExp(r'[^a-z0-9]+'))
      .where((w) => w.isNotEmpty && w != 'the' && w != 'a' && w != 'of')
      .toList();

  static int _distance(String a, String b, int max) {
    if ((a.length - b.length).abs() > max) return max + 1;
    var prev = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
      var best = cur[0];
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        cur[j] = [prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost]
            .reduce((x, y) => x < y ? x : y);
        if (cur[j] < best) best = cur[j];
      }
      if (best > max) return max + 1;
      prev = cur;
    }
    return prev[b.length];
  }

  /// 0 for no match, higher for a better one.
  static int score(String query, String text) {
    final q = _words(query);
    final t = _words(text);
    if (q.isEmpty || t.isEmpty) return 0;
    final joinedQ = q.join(' ');
    final joinedT = t.join(' ');
    if (joinedT == joinedQ) return 100;
    if (joinedT.startsWith(joinedQ)) return 90;
    if (joinedT.contains(joinedQ)) return 80;
    var total = 0;
    for (final word in q) {
      var best = 0;
      for (final w in t) {
        if (w == word) {
          best = 10;
        } else if (w.startsWith(word) && word.length >= 2) {
          best = best < 8 ? 8 : best;
        } else if (word.length >= 4) {
          final allowed = word.length >= 7 ? 2 : 1;
          final d = _distance(word, w.length > word.length + 2 ? w.substring(0, word.length) : w, allowed);
          if (d <= allowed && best < 6) best = 6 - d;
        }
      }
      if (best == 0) return 0;
      total += best;
    }
    return (total * 7 / q.length).round().clamp(1, 79);
  }

  static bool matches(String query, String text) => score(query, text) > 0;
}

/// Lenny: the extra places search looks: Live TV channels and what's on,
/// Trending, streaming favourites and websites.
class PlusSearchExtras {
  PlusSearchExtras._();

  static ({DateTime at, List<Map<String, dynamic>> items})? _channels;
  static ({DateTime at, List<Map<String, dynamic>> items})? _programmes;

  static Future<List<Map<String, dynamic>>> _allChannels(
    MediaServerClient client,
  ) async {
    final cached = _channels;
    if (cached != null &&
        DateTime.now().difference(cached.at) < const Duration(minutes: 10)) {
      return cached.items;
    }
    final response = await client.liveTvApi.getChannels(limit: 5000);
    final items = [
      for (final raw in response['Items'] as List? ?? const [])
        if (raw is Map) raw.cast<String, dynamic>(),
    ];
    _channels = (at: DateTime.now(), items: items);
    return items;
  }

  static Future<List<Map<String, dynamic>>> _allProgrammes(
    MediaServerClient client,
  ) async {
    final cached = _programmes;
    if (cached != null &&
        DateTime.now().difference(cached.at) < const Duration(minutes: 10)) {
      return cached.items;
    }
    final now = DateTime.now();
    final response = await client.liveTvApi.getGuide(
      startDate: now,
      endDate: now.add(const Duration(hours: 6)),
      enableImages: false,
      enableUserData: false,
    );
    final items = [
      for (final raw in response['Items'] as List? ?? const [])
        if (raw is Map) raw.cast<String, dynamic>(),
    ];
    _programmes = (at: DateTime.now(), items: items);
    return items;
  }

  static List<AggregatedItem> _best(
    String query,
    Iterable<AggregatedItem> items, {
    int limit = 20,
  }) {
    final scored = [
      for (final item in items)
        if (PlusFuzzy.score(query, item.name) case final s when s > 0)
          (s, item),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final (_, item) in scored.take(limit)) item];
  }

  /// Channels whose name matches.
  static Future<List<AggregatedItem>> channels(
    MediaServerClient client,
    String query,
  ) async {
    try {
      final all = await _allChannels(client);
      return _best(query, [
        for (final raw in all)
          AggregatedItem(
            id: '${raw['Id']}',
            serverId: client.baseUrl,
            rawData: raw,
          ),
      ]);
    } catch (_) {
      return const [];
    }
  }

  /// Programmes on now or in the next six hours whose title matches.
  static Future<List<AggregatedItem>> programmes(
    MediaServerClient client,
    String query,
  ) async {
    try {
      final all = await _allProgrammes(client);
      final now = DateTime.now();
      return _best(query, [
        for (final raw in all)
          if (DateTime.tryParse('${raw['EndDate'] ?? ''}')?.isAfter(now) ?? true)
            AggregatedItem(
              id: '${raw['Id']}',
              serverId: client.baseUrl,
              rawData: raw,
            ),
      ], limit: 30);
    } catch (_) {
      return const [];
    }
  }

  /// Trending titles, streaming favourites and websites that match, as
  /// cards that open the service's app or the website.
  static Future<List<AggregatedItem>> saved(String query) async {
    final out = <AggregatedItem>[];
    final seen = <String>{};
    try {
      for (final f in await PlusFavourites.load()) {
        if (PlusFuzzy.matches(query, f.name) && seen.add(f.name.toLowerCase())) {
          out.add(f);
        }
      }
    } catch (_) {}
    try {
      final rows = await PlusTrending.load();
      for (final MapEntry(key: serviceName, value: titles) in rows.entries) {
        final service = plusStreamingServiceNamed(serviceName);
        if (service == null) continue;
        for (final t in titles) {
          if (!PlusFuzzy.matches(query, t.name) ||
              !seen.add(t.name.toLowerCase())) {
            continue;
          }
          out.add(
            AggregatedItem(
              id: 'trend:${service.name}:${t.name}',
              serverId: 'seerr',
              rawData: {
                'Name': t.name,
                'Type': t.type,
                'Subtitle': 'Trending on ${plusServiceLabel(service)}',
                'PosterPath': t.poster ?? '',
                'ProductionYear': ?t.year,
                'PlusStreamingService': service.name,
              },
            ),
          );
        }
      }
    } catch (_) {}
    try {
      for (final site in await PlusWebsites.load()) {
        if (!PlusFuzzy.matches(query, site.name)) continue;
        out.add(
          AggregatedItem(
            id: 'site:${site.url}',
            serverId: 'seerr',
            rawData: {
              'Name': site.name,
              'Type': 'PlusTile',
              'Subtitle': 'Website',
              'PlusExternal': 'site',
              'PlusExternalId': site.url,
            },
          ),
        );
      }
    } catch (_) {}
    return out;
  }
}
