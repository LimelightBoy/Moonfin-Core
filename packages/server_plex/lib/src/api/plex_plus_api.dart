import 'package:dio/dio.dart';

import '../plex_item_mapper.dart';
import 'plex_apis.dart';

/// A movie or TV section of the Plex server.
class PlexPlusSection {
  const PlexPlusSection({
    required this.key,
    required this.title,
    required this.type,
  });

  final String key;
  final String title;

  /// `movie`, `show`, `artist` or `photo`.
  final String type;
}

/// One possible match Plex offers for a film or show.
class PlexPlusMatch {
  const PlexPlusMatch({
    required this.guid,
    required this.name,
    required this.year,
    required this.score,
    required this.thumb,
    required this.summary,
  });

  final String guid;
  final String name;
  final int? year;
  final int score;
  final String? thumb;
  final String summary;
}

/// One poster Plex can use for an item.
class PlexPlusPoster {
  const PlexPlusPoster({
    required this.key,
    required this.thumb,
    required this.provider,
    required this.selected,
  });

  /// What Plex wants back to pick this one.
  final String key;
  final String thumb;
  final String provider;
  final bool selected;
}

/// The extra Plex calls Lenny makes for its own features: scanning libraries,
/// reading every title for plot search and recommendations, and Plex's own
/// related titles.
class PlexPlusApi {
  PlexPlusApi(this._dio, [this._token]);

  final Dio _dio;
  final String? Function()? _token;

  /// A full address for a Plex image path, with the token, for showing it.
  String imageUrl(String path) {
    if (path.startsWith('http')) return path;
    final token = _token?.call();
    final sep = path.contains('?') ? '&' : '?';
    return '${_dio.options.baseUrl}$path'
        '${token == null ? '' : '${sep}X-Plex-Token=${Uri.encodeQueryComponent(token)}'}';
  }

  /// Plex's possible matches for a film or show, best first. [title] and
  /// [year] search for something else when the automatic match is wrong.
  Future<List<PlexPlusMatch>> matches(
    String ratingKey, {
    String? title,
    int? year,
  }) async {
    final container = await plexContainer(
      _dio,
      '/library/metadata/$ratingKey/matches',
      {
        'manual': 1,
        if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
        if (year != null) 'year': year,
        'language': 'en',
      },
    );
    final results = container['SearchResult'] as List? ?? const [];
    return [
      for (final r in results)
        if (r is Map && r['guid'] != null)
          PlexPlusMatch(
            guid: '${r['guid']}',
            name: '${r['name'] ?? ''}',
            year: int.tryParse('${r['year'] ?? ''}'),
            score: int.tryParse('${r['score'] ?? ''}') ?? 0,
            thumb: r['thumb'] == null ? null : imageUrl('${r['thumb']}'),
            summary: '${r['summary'] ?? ''}',
          ),
    ];
  }

  /// Matches a film or show to [match] and has Plex fetch its details and
  /// artwork again. Saved on the server, so every app sees it.
  Future<void> applyMatch(String ratingKey, PlexPlusMatch match) async {
    await _dio.put<dynamic>(
      '/library/metadata/$ratingKey/match',
      queryParameters: {
        'guid': match.guid,
        'name': match.name,
        if (match.year != null) 'year': match.year,
      },
    );
    _library = null;
  }

  /// Every poster Plex can offer for an item, the chosen one marked.
  Future<List<PlexPlusPoster>> posters(String ratingKey) async {
    final container = await plexContainer(
      _dio,
      '/library/metadata/$ratingKey/posters',
    );
    return [
      for (final p in container['Metadata'] as List? ?? const [])
        if (p is Map && (p['key'] ?? p['ratingKey']) != null)
          PlexPlusPoster(
            key: '${p['ratingKey'] ?? p['key']}',
            thumb: imageUrl('${p['thumb'] ?? p['key']}'),
            provider: '${p['provider'] ?? 'Plex'}',
            selected: p['selected'] == true || p['selected'] == 1,
          ),
    ];
  }

  /// Makes [poster] the item's poster on the server.
  Future<void> setPoster(String ratingKey, PlexPlusPoster poster) async {
    await _dio.put<dynamic>(
      '/library/metadata/$ratingKey/poster',
      queryParameters: {'url': poster.key},
    );
  }

  /// Has Plex fetch an item's details and artwork again.
  Future<void> refreshMetadata(String ratingKey) async {
    await _dio.put<dynamic>('/library/metadata/$ratingKey/refresh');
  }

  List<Map<String, dynamic>>? _library;
  DateTime? _libraryAt;

