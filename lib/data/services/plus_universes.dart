import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'plus_collections.dart';
import 'plus_tmdb.dart';

/// Lenny: one stop on a universe's road.
class PlusUniverseFilm {
  PlusUniverseFilm({
    required this.title,
    required this.year,
    this.chapter,
    this.plexId,
    this.played = false,
    this.tmdbId,
    this.poster,
    this.backdrop,
  });

  final String title;
  final int? year;

  /// The chapter that starts at this film, if one does.
  final String? chapter;

  /// The film in your library, if you have it.
  String? plexId;
  bool played;
  int? tmdbId;

  /// Pictures for a film you don't have (TMDB); yours come from Plex.
  String? poster;
  String? backdrop;

  bool get owned => plexId != null;
}

/// Lenny: a franchise, with one or more orders to watch it in.
class PlusUniverse {
  PlusUniverse({
    required this.id,
    required this.name,
    required this.kind,
    required this.style,
    required this.accent,
    required this.orders,
    this.subtitle,
  });

  final String id;
  final String name;
  final String? subtitle;
  final String kind;

  /// bold | wide | serif | plain: the lettering of its road map.
  final String style;
  final int accent;
  final Map<String, List<PlusUniverseFilm>> orders;

  List<PlusUniverseFilm> get films => orders.values.first;
  int get owned => films.where((f) => f.owned).length;
  int get watched => films.where((f) => f.played).length;

  PlusUniverseFilm? nextIn(String order) {
    final list = orders[order] ?? films;
    for (final f in list) {
      if (!f.played) return f;
    }
    return null;
  }
}

/// Lenny: universes (franchises) made from your film library. The big ones
/// come from Lenny's own list, with story and fan orders, kept on GitHub and
/// fetched once a day; the rest are TMDB's film collections that you own at
/// least one film from. Nothing loads until Universes is opened.
class PlusUniverses {
  PlusUniverses._();

  static const _listUrl =
      'https://raw.githubusercontent.com/LimelightBoy/Moonfin-Core/main/.github/plus/lenny-universes.json';
  static const _listKey = 'lenny_universes_list';
  static const _listAtKey = 'lenny_universes_list_at';
  static const _collKey = 'lenny_universes_tmdb_coll';
  static const _partsKey = 'lenny_universes_coll_parts';
  static const _linksKey = 'lenny_universes_links';

  static List<PlusUniverse> _last = const [];
  static Future<List<PlusUniverse>>? _running;

  /// While building: how far it has got, for the screen.
  static final progress = ValueNotifier<String?>(null);

  static List<PlusUniverse> get last => _last;

  static Future<List<PlusUniverse>> load({bool force = false}) {
    if (!force && _last.isNotEmpty) return Future.value(_last);
    return _running ??= _build().whenComplete(() {
      _running = null;
      progress.value = null;
    });
  }

  static String _norm(String s) => PlusCollections.normTitle(s);

