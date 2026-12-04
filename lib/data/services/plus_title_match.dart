import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'plus_tmdb.dart';

/// What Lenny found for a page or title: the proper name, year and cover.
class PlusTitleMatch {
  const PlusTitleMatch({
    required this.title,
    this.year,
    this.poster,
    this.isShow = false,
  });

  final String title;
  final int? year;
  final String? poster;
  final bool isShow;

  String get label => year == null ? title : '$title ($year)';
}

/// Lenny: finds a title's proper details. TMDB first (films and shows),
/// then TVmaze (shows only; free, no key).
class PlusTitleMatcher {
  PlusTitleMatcher._();

  static final _tvmaze = Dio(
    BaseOptions(
      baseUrl: 'https://api.tvmaze.com',
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 8),
      validateStatus: (s) => s != null && s < 500,
    ),
  );

  /// Tidies a web page's title into a searchable name and a year:
  /// "Watch 2 Fast 2 Furious (2003) Online Free HD | Site" gives
  /// ("2 Fast 2 Furious", 2003).
  static (String, int?) clean(String raw) {
    var t = raw.split(RegExp(r'\s[|–—]\s|\s-\s')).first.trim();
    int? year;
    final y = RegExp(r'[\(\[]?\b(19\d{2}|20\d{2})\b[\)\]]?').firstMatch(t);
    if (y != null) {
      year = int.tryParse(y.group(1)!);
      t = t.replaceRange(y.start, y.end, ' ');
    }
    t = t
        .replaceAll(
          RegExp(
            r'\b(watch|online|free|full movie|full episodes?|stream(ing)?|'
            r'hd|1080p|720p|4k|subbed|dubbed|movie|series)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return (t, year);
  }

  /// The best match for [rawTitle], or null when nothing fits.
  static Future<PlusTitleMatch?> find(String rawTitle) async {
    final (name, year) = clean(rawTitle);
    if (name.length < 2) return null;
    try {
      final tmdb = await _fromTmdb(name, year);
      if (tmdb != null) return tmdb;
    } catch (e) {
      debugPrint('[PlusTitleMatcher] TMDB: $e');
    }
    try {
      return await tvmazeShow(name, year: year);
    } catch (e) {
      debugPrint('[PlusTitleMatcher] TVmaze: $e');
      return null;
    }
  }

  static Future<PlusTitleMatch?> _fromTmdb(String name, int? year) async {
    final data = await PlusTmdb.instance.searchMulti(name);
    final results = [
      for (final r in data?['results'] as List? ?? const [])
        if (r is Map) r,
    ];
    Map? best;
    for (final r in results) {
      final type = r['media_type'];
      if (type != 'movie' && type != 'tv') continue;
      final date = '${r['release_date'] ?? r['first_air_date'] ?? ''}';
      final y = date.length >= 4 ? int.tryParse(date.substring(0, 4)) : null;
      if (year != null && y != null && (y - year).abs() > 1) continue;
      best = r;
      break;
    }
    if (best == null) return null;
    final date = '${best['release_date'] ?? best['first_air_date'] ?? ''}';
    final poster = best['poster_path'] as String?;
    return PlusTitleMatch(
      title: '${best['title'] ?? best['name'] ?? name}',
      year: date.length >= 4 ? int.tryParse(date.substring(0, 4)) : null,
      poster: poster == null ? null : 'https://image.tmdb.org/t/p/w500$poster',
      isShow: best['media_type'] == 'tv',
    );
  }

  /// A show from TVmaze, which needs no key.
  static Future<PlusTitleMatch?> tvmazeShow(String name, {int? year}) async {
    final res = await _tvmaze.get<dynamic>(
      '/search/shows',
      queryParameters: {'q': name},
    );
    final list = res.data;
    if (res.statusCode != 200 || list is! List) return null;
    for (final hit in list) {
      final show = hit is Map ? hit['show'] : null;
      if (show is! Map) continue;
      final premiered = '${show['premiered'] ?? ''}';
      final y = premiered.length >= 4
          ? int.tryParse(premiered.substring(0, 4))
          : null;
      if (year != null && y != null && (y - year).abs() > 1) continue;
      final image = show['image'];
      return PlusTitleMatch(
        title: '${show['name'] ?? name}',
        year: y,
        poster: image is Map
            ? (image['original'] ?? image['medium']) as String?
            : null,
        isShow: true,
      );
    }
    return null;
  }
}
