import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../preference/user_preferences.dart';
import '../models/aggregated_item.dart';
import 'plus_streaming.dart';

/// Lenny's own TMDB lookups, with the user's TMDB key: show status, studio
/// and network logos, and air dates for the calendar. Answers are kept for
/// six hours.
class PlusTmdb {
  PlusTmdb._();

  static final instance = PlusTmdb._();


  static const _ttl = Duration(hours: 6);
  static const imageBase = 'https://image.tmdb.org/t/p/';

  final _dio = Dio(
    BaseOptions(
      baseUrl: 'https://api.themoviedb.org/3',
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 12),
      validateStatus: (s) => s != null && s < 500,
    ),
  );

  final _cache = <String, (DateTime, Map<String, dynamic>?)>{};
  final _inFlight = <String, Future<Map<String, dynamic>?>>{};

  String get _key => GetIt.instance.isRegistered<UserPreferences>()
      ? GetIt.instance<UserPreferences>().get(UserPreferences.tmdbApiKey).trim()
      : '';

  bool get hasKey => _key.isNotEmpty;

  /// Lenny: any TMDB call, for features with their own lookups.
  Future<Map<String, dynamic>?> fetch(
    String path, [
    Map<String, dynamic>? query,
  ]) => _get(path, query);

  Future<Map<String, dynamic>?> _get(
    String path, [
    Map<String, dynamic>? query,
  ]) {
    final key = _key;
    if (key.isEmpty) return Future.value(null);
    final cacheKey = '$path?${query ?? ''}';
    final cached = _cache[cacheKey];
    if (cached != null && DateTime.now().difference(cached.$1) < _ttl) {
      return Future.value(cached.$2);
    }
    final running = _inFlight[cacheKey];
    if (running != null) return running;
    final future = () async {
      try {
        final response = await _dio.get<dynamic>(
          path,
          queryParameters: {...?query, 'api_key': key},
        );
        final data = response.statusCode == 200 && response.data is Map
            ? (response.data as Map).cast<String, dynamic>()
            : null;
        _cache[cacheKey] = (DateTime.now(), data);
        return data;
      } catch (e) {
        debugPrint('[PlusTmdb] $path failed: $e');
        return null;
      }
    }();
    _inFlight[cacheKey] = future;
    return future.whenComplete(() => _inFlight.remove(cacheKey));
  }

  /// A show with its next and last episodes, networks, studios and the
  /// other ids.
  Future<Map<String, dynamic>?> tv(int id) =>
      _get('/tv/$id', {'append_to_response': 'external_ids'});

  Future<Map<String, dynamic>?> movie(int id) => _get('/movie/$id');

  Future<Map<String, dynamic>?> season(int id, int season) =>
      _get('/tv/$id/season/$season');

  /// The TMDB id for a show known only by its TVDB or IMDb id.
  Future<int?> findTv({int? tvdb, String? imdb}) async {
    final Map<String, dynamic>? data;
    if (tvdb != null) {
      data = await _get('/find/$tvdb', {'external_source': 'tvdb_id'});
    } else if (imdb != null && imdb.startsWith('tt')) {
      data = await _get('/find/$imdb', {'external_source': 'imdb_id'});
    } else {
      return null;
    }
    final list = data?['tv_results'];
    if (list is List && list.isNotEmpty && list.first is Map) {
      return ((list.first as Map)['id'] as num?)?.toInt();
    }
    return null;
  }

  /// The TMDB details for a library item, when it has a TMDB id.
  Future<Map<String, dynamic>?> forItem(AggregatedItem item) async {
    final id = int.tryParse(item.tmdbId ?? '');
    switch (item.type) {
      case 'Series':
        final tmdb =
            id ??
            await findTv(
              tvdb: int.tryParse(
                item.providerIds['Tvdb'] ?? item.providerIds['tvdb'] ?? '',
              ),
              imdb: item.imdbId,
            );
        // No ids at all: look it up by name and year.
        final found = tmdb ??
            (item.name.isEmpty
                ? null
                : await searchTv(item.name, year: item.productionYear));
        if (found != null) _foundTv[item.id] = found;
        return found == null ? null : tv(found);
      case 'Movie':
        return id == null ? null : movie(id);
      default:
        return null;
    }
  }

  /// The UK age rating (or the US one when there's no UK rating) for a
  /// title, for when Plex has none.
  Future<String?> ageRating(AggregatedItem item) async {
    final id = int.tryParse(item.tmdbId ?? '');
    if (id == null) return null;
    if (item.type == 'Movie') {
      final data = await _get('/movie/$id/release_dates');
      final results = data?['results'] as List? ?? const [];
      for (final country in const ['GB', 'US']) {
        for (final r in results) {
          if (r is Map && r['iso_3166_1'] == country) {
            for (final d in r['release_dates'] as List? ?? const []) {
              final cert = d is Map ? '${d['certification'] ?? ''}'.trim() : '';
              if (cert.isNotEmpty) return cert;
            }
          }
        }
      }
    } else if (item.type == 'Series') {
      final data = await _get('/tv/$id/content_ratings');
      final results = data?['results'] as List? ?? const [];
      for (final country in const ['GB', 'US']) {
        for (final r in results) {
          if (r is Map && r['iso_3166_1'] == country) {
            final cert = '${r['rating'] ?? ''}'.trim();
            if (cert.isNotEmpty) return cert;
          }
        }
      }
    }
    return null;
  }

  /// Continuing, Ended or Cancelled for a show, from TMDB's status.
  static String? statusLabel(Map<String, dynamic>? show) =>
      switch (show?['status']) {
        'Returning Series' || 'In Production' || 'Planned' || 'Pilot' =>
          'Continuing',
        'Ended' => 'Ended',
        'Canceled' => 'Cancelled',
        _ => null,
      };

  /// Logo pictures of the networks and studios behind a title, at most four.
  static List<String> logos(Map<String, dynamic>? details) {
    final out = <String>[];
    for (final list in [details?['networks'], details?['production_companies']]) {
      if (list is! List) continue;
      for (final company in list) {
        if (company is! Map) continue;
        final path = company['logo_path'];
        if (path is String && path.isNotEmpty) {
          final url = '${imageBase}w154$path';
          if (!out.contains(url)) out.add(url);
        }
        if (out.length >= 4) return out;
      }
    }
    return out;
  }

  /// What's already known for [item], with no network call.
  /// Shows found by their TVDB or IMDb number, or by name, keyed by item.
  final _foundTv = <String, int>{};

  Map<String, dynamic>? peek(AggregatedItem item) {
    final id = int.tryParse(item.tmdbId ?? '') ??
        (item.type == 'Series' ? _foundTv[item.id] : null);
    if (id == null) return null;
    final path = item.type == 'Series' ? '/tv/$id' : '/movie/$id';
    final query = item.type == 'Series'
        ? {'append_to_response': 'external_ids'}
        : null;
    return _cache['$path?${query ?? ''}']?.$2;
  }

  /// Lenny: where a title streams in the UK, from TMDB's watch providers
  /// (data by JustWatch). Subscription services only, by TMDB provider id
  /// and name, in TMDB's order.
  Future<List<(int, String)>> watchProviders(AggregatedItem item) async {
    var id = int.tryParse(item.tmdbId ?? '');
    if (item.type != 'Series' && item.type != 'Movie') return const [];
    final isTv = item.type == 'Series';
    if (id == null && isTv) {
      final details = await forItem(item);
      id = (details?['id'] as num?)?.toInt();
    }
    if (id == null) return const [];
    final data = await _get('/${isTv ? 'tv' : 'movie'}/$id/watch/providers');
    final results = data?['results'];
    if (results is! Map) return const [];
    final region = results['GB'] ?? results['US'];
    if (region is! Map) return const [];
    // Subscriptions, plus free and with-ads services (ITVX, Tubi).
    final seen = <int>{};
    return [
      for (final kind in const ['flatrate', 'free', 'ads'])
        for (final p in region[kind] as List? ?? const [])
          if (p is Map &&
              p['provider_id'] is num &&
              seen.add((p['provider_id'] as num).toInt()))
            ((p['provider_id'] as num).toInt(), '${p['provider_name'] ?? ''}'),
    ];
  }

  /// Lenny: titles like [item] that stream on the viewer's services in the
  /// UK, as cards for the Similar tab. Each card names its service in
  /// `LennyService`; ones in the library already are left out by the caller.
  Future<List<AggregatedItem>> streamingSimilar(
    AggregatedItem item, {
    Set<String> off = const {},
  }) async {
    if (!hasKey) return const [];
    final isTv = item.type == 'Series';
    if (!isTv && item.type != 'Movie') return const [];
    var id = int.tryParse(item.tmdbId ?? '');
    if (id == null && isTv) {
      final details = await forItem(item);
      id = (details?['id'] as num?)?.toInt();
    }
    if (id == null) return const [];
    final kind = isTv ? 'tv' : 'movie';
    final lists = await Future.wait([
      _get('/$kind/$id/recommendations'),
      _get('/$kind/$id/similar'),
    ]);
    final seen = <int>{};
    final candidates = <Map>[];
    for (final data in lists) {
      for (final r in data?['results'] as List? ?? const []) {
        if (r is Map && r['id'] is num && seen.add((r['id'] as num).toInt())) {
          candidates.add(r);
        }
      }
    }
    final out = <AggregatedItem>[];
    for (final r in candidates.take(24)) {
      final tmdb = (r['id'] as num).toInt();
      final providers = await _get('/$kind/$tmdb/watch/providers');
      final region = (providers?['results'] as Map?)?['GB'];
      if (region is! Map) continue;
      PlusStreamingService? service;
      for (final k in const ['flatrate', 'free', 'ads']) {
        for (final p in region[k] as List? ?? const []) {
          if (p is! Map) continue;
          final s = plusServiceForProvider('${p['provider_name'] ?? ''}');
          if (s != null && !off.contains(s.name)) {
            service = s;
            break;
          }
        }
        if (service != null) break;
      }
      if (service == null) continue;
      final name = '${r['title'] ?? r['name'] ?? ''}';
      final date = '${r['release_date'] ?? r['first_air_date'] ?? ''}';
      out.add(
        AggregatedItem(
          id: 'tmdb:lenny:$kind:$tmdb',
          serverId: 'lenny',
          rawData: {
            'Id': 'tmdb:lenny:$kind:$tmdb',
            'Name': name,
            'Type': isTv ? 'Series' : 'Movie',
            'PosterPath': r['poster_path'],
            'BackdropPath': r['backdrop_path'],
            'Overview': r['overview'],
            if (date.length >= 4) 'ProductionYear': int.tryParse(date.substring(0, 4)),
            'ProviderIds': {'Tmdb': '$tmdb'},
            'LennyService': service.name,
          },
        ),
      );
    }
    return out;
  }

  /// Next episode due for a show, as TMDB has it, when it's known already
  /// (no network call): its air date and season/episode numbers.
  ({DateTime date, int? season, int? episode})? nextEpisode(
    AggregatedItem show,
  ) {
    final next = peek(show)?['next_episode_to_air'];
    if (next is! Map) {
      // Lenny: TVmaze (free, no key) when TMDB doesn't know.
      return PlusTvmazeNext.of(show);
    }
    final date = DateTime.tryParse('${next['air_date'] ?? ''}');
    if (date == null) return null;
    return (
      date: date,
      season: (next['season_number'] as num?)?.toInt(),
      episode: (next['episode_number'] as num?)?.toInt(),
    );
  }

  /// Searches TMDB for a show by name, for rows of shows not in the library.
  Future<int?> searchTv(String name, {int? year}) async {
    final data = await _get('/search/tv', {
      'query': name,
      if (year != null) 'first_air_date_year': '$year',
    });
    final results = data?['results'];
    if (results is List && results.isNotEmpty && results.first is Map) {
      return ((results.first as Map)['id'] as num?)?.toInt();
    }
    return null;
  }

  /// Logo image URLs of streaming services, by TMDB provider id (GB).
  Future<Map<int, String>> providerLogos() async {
    final data = await _get('/watch/providers/movie', {'watch_region': 'GB'});
    final out = <int, String>{};
    for (final r in data?['results'] as List? ?? const []) {
      if (r is! Map) continue;
      final id = (r['provider_id'] as num?)?.toInt();
      final logo = r['logo_path'] as String?;
      if (id != null && logo != null) {
        out[id] = 'https://image.tmdb.org/t/p/w300$logo';
      }
    }
    return out;
  }

  /// One season of a show, with its episodes.
  Future<Map<String, dynamic>?> tvSeason(int id, int season) =>
      _get('/tv/$id/season/$season');

  /// TMDB's discover list for a service's browse screen.
  Future<Map<String, dynamic>?> discover(
    String type,
    Map<String, dynamic> query,
  ) => _get('/discover/$type', query);

  /// TMDB's genres for films or shows.
  Future<Map<String, dynamic>?> genres(String type) =>
      _get('/genre/$type/list', {'language': 'en-GB'});

  /// Films and shows matching a search, for the search screen.
  /// Lenny: the closest film or show to [name], for saved titles' details.
  Future<Map<String, dynamic>?> searchOne(
    String name, {
    required bool show,
    int? year,
  }) async {
    final data = await _get('/search/${show ? 'tv' : 'movie'}', {
      'query': name,
      'language': 'en-GB',
      if (year != null) (show ? 'first_air_date_year' : 'year'): '$year',
    });
    final results = data?['results'];
    if (results is List && results.isNotEmpty && results.first is Map) {
      return (results.first as Map).cast<String, dynamic>();
    }
    // A year that's out by one finds nothing, so try again without it.
    if (year != null) return searchOne(name, show: show);
    return null;
  }

  /// Lenny: a UK streaming service [name] is on, for titles saved without
  /// one, so Play knows which app to open.
  Future<String?> ukServiceFor(String name, {required bool show, int? year}) async {
    if (!hasKey) return null;
    final hit = await searchOne(name, show: show, year: year);
    final id = (hit?['id'] as num?)?.toInt();
    if (id == null) return null;
    final data = await _get('/${show ? 'tv' : 'movie'}/$id/watch/providers');
    final region = (data?['results'] as Map?)?['GB'];
    if (region is! Map) return null;
    for (final k in const ['flatrate', 'free', 'ads']) {
      for (final p in region[k] as List? ?? const []) {
        if (p is! Map) continue;
        final s = plusServiceForProvider('${p['provider_name'] ?? ''}');
        if (s != null) return s.name;
      }
    }
    return null;
  }

  /// Lenny: everything a saved title's details page shows, in one call.
  Future<Map<String, dynamic>?> fullDetails(int id, {required bool show}) =>
      _get('/${show ? 'tv' : 'movie'}/$id', {
        'language': 'en-GB',
        'include_video_language': 'en,null',
        'include_image_language': 'en,null',
        'append_to_response': show
            ? 'credits,external_ids,recommendations,content_ratings,videos,images'
            : 'credits,external_ids,recommendations,release_dates,videos,images',
      });

  static final _backdrops = <String, Future<String?>>{};
  static Map<String, String>? _keptBackdrops;
  static const _backdropsKey = 'lenny_backdrops_v1';

  /// Lenny: a wide background picture for a saved title, looked up once and
  /// kept between visits.
  Future<String?> backdropFor(String title, {required bool show, int? year}) {
    final key = '$show|$title|$year';
    return _backdrops.putIfAbsent(key, () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        _keptBackdrops ??= () {
          try {
            final raw = prefs.getString(_backdropsKey);
            return raw == null ? <String, String>{} : (jsonDecode(raw) as Map).cast<String, String>();
          } catch (_) {
            return <String, String>{};
          }
        }();
        final kept = _keptBackdrops![key];
        if (kept != null) return kept;
        final hit = await searchOne(title, show: show, year: year);
        final path = hit?['backdrop_path'];
        if (path is! String || path.isEmpty) {
          _backdrops.remove(key);
          return null;
        }
        final url = '${imageBase}w1280$path';
        _keptBackdrops![key] = url;
        await prefs.setString(_backdropsKey, jsonEncode(_keptBackdrops));
        return url;
      } catch (_) {
        _backdrops.remove(key);
        return null;
      }
    });
  }

  /// Lenny: the title's logo in [details] (from [fullDetails]), English
  /// first, as a PNG path for [imageBase], or null when it has none.
  static String? logoPath(Map<String, dynamic> details) {
    final logos = [
      for (final l in (details['images'] as Map?)?['logos'] as List? ?? const [])
        if (l is Map && l['file_path'] is String) l,
    ];
    if (logos.isEmpty) return null;
    int score(Map l) =>
        (l['iso_639_1'] == 'en' ? 2 : l['iso_639_1'] == null ? 1 : 0);
    logos.sort((a, b) {
      final s = score(b).compareTo(score(a));
      if (s != 0) return s;
      return ((b['vote_average'] as num?) ?? 0).compareTo((a['vote_average'] as num?) ?? 0);
    });
    // TMDB serves every logo as a PNG too, which keeps its see-through edges.
    return '${logos.first['file_path']}'.replaceFirst(RegExp(r'\.svg$'), '.png');
  }

  /// Lenny: the best YouTube trailer in [details] (from [fullDetails]):
  /// an official trailer first, then any trailer, then a teaser.
  static String? trailerKey(Map<String, dynamic> details) {
    final videos = [
      for (final v in (details['videos'] as Map?)?['results'] as List? ?? const [])
        if (v is Map && v['site'] == 'YouTube' && '${v['key'] ?? ''}'.isNotEmpty) v,
    ];
    int score(Map v) =>
        (v['type'] == 'Trailer' ? 4 : v['type'] == 'Teaser' ? 2 : 0) +
        (v['official'] == true ? 1 : 0);
    videos.removeWhere((v) => score(v) < 2);
    if (videos.isEmpty) return null;
    videos.sort((a, b) => score(b).compareTo(score(a)));
    return '${videos.first['key']}';
  }

  Future<Map<String, dynamic>?> searchMulti(String query) =>
      _get('/search/multi', {'query': query, 'language': 'en-GB'});
}


