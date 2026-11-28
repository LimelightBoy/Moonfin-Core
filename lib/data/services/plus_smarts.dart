import 'dart:math';

import 'package:server_plex/server_plex.dart';

/// Lenny: plot search and "Because you watched" picks, worked out on the
/// device from the Plex library, for a server with no Moonbase.
class PlusSmarts {
  PlusSmarts._();

  static const _stopWords = {
    'the', 'and', 'for', 'with', 'about', 'from', 'that', 'this', 'into',
    'film', 'movie', 'show', 'series', 'where', 'who', 'what', 'when',
    'some', 'they', 'their', 'there', 'one', 'set', 'like', 'its', 'are',
    'was', 'his', 'her', 'has', 'have', 'over', 'after', 'gets', 'get',
  };

  /// Lower-case word stems: "heists" and "heist" both become "heist".
  static List<String> _words(String text) => [
    for (final raw in text.toLowerCase().split(RegExp(r'[^a-z0-9]+')))
      if (raw.length >= 3 && !_stopWords.contains(raw)) _stem(raw),
  ];

  static String _stem(String w) {
    for (final suffix in const ['ing', 'ers', 'ies', 'es', 'ed', 's']) {
      if (w.length > suffix.length + 3 && w.endsWith(suffix)) {
        return w.substring(0, w.length - suffix.length);
      }
    }
    return w;
  }

  static List<String> _tags(Object? list) => [
    for (final tag in list as List? ?? const [])
      if (tag is Map && tag['tag'] is String) (tag['tag'] as String),
  ];

  /// Titles whose plot, title or genres match the words in [query], best
  /// first. Needs at least two words; one word is left to the normal search.
  static Future<List<Map<String, dynamic>>> search(
    PlexMediaServerClient client,
    String query, {
    int limit = 20,
  }) async {
    final words = _words(query).toSet();
    if (words.length < 2) return const [];
    final library = await client.plus.library();
    final scored = <(double, Map<String, dynamic>)>[];
    for (final m in library) {
      final title = _words('${m['title'] ?? ''}').toSet();
      final plot = _words(
        '${m['summary'] ?? ''} ${m['tagline'] ?? ''}',
      ).toSet();
      final genres = _words(_tags(m['Genre']).join(' ')).toSet();
      var hits = 0;
      var score = 0.0;
      for (final w in words) {
        final inTitle = title.contains(w);
        final inPlot = plot.contains(w);
        final inGenre = genres.contains(w);
        if (inTitle || inPlot || inGenre) hits++;
        if (inTitle) score += 3;
        if (inPlot) score += 2;
        if (inGenre) score += 1.5;
      }
      // Most of the words have to be there, not just one common one.
      if (hits < max(2, (words.length * 0.6).ceil())) continue;
      scored.add((score + hits * 2, m));
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return [
      for (final (_, m) in scored.take(limit)) plexItemToJellyfin(m),
    ];
  }

  /// Titles like [seed], scored by shared genres, cast, directors, studio
  /// and collections, with Plex's own related titles given a head start.
  static Future<List<Map<String, dynamic>>> similar(
    PlexMediaServerClient client,
    String ratingKey, {
    int limit = 20,
    Set<String> exclude = const {},
  }) async {
    final seed = await client.plus.metadata(ratingKey);
    if (seed == null) return const [];
    final library = await client.plus.library();
    final related = {
      for (final m in await client.plus.related(ratingKey)) '${m['ratingKey']}',
    };
    Set<String> tagSet(Map<dynamic, dynamic> m, String key) =>
        _tags(m[key]).map((t) => t.toLowerCase()).toSet();
    final seedGenres = tagSet(seed, 'Genre');
    final seedCast = tagSet(seed, 'Role');
    final seedDirectors = tagSet(seed, 'Director');
    final seedCollections = tagSet(seed, 'Collection');
    final seedStudio = '${seed['studio'] ?? ''}'.toLowerCase();
    final seedYear = (seed['year'] as num?)?.toInt();

    final scored = <(double, Map<String, dynamic>)>[];
    for (final m in library) {
      final key = '${m['ratingKey']}';
      if (key == ratingKey || exclude.contains(key)) continue;
      if (m['type'] != seed['type'] &&
          !(seed['type'] == 'episode' && m['type'] == 'show')) {
        continue;
      }
      var score = related.contains(key) ? 4.0 : 0.0;
      score += tagSet(m, 'Genre').intersection(seedGenres).length * 2.0;
      score += tagSet(m, 'Role').intersection(seedCast).length * 1.5;
      score += tagSet(m, 'Director').intersection(seedDirectors).length * 2.5;
      // A shared collection is usually the same franchise.
      score += tagSet(m, 'Collection').intersection(seedCollections).length * 5.0;
      if (seedStudio.isNotEmpty &&
          '${m['studio'] ?? ''}'.toLowerCase() == seedStudio) {
        score += 1.5;
      }
      final year = (m['year'] as num?)?.toInt();
      if (seedYear != null && year != null && (year - seedYear).abs() <= 5) {
        score += 0.5;
      }
      if (score >= 3) scored.add((score, m));
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return [
      for (final (_, m) in scored.take(limit)) plexItemToJellyfin(m),
    ];
  }
}
