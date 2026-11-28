import 'package:dio/dio.dart';

/// Community skip timestamps from TheIntroDB (theintrodb.org).
///
/// Plex only detects intros and credits for servers with a Plex Pass, so an
/// episode on any other server comes back with no markers at all. This fills
/// that gap with crowdsourced timestamps, looked up by the show's TVDB, TMDB
/// or IMDb id plus the season and episode number.
class TheIntroDb {
  TheIntroDb([Dio? dio])
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: 'https://api.theintrodb.org/v4',
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 5),
              responseType: ResponseType.json,
              // A 404 just means nobody has submitted this episode yet.
              validateStatus: (status) => status != null && status < 500,
            ),
          );

  final Dio _dio;

  /// What the last lookup asked and found, for Moonfin Plus settings to show
  /// when skipping doesn't seem to work.
  static String? lastLookup;

  /// TheIntroDB's segment names as the app's segment types.
  static const _segmentTypes = {
    'intro': 'Intro',
    'recap': 'Recap',
    'credits': 'Outro',
    'preview': 'Preview',
  };

  /// Results by lookup, so replaying or reopening an episode doesn't ask again.
  final Map<String, List<Map<String, dynamic>>> _cache = {};

  /// The segments for one episode (pass [season] and [episode]) or a movie,
  /// in the same shape as the server's own media segments. [ids] holds the
  /// provider ids by lower-case name: `tvdb`, `tmdb` and `imdb`. Never throws;
  /// any failure is just an empty list.
  Future<List<Map<String, dynamic>>> segments({
    required String itemId,
    required Map<String, String> ids,
    int? season,
    int? episode,
    int? durationMs,
  }) async {
    final query = <String, dynamic>{};
    if (int.tryParse(ids['tvdb'] ?? '') case final tvdb?) {
      query['tvdb_id'] = tvdb;
    } else if (int.tryParse(ids['tmdb'] ?? '') case final tmdb?) {
      query['tmdb_id'] = tmdb;
    } else if (ids['imdb'] case final imdb? when imdb.startsWith('tt')) {
      query['imdb_id'] = imdb;
    } else {
      lastLookup =
          "Episode $season×$episode: Plex gave no TVDB, TMDB or IMDb id "
          'for this show, so TheIntroDB could not be asked. Fix the match in '
          'Plex (Fix Match, then Refresh Metadata).';
      return const [];
    }
    if (season != null) query['season'] = season;
    if (episode != null) query['episode'] = episode;
    // Helps TheIntroDB pick the right cut when a show has several versions.
    if (durationMs != null && durationMs > 0) {
      query['duration_ms'] = durationMs;
    }

    final cacheKey = '$itemId|${query.entries.map((e) => '${e.key}=${e.value}').join('&')}';
    final cached = _cache[cacheKey];
    if (cached != null) return cached;

    List<Map<String, dynamic>> result = const [];
    try {
      final response = await _dio.get<dynamic>('/media', queryParameters: query);
      final data = response.data;
      if (response.statusCode == 200 && data is Map) {
        result = _parse(itemId, data, durationMs);
      }
      final kinds = {for (final s in result) s['Type']}.join(', ');
      lastLookup =
          '${query.entries.where((e) => e.key.endsWith('_id')).map((e) => '${e.key} ${e.value}').join(', ')}'
          '${season == null ? '' : ', S$season E$episode'}: '
          '${response.statusCode == 404 ? 'no timestamps submitted yet' : result.isEmpty ? 'no segments found' : 'found $kinds'}.';
    } catch (e) {
      // Offline, timed out or an unexpected reply: just no community segments.
      lastLookup = "Couldn't reach TheIntroDB: $e";
      return const [];
    }
    _cache[cacheKey] = result;
    return result;
  }

  List<Map<String, dynamic>> _parse(
    String itemId,
    Map<dynamic, dynamic> data,
    int? durationMs,
  ) {
    final segments = <Map<String, dynamic>>[];
    for (final MapEntry(key: name, value: type) in _segmentTypes.entries) {
      final list = data[name];
      if (list is! List) continue;
      for (final timestamp in list) {
        if (timestamp is! Map) continue;
        // A missing start means the very beginning, and a missing end means
        // it runs to the end of the video.
        final start = (timestamp['start_ms'] as num?)?.toInt() ?? 0;
        final end = (timestamp['end_ms'] as num?)?.toInt() ?? durationMs;
        if (end == null || end <= start) continue;
        segments.add({
          'Id': '$itemId-tidb-$name-$start',
          'ItemId': itemId,
          'Type': type,
          'StartTicks': start * 10000,
          'EndTicks': end * 10000,
        });
      }
    }
    return segments;
  }
}
