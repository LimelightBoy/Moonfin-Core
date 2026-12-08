import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'plus_streaming.dart';
import 'plus_tmdb.dart';
import 'plus_trending.dart';

/// Lenny: one film in a suggested collection.
class PlusCollectionFilm {
  const PlusCollectionFilm({
    required this.tmdbId,
    required this.title,
    this.year,
    this.poster,
    this.overview,
  });

  final int tmdbId;
  final String title;
  final int? year;
  final String? poster;
  final String? overview;

  Map<String, Object?> toJson() => {
    'i': tmdbId,
    't': title,
    'y': year,
    'p': poster,
    'o': overview,
  };

  static PlusCollectionFilm? fromJson(Object? j) {
    if (j is! Map || j['i'] is! num) return null;
    return PlusCollectionFilm(
      tmdbId: (j['i'] as num).toInt(),
      title: '${j['t'] ?? ''}',
      year: (j['y'] as num?)?.toInt(),
      poster: j['p'] as String?,
      overview: j['o'] as String?,
    );
  }
}

/// Lenny: a film franchise of three or more films, suggested for the top of
/// the Films tab.
class PlusCollection {
  const PlusCollection({
    required this.id,
    required this.name,
    required this.films,
    this.poster,
    this.backdrop,
    this.overview,
    this.service,
  });

  final int id;
  final String name;
  final List<PlusCollectionFilm> films;
  final String? poster;
  final String? backdrop;
  final String? overview;

  /// A streaming service at least one of its films is on in the UK.
  final String? service;

  Map<String, Object?> toJson() => {
    'i': id,
    'n': name,
    'p': poster,
    'b': backdrop,
    'o': overview,
    's': service,
    'f': [for (final f in films) f.toJson()],
  };

  static PlusCollection? fromJson(Object? j) {
    if (j is! Map || j['i'] is! num) return null;
    return PlusCollection(
      id: (j['i'] as num).toInt(),
      name: '${j['n'] ?? ''}',
      poster: j['p'] as String?,
      backdrop: j['b'] as String?,
      overview: j['o'] as String?,
      service: j['s'] as String?,
      films: [
        for (final f in j['f'] as List? ?? const [])
          ?PlusCollectionFilm.fromJson(f),
      ],
    );
  }
}

/// Lenny: finds film franchises worth discovering. It looks through what's
/// trending, popular and on UK streaming services, and keeps the franchises
/// with three or more released films. Refreshed once a day.
class PlusCollections {
  PlusCollections._();

  static const _key = 'lenny_suggested_collections_v1';
  static const _atKey = 'lenny_suggested_collections_at';

