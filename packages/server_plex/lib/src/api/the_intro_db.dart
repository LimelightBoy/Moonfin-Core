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

  /// Lenny: how the last lookup ended, for the player's first-play notice:
  /// `found`, `none` (asked, nothing saved), `noIds` (couldn't ask) or
  /// `trouble` (TheIntroDB down). [lastOutcomeItemId] is the item it was for.
  static String? lastOutcome;
  static String? lastOutcomeItemId;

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
    // Every id Plex knows, tried in turn: a show listed under its TVDB id
    // may only have timestamps submitted against its TMDB or IMDb one.
    final candidates = <MapEntry<String, Object>>[
      if (int.tryParse(ids['tvdb'] ?? '') case final tvdb?)
        MapEntry('tvdb_id', tvdb),
      if (int.tryParse(ids['tmdb'] ?? '') case final tmdb?)
        MapEntry('tmdb_id', tmdb),
      if (ids['imdb'] case final imdb? when imdb.startsWith('tt'))
        MapEntry('imdb_id', imdb),
    ];
    if (candidates.isEmpty) {
      lastOutcome = 'noIds';
      lastOutcomeItemId = itemId;
      lastLookup =
          "Episode $season×$episode: Plex gave no TVDB, TMDB or IMDb id "
          'for this show, so TheIntroDB could not be asked. Fix the match in '
          'Plex (Fix Match, then Refresh Metadata).';
      return const [];
    }

    final cacheKey =
        '$itemId|${candidates.map((e) => '${e.key}=${e.value}').join('&')}'
        '|$season|$episode';
    final cached = _cache[cacheKey];
    if (cached != null) {
      lastOutcome = cached.isEmpty ? 'none' : 'found';
      lastOutcomeItemId = itemId;
      return cached;
    }

    final tried = <String>[];
    List<Map<String, dynamic>> result = const [];
    var serverTrouble = false;
    for (final id in candidates) {
      final query = <String, dynamic>{
        id.key: id.value,
        'season': ?season,
        'episode': ?episode,
        // Helps TheIntroDB pick the right cut when a show has several
        // versions.
        if (durationMs != null && durationMs > 0) 'duration_ms': durationMs,
      };
      final name = switch (id.key) {
        'tvdb_id' => 'TVDB',
        'tmdb_id' => 'TMDB',
        _ => 'IMDb',
      };
      try {
        final response = await _dio.get<dynamic>(
          '/media',
          queryParameters: query,
          options: Options(validateStatus: (s) => s != null && s < 600),
        );
        final status = response.statusCode ?? 0;
        final data = response.data;
        if (status == 200 && data is Map) {
          result = _parse(itemId, data, durationMs);
        }
        if (status >= 500) serverTrouble = true;
        final found = {for (final s in result) s['Type']}.join(', ');
        tried.add(
          '$name ${id.value}: ${status >= 500
              ? 'TheIntroDB had a problem'
              : result.isNotEmpty
              ? '$found found'
              : 'no timestamps submitted yet'}',
        );
      } catch (_) {
        serverTrouble = true;
        tried.add("$name ${id.value}: couldn't reach TheIntroDB");
      }
      if (result.isNotEmpty) break;
    }
    final what = season == null ? 'Film' : 'S$season E$episode';
    lastLookup = result.isEmpty && serverTrouble
        ? '$what: TheIntroDB is having problems right now. Lenny will try '
              'again next time you play it. (${tried.join('; ')})'
        : '$what: ${tried.join('; ')}.';
    lastOutcome = result.isNotEmpty
        ? 'found'
        : serverTrouble
        ? 'trouble'
        : 'none';
    lastOutcomeItemId = itemId;
    // Trouble on their side isn't kept, so the next play asks again.
    if (result.isEmpty && serverTrouble) return const [];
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
