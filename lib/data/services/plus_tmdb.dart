import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';

import '../../preference/user_preferences.dart';
import '../models/aggregated_item.dart';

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
        return tmdb == null ? null : tv(tmdb);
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
  Map<String, dynamic>? peek(AggregatedItem item) {
    final id = int.tryParse(item.tmdbId ?? '');
    if (id == null) return null;
    final path = item.type == 'Series' ? '/tv/$id' : '/movie/$id';
    final query = item.type == 'Series'
        ? {'append_to_response': 'external_ids'}
        : null;
    return _cache['$path?${query ?? ''}']?.$2;
  }
}