  static final changed = ValueNotifier<int>(0);
  static Future<List<PlusCollection>>? _running;

  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'^(the|a|an)\s+'), '')
      .replaceAll(RegExp(r'[^a-z0-9]+'), '');

  static String normTitle(String s) => _norm(s);

  /// The saved suggestions, fetching new ones when they're a day old.
  static Future<List<PlusCollection>> load() async {
    final p = await SharedPreferences.getInstance();
    final at = DateTime.fromMillisecondsSinceEpoch(p.getInt(_atKey) ?? 0);
    final cached = _decode(p.getString(_key));
    if (cached.isNotEmpty &&
        DateTime.now().difference(at) < const Duration(days: 1)) {
      return cached;
    }
    if (!PlusTmdb.instance.hasKey) return cached;
    final fresh = await (_running ??= _build().whenComplete(() => _running = null));
    if (fresh.isEmpty) return cached;
    await p.setString(_key, jsonEncode([for (final c in fresh) c.toJson()]));
    await p.setInt(_atKey, DateTime.now().millisecondsSinceEpoch);
    changed.value++;
    return fresh;
  }

  static List<PlusCollection> _decode(String? raw) {
    if (raw == null) return const [];
    try {
      return [
        for (final j in jsonDecode(raw) as List) ?PlusCollection.fromJson(j),
      ];
    } catch (_) {
      return const [];
    }
  }

  static Future<List<PlusCollection>> _build() async {
    final tmdb = PlusTmdb.instance;
    final off = await PlusTrending.off().catchError((Object _) => <String>{});
    // Films on UK services first, then what's trending and popular.
    final lists = await Future.wait([
      for (final page in [1, 2, 3])
        tmdb.fetch('/discover/movie', {
          'watch_region': 'GB',
          'with_watch_monetization_types': 'flatrate|free|ads',
          'sort_by': 'popularity.desc',
          'page': '$page',
        }),
      tmdb.fetch('/trending/movie/week'),
      tmdb.fetch('/trending/movie/week', {'page': '2'}),
      tmdb.fetch('/movie/popular', {'region': 'GB'}),
      tmdb.fetch('/movie/top_rated', {'region': 'GB'}),
    ].map((f) => f.catchError((Object _) => null)));
    final seen = <int>{};
    final films = <int>[];
    for (final data in lists) {
      for (final r in data?['results'] as List? ?? const []) {
        if (r is Map && r['id'] is num && seen.add((r['id'] as num).toInt())) {
          films.add((r['id'] as num).toInt());
        }
      }
    }

    // Which franchise each film belongs to, and a service it's on.
    final order = <int>[];
    final services = <int, String>{};
    for (var i = 0; i < films.length && i < 140; i += 10) {
      final batch = films.skip(i).take(10);
      final details = await Future.wait([
        for (final id in batch)
          tmdb
              .fetch('/movie/$id', {'append_to_response': 'watch/providers'})
              .catchError((Object _) => null),
      ]);
      for (final d in details) {
        final c = d?['belongs_to_collection'];
        if (c is! Map || c['id'] is! num) continue;
        final cid = (c['id'] as num).toInt();
        if (!order.contains(cid)) order.add(cid);
        if (services.containsKey(cid)) continue;
        final region =
            ((d?['watch/providers'] as Map?)?['results'] as Map?)?['GB'];
        if (region is! Map) continue;
        for (final k in const ['flatrate', 'free', 'ads']) {
          for (final p in region[k] as List? ?? const []) {
            if (p is! Map) continue;
            final s = plusServiceForProvider('${p['provider_name'] ?? ''}');
            if (s != null && !off.contains(s.name)) {
              services[cid] = s.name;
              break;
            }
          }
          if (services.containsKey(cid)) break;
        }
      }
    }

    final out = <PlusCollection>[];
    final today = DateTime.now();
    for (var i = 0; i < order.length && out.length < 40; i += 8) {
      final batch = order.skip(i).take(8);
      final details = await Future.wait([
        for (final id in batch)
          tmdb
              .fetch('/collection/$id', {'language': 'en-GB'})
              .catchError((Object _) => null),
      ]);
      for (final d in details) {
        if (d == null || d['id'] is! num) continue;
        final parts = <(DateTime, PlusCollectionFilm)>[];
        for (final f in d['parts'] as List? ?? const []) {
          if (f is! Map || f['id'] is! num) continue;
          final date = DateTime.tryParse('${f['release_date'] ?? ''}');
          // Only films that are out.
          if (date == null || date.isAfter(today)) continue;
          parts.add((
            date,
            PlusCollectionFilm(
              tmdbId: (f['id'] as num).toInt(),
              title: '${f['title'] ?? ''}',
              year: date.year,
              poster: _img(f['poster_path'], 'w342'),
              overview: f['overview'] as String?,
            ),
          ));
        }
        if (parts.length < 3) continue;
        parts.sort((a, b) => a.$1.compareTo(b.$1));
        final id = (d['id'] as num).toInt();
        out.add(
          PlusCollection(
            id: id,
            name: '${d['name'] ?? ''}'.replaceFirst(RegExp(r'\s+Collection$'), ''),
            poster: _img(d['poster_path'], 'w342'),
            backdrop: _img(d['backdrop_path'], 'w780'),
            overview: d['overview'] as String?,
            service: services[id],
            films: [for (final p in parts) p.$2],
          ),
        );
      }
    }
    // Ones you can watch on your services come first; the rest keep the
    // order they turned up in, most popular first.
    final onServices = [for (final c in out) if (c.service != null) c];
    final others = [for (final c in out) if (c.service == null) c];
    return [...onServices, ...others];
  }

  static String? _img(Object? path, String size) =>
      path is String && path.isNotEmpty ? '${PlusTmdb.imageBase}$size$path' : null;

  /// A film's UK streaming services, for the collection page.
  static Future<String?> serviceFor(int tmdbId) async {
    final off = await PlusTrending.off().catchError((Object _) => <String>{});
    final d = await PlusTmdb.instance
        .fetch('/movie/$tmdbId/watch/providers')
        .catchError((Object _) => null);
    final region = (d?['results'] as Map?)?['GB'];
    if (region is! Map) return null;
    for (final k in const ['flatrate', 'free', 'ads']) {
      for (final p in region[k] as List? ?? const []) {
        if (p is! Map) continue;
        final s = plusServiceForProvider('${p['provider_name'] ?? ''}');
        if (s != null && !off.contains(s.name)) return s.name;
      }
    }
    return null;
  }
}
