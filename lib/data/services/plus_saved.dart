import 'package:collection/collection.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/aggregated_item.dart';

/// Where a saved title goes in Lenny.
enum PlusSavedKind { film, show, channel }

/// Lenny: a film, show or live stream saved from a website or a streaming
/// service, so it sits in the library beside the Plex titles.
class PlusSavedTitle {
  const PlusSavedTitle({
    required this.url,
    required this.title,
    required this.kind,
    this.poster,
    this.service,
    this.savedAt,
    this.year,
    this.art,
  });

  /// Lenny: a wide picture chosen with Change artwork, used for its tiles
  /// and background instead of the automatic one.
  final String? art;

  PlusSavedTitle withArt(String? art) => PlusSavedTitle(
    url: url,
    title: title,
    kind: kind,
    poster: poster,
    service: service,
    savedAt: savedAt,
    year: year,
    art: art,
  );

  /// Lenny: the same title under a new name.
  PlusSavedTitle renamed(String newTitle) => PlusSavedTitle(
    url: url,
    title: newTitle,
    kind: kind,
    poster: poster,
    service: service,
    savedAt: savedAt,
    year: year,
    art: art,
  );

  /// The page that plays it, or the title's name for a service.
  final String url;
  final String title;
  final PlusSavedKind kind;
  final String? poster;

  /// The streaming service's name, or null for a website.
  final String? service;
  final DateTime? savedAt;
  final int? year;

  bool get fromWebsite => service == null;

  Map<String, Object?> toJson() => {
    'u': url,
    't': title,
    'k': kind.name,
    'p': poster,
    's': service,
    'at': savedAt?.millisecondsSinceEpoch,
    'y': year,
    'a': art,
  };

  static PlusSavedTitle? fromJson(Object? j) {
    if (j is! Map) return null;
    final kind = PlusSavedKind.values
        .where((k) => k.name == j['k'])
        .firstOrNull;
    final url = j['u'];
    if (kind == null || url is! String || url.isEmpty) return null;
    return PlusSavedTitle(
      url: url,
      title: '${j['t'] ?? url}',
      kind: kind,
      poster: j['p'] as String?,
      service: j['s'] as String?,
      savedAt: j['at'] is num
          ? DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt())
          : null,
      year: (j['y'] as num?)?.toInt(),
      art: j['a'] as String?,
    );
  }

  /// As a library card. Its id starts `lennysaved:` so taps can tell it
  /// apart from a Plex title.
  AggregatedItem toItem() => AggregatedItem(
    id: 'lennysaved:${base64Url.encode(utf8.encode(url))}',
    serverId: 'lenny',
    rawData: {
      'Id': 'lennysaved:${base64Url.encode(utf8.encode(url))}',
      'Name': title,
      'SortName': title,
      'Type': kind == PlusSavedKind.show ? 'Series' : 'Movie',
      'LennySavedUrl': url,
      'LennyPoster': ?poster,
      'LennyArt': ?art,
      'ProductionYear': ?year,
      'LennyService': ?service,
      'LennyWeb': service == null,
    },
  );
}

class PlusSaved {
  PlusSaved._();

  static const _key = 'lenny_saved_titles';

  /// Bumped on every change, so open libraries and rows redraw.
  static final ValueNotifier<int> changed = ValueNotifier<int>(0);

  static List<PlusSavedTitle>? _cache;

  static Future<List<PlusSavedTitle>> all() async {
    final cached = _cache;
    if (cached != null) return cached;
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    var list = <PlusSavedTitle>[];
    if (raw != null) {
      try {
        list = [
          for (final j in jsonDecode(raw) as List)
            ?PlusSavedTitle.fromJson(j),
        ];
      } catch (e) {
        debugPrint('[PlusSaved] unreadable: $e');
      }
    }
    return _cache = list;
  }

  /// Whether [url] is saved, from what's loaded already. Loads in the
  /// background the first time.
  static bool isSavedNow(String url) {
    final cached = _cache;
    if (cached == null) {
      unawaited(all().then((_) => changed.value++));
      return false;
    }
    return cached.any((t) => t.url == url);
  }

  /// The saved titles as plain data, for syncing to the other TV; null
  /// until they've been loaded.
  static List<Map<String, Object?>>? exportNow() =>
      _cache == null ? null : [for (final t in _cache!) t.toJson()];

  /// Takes the other TV's (newer) saved titles.
  static Future<void> importList(List<Object?> list) async {
    final titles = [for (final j in list) ?PlusSavedTitle.fromJson(j)];
    if (titles.isEmpty) return;
    // Nothing new from the other TV: no write, so nothing reloads.
    final now = [for (final t in await all()) jsonEncode(t.toJson())];
    final incoming = [for (final t in titles) jsonEncode(t.toJson())];
    if (const ListEquality<String>().equals(now, incoming)) return;
    await _write(titles);
  }

  static Future<List<PlusSavedTitle>> ofKind(PlusSavedKind kind) async => [
    for (final t in await all())
      if (t.kind == kind) t,
  ];

  static Future<PlusSavedTitle?> find(String url) async =>
      (await all()).where((t) => t.url == url).firstOrNull;

  static Future<void> _write(List<PlusSavedTitle> list) async {
    _cache = list;
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode([for (final t in list) t.toJson()]));
    changed.value++;
  }

  static Future<void> save(PlusSavedTitle title) async {
    final list = [
      for (final t in await all())
        if (t.url != title.url) t,
      title,
    ];
    await _write(list);
  }

  /// Lenny: gives saved channels a logo (by address), keeping their order.
  static Future<void> setLogos(Map<String, String> logos) async {
    final before = await all();
    var changedAny = false;
    final list = [
      for (final t in before)
        if (logos[t.url] case final logo? when logo != t.poster)
          () {
            changedAny = true;
            return PlusSavedTitle(
              url: t.url,
              title: t.title,
              kind: t.kind,
              poster: logo,
              service: t.service,
              savedAt: t.savedAt,
              year: t.year,
              art: t.art,
            );
          }()
        else
          t,
    ];
    if (changedAny) await _write(list);
  }

  static Future<bool> remove(String url) async {
    final before = await all();
    final list = [
      for (final t in before)
        if (t.url != url) t,
    ];
    if (list.length == before.length) return false;
    await _write(list);
    return true;
  }

  /// The saved title behind a `lennysaved:` card.
  static String? urlOfItem(AggregatedItem item) =>
      item.rawData['LennySavedUrl'] as String?;
}


/// Lenny: which Live TV streams saved from websites are favourites. A stream
/// saved to Live TV starts as a favourite; the star in the guide changes it.
class PlusWebFavourites {
  PlusWebFavourites._();

  static const _key = 'lenny_web_channel_favourites';

  static Future<Set<String>> all() async {
    final p = await SharedPreferences.getInstance();
    return (p.getStringList(_key) ?? const <String>[]).toSet();
  }

  static Future<void> set(String url, bool favourite) async {
    final p = await SharedPreferences.getInstance();
    final list = (p.getStringList(_key) ?? <String>[]).toSet();
    if (favourite) {
      list.add(url);
    } else {
      list.remove(url);
    }
    await p.setStringList(_key, list.toList());
  }
}
