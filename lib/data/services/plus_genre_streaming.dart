import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';

import '../../preference/user_preferences.dart';
import '../../util/seasonal_country.dart';
import 'plus_streaming.dart';
import 'plus_trending.dart';

/// Lenny: one title in a genre on one of your streaming services.
class PlusGenreTitle {
  const PlusGenreTitle({
    required this.tmdbId,
    required this.name,
    required this.isShow,
    required this.service,
    this.poster,
    this.backdrop,
    this.year,
    this.overview,
  });

  final int tmdbId;
  final String name;
  final bool isShow;
  final String service;
  final String? poster;
  final String? backdrop;
  final int? year;
  final String? overview;
}

/// TMDB's genre ids for a Plex genre name: (film id, show id).
(int?, int?) _tmdbGenre(String name) {
  final n = name.toLowerCase().replaceAll('&', 'and').replaceAll(RegExp(r'[^a-z]'), '');
  return switch (n) {
    'action' => (28, 10759),
    'adventure' => (12, 10759),
    'actionadventure' || 'actionandadventure' => (28, 10759),
    'animation' || 'anime' => (16, 16),
    'comedy' => (35, 35),
    'crime' => (80, 80),
    'documentary' => (99, 99),
    'drama' => (18, 18),
    'family' => (10751, 10751),
    'kids' || 'children' => (10751, 10762),
    'fantasy' => (14, 10765),
    'sciencefiction' || 'scifi' => (878, 10765),
    'scififantasy' || 'scifiandfantasy' => (878, 10765),
    'history' || 'historical' => (36, null),
    'horror' => (27, null),
    'music' || 'musical' => (10402, null),
    'mystery' => (9648, 9648),
    'romance' => (10749, null),
    'thriller' || 'suspense' => (53, null),
    'war' => (10752, 10768),
    'warandpolitics' => (10752, 10768),
    'western' => (37, 37),
    'reality' || 'realitytv' => (null, 10764),
    'news' => (null, 10763),
    'talk' || 'talkshow' => (null, 10767),
    'soap' => (null, 10766),
    'tvmovie' => (10770, null),
    _ => (null, null),
  };
}

/// Lenny: popular titles in a genre on the streaming services you use (the
/// ones switched on for Trending), a few from each, kept for six hours.
class PlusGenreStreaming {
  PlusGenreStreaming._();

  static final _cache = <String, ({DateTime at, List<PlusGenreTitle> titles})>{};

  /// [films] and [shows] say which kinds the genre page holds.
  static Future<List<PlusGenreTitle>> load(
    String genre, {
    bool films = true,
    bool shows = true,
  }) async {
    final (movieId, tvId) = _tmdbGenre(genre);
    final wantFilms = films && movieId != null;
    final wantShows = shows && tvId != null;
    if (!wantFilms && !wantShows) return const [];
    if (!GetIt.instance.isRegistered<UserPreferences>()) return const [];
    final key = GetIt.instance<UserPreferences>().get(UserPreferences.tmdbApiKey).trim();
    if (key.isEmpty) return const [];
    final cacheKey = '$genre|$wantFilms|$wantShows';
    final cached = _cache[cacheKey];
    if (cached != null && DateTime.now().difference(cached.at) < const Duration(hours: 6)) {
      return cached.titles;
    }
    final off = await PlusTrending.off();
    final services = [
      for (final s in plusTrendingServices)
        if (!off.contains(s.name)) s,
    ];
    final dio = Dio(
      BaseOptions(
        baseUrl: 'https://api.themoviedb.org/3',
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
      ),
    );
    final region = deviceCountryCode() ?? 'GB';

    Future<List<PlusGenreTitle>> discover(PlusStreamingService s, bool tv) async {
      try {
        final r = await dio.get<Map<String, dynamic>>(
          '/discover/${tv ? 'tv' : 'movie'}',
          queryParameters: {
            'api_key': key,
            'watch_region': s.regionOr(region),
            'with_watch_providers': '${await plusProviderId(s, key)}',
            'with_watch_monetization_types': 'flatrate|free|ads',
            'with_genres': '${tv ? tvId : movieId}',
            'sort_by': 'popularity.desc',
            'include_adult': 'false',
            'language': 'en-GB',
            'vote_count.gte': '50',
            'page': 1,
          },
        );
        return [
          for (final j in (r.data?['results'] as List? ?? const []).take(5))
            if (j is Map<String, dynamic>)
              () {
                final date = (tv ? j['first_air_date'] : j['release_date']) as String?;
                String? img(Object? p, String size) =>
                    p is String && p.isNotEmpty ? 'https://image.tmdb.org/t/p/$size$p' : null;
                return PlusGenreTitle(
                  tmdbId: (j['id'] as num).toInt(),
                  name: '${(tv ? j['name'] : j['title']) ?? ''}',
                  isShow: tv,
                  service: s.name,
                  poster: img(j['poster_path'], 'w342'),
                  backdrop: img(j['backdrop_path'], 'w1280'),
                  year: date != null && date.length >= 4 ? int.tryParse(date.substring(0, 4)) : null,
                  overview: j['overview'] as String?,
                );
              }(),
        ];
      } catch (e) {
        debugPrint('[PlusGenreStreaming] ${s.name}: $e');
        return const [];
      }
    }

    final lists = await Future.wait([
      for (final s in services) ...[
        if (wantFilms) discover(s, false),
        if (wantShows) discover(s, true),
      ],
    ]);
    // Taking turns, so every service shows near the front.
    final seen = <String>{};
    final out = <PlusGenreTitle>[];
    final longest = lists.fold<int>(0, (m, l) => l.length > m ? l.length : m);
    for (var i = 0; i < longest; i++) {
      for (final l in lists) {
        if (i >= l.length) continue;
        final t = l[i];
        if (t.name.isEmpty || !seen.add('${t.isShow}:${t.tmdbId}')) continue;
        out.add(t);
      }
    }
    final titles = out.take(30).toList();
    _cache[cacheKey] = (at: DateTime.now(), titles: titles);
    return titles;
  }
}
