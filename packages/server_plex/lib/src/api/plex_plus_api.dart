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

/// The extra Plex calls Lenny makes for its own features: scanning libraries,
/// reading every title for plot search and recommendations, and Plex's own
/// related titles.
class PlexPlusApi {
  PlexPlusApi(this._dio);

  final Dio _dio;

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