  Future<List<PlexPlusSection>> sections() async {
    final container = await plexContainer(_dio, '/library/sections');
    return [
      for (final dir in container['Directory'] as List? ?? const [])
        if (dir is Map && dir['key'] != null)
          PlexPlusSection(
            key: '${dir['key']}',
            title: '${dir['title'] ?? ''}',
            type: '${dir['type'] ?? ''}',
          ),
    ];
  }

  /// Asks Plex to look for new files in one library, or every one when
  /// [sectionKey] is null. Plex scans in the background, so this returns as
  /// soon as the scan has started.
  Future<int> scan([String? sectionKey]) async {
    final keys = sectionKey != null
        ? [sectionKey]
        : [for (final s in await sections()) s.key];
    for (final key in keys) {
      await _dio.get<dynamic>('/library/sections/$key/refresh');
    }
    _library = null;
    return keys.length;
  }

  /// Every movie and show on the server, as Plex metadata, kept for 30
  /// minutes. Each carries its summary, genres, studio, collections and top
  /// cast, which is what plot search and the recommendations read.
  Future<List<Map<String, dynamic>>> library({bool refresh = false}) async {
    final at = _libraryAt;
    if (!refresh &&
        _library != null &&
        at != null &&
        DateTime.now().difference(at) < const Duration(minutes: 30)) {
      return _library!;
    }
    final out = <Map<String, dynamic>>[];
    for (final section in await sections()) {
      if (section.type != 'movie' && section.type != 'show') continue;
      try {
        final container = await plexContainer(
          _dio,
          '/library/sections/${section.key}/all',
          {'includeGuids': 1},
        );
        for (final m in container['Metadata'] as List? ?? const []) {
          if (m is Map<String, dynamic>) {
            out.add({...m, 'librarySectionID': m['librarySectionID'] ?? section.key});
          }
        }
      } catch (_) {
        // One broken library shouldn't empty the rest.
      }
    }
    _library = out;
    _libraryAt = DateTime.now();
    return out;
  }

  /// Plex's own "related" hub for a title, as Plex metadata.
  Future<List<Map<String, dynamic>>> related(String ratingKey) async {
    try {
      final container = await plexContainer(
        _dio,
        '/hubs/metadata/$ratingKey/related',
        {'count': 30},
      );
      return [
        for (final hub in container['Hub'] as List? ?? const [])
          if (hub is Map)
            for (final m in hub['Metadata'] as List? ?? const [])
              if (m is Map<String, dynamic>) m,
      ];
    } catch (_) {
      return const [];
    }
  }

  /// One title with its full tags and file details.
  Future<Map<String, dynamic>?> metadata(String ratingKey) async {
    final container = await plexContainer(
      _dio,
      '/library/metadata/$ratingKey',
      {'includeGuids': 1},
    );
    final first = (container['Metadata'] as List? ?? const []).firstOrNull;
    return first is Map<String, dynamic> ? first : null;
  }

  /// The most watched films and shows on the server, most first.
  Future<List<Map<String, dynamic>>> topWatched({int count = 10}) async {
    final all = <Map<String, dynamic>>[];
    for (final section in await sections()) {
      if (section.type != 'movie' && section.type != 'show') continue;
      try {
        final container = await plexContainer(
          _dio,
          '/library/sections/${section.key}/all',
          {
            'sort': 'viewCount:desc',
            'X-Plex-Container-Start': 0,
            'X-Plex-Container-Size': count,
          },
        );
        for (final m in container['Metadata'] as List? ?? const []) {
          if (m is Map<String, dynamic>) all.add(m);
        }
      } catch (_) {}
    }
    int views(Map<String, dynamic> m) =>
        ((m['viewCount'] ?? m['viewedLeafCount'] ?? 0) as num).toInt();
    all.removeWhere((m) => views(m) == 0);
    all.sort((a, b) => views(b).compareTo(views(a)));
    return all.take(count).toList();
  }

  /// Recently watched titles, newest first, for "Because you watched".
  Future<List<Map<String, dynamic>>> recentlyWatched({int count = 10}) async {
    try {
      final container = await plexContainer(
        _dio,
        '/status/sessions/history/all',
        {'sort': 'viewedAt:desc', 'X-Plex-Container-Size': 60},
      );
      return [
        for (final m in container['Metadata'] as List? ?? const [])
          if (m is Map<String, dynamic>) m,
      ];
    } catch (_) {
      return const [];
    }
  }

  static Map<String, dynamic> toJellyfin(Map<String, dynamic> plex) =>
      plexItemToJellyfin(plex);
}