/// Lenny: next-episode dates from TVmaze, fetched in the background the first
/// time a show asks and handed back from then on.
class PlusTvmazeNext {
  PlusTvmazeNext._();

  static final _found =
      <String, ({DateTime date, int? season, int? episode})?>{};
  static final _asked = <String>{};
  static final _dio = Dio(
    BaseOptions(
      baseUrl: 'https://api.tvmaze.com',
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 8),
      validateStatus: (s) => s != null && s < 500,
    ),
  );

  /// Bumped when a new date arrives, so rows can redraw.
  static final ValueNotifier<int> changed = ValueNotifier<int>(0);

  static final _posters = <String, String>{};

  /// A show's poster from TVmaze, for a library show without one. Null
  /// until it arrives ([changed] fires then).
  static String? posterOf(AggregatedItem show) {
    if (show.type != 'Series') return null;
    final key = show.name.toLowerCase();
    final found = _posters[key];
    if (found != null) return found;
    if (!_asked.contains(key) && _asked.length < 200 && _asked.add(key)) {
      unawaited(_fetch(show, key));
    }
    return null;
  }

  static ({DateTime date, int? season, int? episode})? of(AggregatedItem show) {
    if (show.type != 'Series') return null;
    final key = show.name.toLowerCase();
    if (_found.containsKey(key)) return _found[key];
    if (_asked.length < 200 && _asked.add(key)) unawaited(_fetch(show, key));
    return null;
  }

  static Future<void> _fetch(AggregatedItem show, String key) async {
    try {
      final imdb = show.imdbId;
      final res = imdb != null
          ? await _dio.get<dynamic>(
              '/lookup/shows',
              queryParameters: {'imdb': imdb},
            )
          : await _dio.get<dynamic>(
              '/singlesearch/shows',
              queryParameters: {'q': show.name},
            );
      final id = res.data is Map ? (res.data as Map)['id'] : null;
      if (id is! num) {
        _found[key] = null;
        return;
      }
      final next = await _dio.get<dynamic>(
        '/shows/${id.toInt()}',
        queryParameters: {'embed': 'nextepisode'},
      );
      final body = next.data;
      final image = body is Map ? body['image'] : null;
      if (image is Map) {
        final url = (image['original'] ?? image['medium']) as String?;
        if (url != null) {
          _posters[key] = url;
          changed.value++;
        }
      }
      final embedded = body is Map ? body['_embedded'] : null;
      final ep = embedded is Map ? embedded['nextepisode'] : null;
      final date = ep is Map ? DateTime.tryParse('${ep['airdate'] ?? ''}') : null;
      _found[key] = date == null
          ? null
          : (
              date: date,
              season: (ep['season'] as num?)?.toInt(),
              episode: (ep['number'] as num?)?.toInt(),
            );
      if (date != null) changed.value++;
    } catch (e) {
      debugPrint('[PlusTvmazeNext] ${show.name}: $e');
    }
  }
}