  static Future<List<PlusUniverse>> _build() async {
    final p = await SharedPreferences.getInstance();
    progress.value = 'Reading your films…';
    final library = await _library();
    final out = <PlusUniverse>[];

    // Lenny's own list.
    final curated = await _curatedList(p);
    final usedTitles = <String>{};
    for (final u in curated) {
      final orders = <String, List<PlusUniverseFilm>>{};
      (u['orders'] as Map).forEach((name, list) {
        orders['$name'] = [
          for (final e in list as List)
            if (e is List && e.length >= 2)
              _match(
                PlusUniverseFilm(
                  title: '${e[0]}'.split('|').first,
                  year: (e[1] as num?)?.toInt(),
                  chapter: e.length > 2 ? '${e[2]}' : null,
                ),
                '${e[0]}'.split('|'),
                library,
              ),
        ];
      });
      if (orders.isEmpty) continue;
      // The same film is one object in every order, so watched and owned
      // agree between them.
      final byKey = <String, PlusUniverseFilm>{};
      for (final f in orders.values.first) {
        byKey['${_norm(f.title)}|${f.year}'] = f;
      }
      orders.updateAll((_, list) => [
        for (final f in list)
          byKey['${_norm(f.title)}|${f.year}'] == null
              ? f
              : (byKey['${_norm(f.title)}|${f.year}']!.chapter == f.chapter
                  ? byKey['${_norm(f.title)}|${f.year}']!
                  : _withChapter(byKey['${_norm(f.title)}|${f.year}']!, f.chapter)),
      ]);
      final first = orders.values.first;
      if (!first.any((f) => f.owned)) continue;
      for (final f in first) {
        usedTitles.add(_norm(f.title));
      }
      out.add(PlusUniverse(
        id: '${u['id']}',
        name: '${u['name']}',
        subtitle: u['subtitle'] as String?,
        kind: '${u['kind'] ?? 'Films'}',
        style: '${u['style'] ?? 'plain'}',
        accent: _hex('${u['accent'] ?? '#A06CF0'}'),
        orders: orders,
      ));
    }

    // TMDB's collections for the rest of your films.
    if (PlusTmdb.instance.hasKey) {
      out.addAll(await _automatic(p, library, usedTitles));
    }
    out.sort((a, b) {
      final started = (b.watched > 0 ? 1 : 0) - (a.watched > 0 ? 1 : 0);
      if (started != 0) return started;
      return b.owned.compareTo(a.owned);
    });
    _last = out;
    await _saveLinks(p, out);
    return out;
  }

  static PlusUniverseFilm _withChapter(PlusUniverseFilm f, String? chapter) {
    // A thin copy that shares nothing mutable that matters for the road.
    return PlusUniverseFilm(
      title: f.title,
      year: f.year,
      chapter: chapter,
      plexId: f.plexId,
      played: f.played,
      tmdbId: f.tmdbId,
      poster: f.poster,
      backdrop: f.backdrop,
    );
  }

  static int _hex(String s) {
    final v = int.tryParse(s.replaceFirst('#', ''), radix: 16) ?? 0xA06CF0;
    return 0xFF000000 | v;
  }

  static Future<List<Map>> _curatedList(SharedPreferences p) async {
    final at = DateTime.fromMillisecondsSinceEpoch(p.getInt(_listAtKey) ?? 0);
    var raw = p.getString(_listKey);
    if (raw == null || DateTime.now().difference(at) > const Duration(days: 1)) {
      try {
        final r = await Dio().get<String>(
          _listUrl,
          options: Options(responseType: ResponseType.plain, receiveTimeout: const Duration(seconds: 20)),
        );
        if (r.data != null && r.data!.contains('"universes"')) {
          raw = r.data;
          await p.setString(_listKey, raw!);
          await p.setInt(_listAtKey, DateTime.now().millisecondsSinceEpoch);
        }
      } catch (_) {}
    }
    try {
      return [for (final u in (jsonDecode(raw ?? '{}') as Map)['universes'] as List? ?? const []) if (u is Map) u];
    } catch (_) {
      return const [];
    }
  }

  /// Your films: by tidy title, with year, Plex id, watched and TMDB id.
  static Future<List<Map<String, dynamic>>> _library() async {
    if (!GetIt.instance.isRegistered<MediaServerClient>()) return const [];
    final client = GetIt.instance<MediaServerClient>();
    try {
      final res = await client.itemsApi
          .getItems(
            includeItemTypes: const ['Movie'],
            recursive: true,
            fields: 'ProviderIds',
            enableUserData: true,
            enableTotalRecordCount: false,
            limit: 6000,
          )
          .timeout(const Duration(seconds: 60));
      return [for (final i in res['Items'] as List? ?? const []) if (i is Map<String, dynamic>) i];
    } catch (e) {
      debugPrint('[Universes] library: $e');
      return const [];
    }
  }

  static PlusUniverseFilm _match(
    PlusUniverseFilm f,
    List<String> titles,
    List<Map<String, dynamic>> library,
  ) {
    final wanted = {for (final t in titles) _norm(t)};
    Map<String, dynamic>? best;
    for (final m in library) {
      final n = _norm('${m['Name'] ?? ''}');
      final y = (m['ProductionYear'] as num?)?.toInt();
      final yearOk = f.year == null || y == null || (y - f.year!).abs() <= 1;
      if (!yearOk) continue;
      if (wanted.contains(n)) {
        best = m;
        break;
      }
      // "Marvel's The Avengers" and the like, in the same year only.
      if (y == f.year && n.length >= 6 && wanted.any((w) => w.length >= 6 && (n.contains(w) || w.contains(n)))) {
        best ??= m;
      }
    }
    if (best != null) {
      f.plexId = '${best['Id']}';
      f.played = (best['UserData'] as Map?)?['Played'] == true;
      final tmdb = (best['ProviderIds'] as Map?)?['Tmdb'];
      f.tmdbId = int.tryParse('${tmdb ?? ''}');
    }
    return f;
  }

  static Future<List<PlusUniverse>> _automatic(
    SharedPreferences p,
    List<Map<String, dynamic>> library,
    Set<String> used,
  ) async {
    final tmdb = PlusTmdb.instance;
    Map<String, dynamic> collOf;
    try {
      collOf = jsonDecode(p.getString(_collKey) ?? '{}') as Map<String, dynamic>;
    } catch (_) {
      collOf = {};
    }
    final films = <int, Map<String, dynamic>>{};
    for (final m in library) {
      final id = int.tryParse('${(m['ProviderIds'] as Map?)?['Tmdb'] ?? ''}');
      if (id != null) films[id] = m;
    }
    // Which collection each film is in: asked once per film, ten at a time,
    // remembered for good.
    final unknown = [for (final id in films.keys) if (!collOf.containsKey('$id')) id];
    for (var i = 0; i < unknown.length && i < 600; i += 10) {
      progress.value = 'Finding franchises… ${i + 1} of ${unknown.length}';
      final batch = unknown.skip(i).take(10).toList();
      final details = await Future.wait([
        for (final id in batch) tmdb.fetch('/movie/$id').catchError((Object _) => null),
      ]);
      for (var j = 0; j < batch.length; j++) {
        final c = details[j]?['belongs_to_collection'];
        if (details[j] == null) continue;
        collOf['${batch[j]}'] = c is Map && c['id'] is num ? (c['id'] as num).toInt() : 0;
      }
      await p.setString(_collKey, jsonEncode(collOf));
    }
    final owned = <int, int>{};
    for (final id in films.keys) {
      final c = (collOf['$id'] as num?)?.toInt() ?? 0;
      if (c > 0) owned[c] = (owned[c] ?? 0) + 1;
    }
    Map<String, dynamic> parts;
    try {
      parts = jsonDecode(p.getString(_partsKey) ?? '{}') as Map<String, dynamic>;
    } catch (_) {
      parts = {};
    }
    final out = <PlusUniverse>[];
    final today = DateTime.now();
    var n = 0;
    for (final cid in owned.keys) {
      n++;
      progress.value = 'Building universes… $n of ${owned.length}';
      var d = parts['$cid'];
      final at = d is Map ? DateTime.fromMillisecondsSinceEpoch(((d['at'] as num?) ?? 0).toInt()) : DateTime(2000);
      if (d is! Map || today.difference(at) > const Duration(days: 7)) {
        final fresh = await tmdb.fetch('/collection/$cid', {'language': 'en-GB'}).catchError((Object _) => null);
        if (fresh != null) {
          d = {
            'at': today.millisecondsSinceEpoch,
            'name': fresh['name'],
            'parts': [
              for (final f in fresh['parts'] as List? ?? const [])
                if (f is Map && f['id'] is num)
                  {
                    'id': f['id'],
                    't': f['title'],
                    'd': f['release_date'],
                    'p': f['poster_path'],
                    'b': f['backdrop_path'],
                  },
            ],
          };
          parts['$cid'] = d;
        }
      }
      if (d is! Map) continue;
      final list = <PlusUniverseFilm>[];
      final sorted = [
        for (final f in d['parts'] as List? ?? const [])
          if (f is Map && DateTime.tryParse('${f['d'] ?? ''}') != null && !DateTime.parse('${f['d']}').isAfter(today)) f,
      ]..sort((a, b) => '${a['d']}'.compareTo('${b['d']}'));
      if (sorted.length < 3) continue;
      if (sorted.any((f) => used.contains(_norm('${f['t']}')))) continue;
      for (final f in sorted) {
        final id = (f['id'] as num).toInt();
        final mine = films[id];
        final film = PlusUniverseFilm(
          title: '${f['t'] ?? ''}',
          year: DateTime.tryParse('${f['d']}')?.year,
          tmdbId: id,
          poster: f['p'] is String ? '${PlusTmdb.imageBase}w342${f['p']}' : null,
          backdrop: f['b'] is String ? '${PlusTmdb.imageBase}w1280${f['b']}' : null,
        );
        if (mine != null) {
          film.plexId = '${mine['Id']}';
          film.played = (mine['UserData'] as Map?)?['Played'] == true;
        }
        list.add(film);
      }
      if (!list.any((f) => f.owned)) continue;
      out.add(PlusUniverse(
        id: 'tmdb-$cid',
        name: '${d['name'] ?? ''}'.replaceFirst(RegExp(r'\s+Collection$'), ''),
        kind: 'Films',
        style: 'plain',
        accent: 0xFFA06CF0,
        orders: {'Release order': list},
      ));
    }
    await p.setString(_partsKey, jsonEncode(parts));
    return out;
  }

  /// Which universe each of your films is in, kept on the TV so a film's
  /// page can show its link without loading anything.
  static Future<void> _saveLinks(SharedPreferences p, List<PlusUniverse> all) async {
    final links = <String, Map<String, Object?>>{};
    for (final u in all) {
      final order = u.orders.keys.first;
      final list = u.orders[order]!;
      for (var i = 0; i < list.length; i++) {
        final f = list[i];
        if (f.plexId == null) continue;
        links[f.plexId!] = {'u': u.id, 'n': u.name, 'i': i + 1, 'of': list.length, 'o': order};
      }
    }
    _links = links;
    await p.setString(_linksKey, jsonEncode(links));
  }

  static Map<String, Map<String, Object?>>? _links;

  /// The universe a film of yours is in, from the last time Universes was
  /// opened: (universe id, name, place, count, order).
  static Future<({String id, String name, int place, int of, String order})?> linkFor(String plexId) async {
    if (_links == null) {
      try {
        final p = await SharedPreferences.getInstance();
        final raw = jsonDecode(p.getString(_linksKey) ?? '{}') as Map;
        _links = {for (final e in raw.entries) '${e.key}': (e.value as Map).cast<String, Object?>()};
      } catch (_) {
        _links = {};
      }
    }
    final l = _links![plexId];
    if (l == null) return null;
    return (
      id: '${l['u']}',
      name: '${l['n']}',
      place: (l['i'] as num?)?.toInt() ?? 0,
      of: (l['of'] as num?)?.toInt() ?? 0,
      order: '${l['o'] ?? 'Release order'}',
    );
  }

  /// Pictures for a film you don't have, found on TMDB by title and year.
  static Future<void> fillPictures(PlusUniverseFilm f) async {
    if (f.poster != null || f.owned || !PlusTmdb.instance.hasKey) return;
    try {
      final r = await PlusTmdb.instance.fetch('/search/movie', {
        'query': f.title,
        if (f.year != null) 'year': '${f.year}',
      });
      final first = (r?['results'] as List?)?.whereType<Map>().firstOrNull;
      if (first == null) return;
      f.tmdbId ??= (first['id'] as num?)?.toInt();
      if (first['poster_path'] is String) f.poster = '${PlusTmdb.imageBase}w342${first['poster_path']}';
      if (first['backdrop_path'] is String) f.backdrop = '${PlusTmdb.imageBase}w1280${first['backdrop_path']}';
    } catch (_) {}
  }
}
