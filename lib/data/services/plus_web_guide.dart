import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:server_plex/server_plex.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'plus_quiet.dart';
import 'plus_saved.dart';

/// Lenny: TV listings for channels saved from websites (CBS, BET, Court TV
/// and so on), which Lenny's own guide sources don't carry.
///
/// A daily job on GitHub trims free listings (EPGTalk, Pluto TV US) down to
/// the next day and a half in one small file. Lenny downloads that once a
/// day, keeps only the website channels you have, and stores the result on
/// the TV, so opening the guide costs nothing extra.
class PlusWebGuide {
  PlusWebGuide._();

  static const url =
      'https://raw.githubusercontent.com/LimelightBoy/Moonfin-Core/lenny-guide/guide.json.gz';
  static const _lastKey = 'plus_last_web_guide_fetch';
  static const _forKey = 'plus_last_web_guide_channels';
  static const _picksKey = 'lenny_web_guide_picks';
  static const _cacheName = 'lenny_web_guide.json';
  static const _namesName = 'lenny_web_guide_names.json';
  static const _moreName = 'lenny_more_logos.json';

  /// Programmes by saved channel address: (start, stop, title, sub-title).
  static Map<String, List<(DateTime, DateTime, String, String)>> _byUrl = {};

  /// Which listings each saved channel uses, by address.
  static Map<String, String> _usedName = {};

  /// The channel logo from the listings, by saved channel address.
  static Map<String, String> _logos = {};

  static bool _loaded = false;
  static Future<void>? _refreshing;

  /// Lets the guide redraw once fresh listings are in.
  static final changed = ValueNotifier<int>(0);

  static String key(String name) => name
      .toLowerCase()
      .replaceAll(RegExp(r'\((.*?)\)'), ' ')
      .replaceAll(RegExp(r'\b(hd|uhd|4k|east|west|us|usa|uk|live|tv|channel|network)\b'), ' ')
      .replaceAll('&', 'and')
      .replaceAll(RegExp(r'[^a-z0-9]'), '');

  /// The programmes for a saved website channel, from now on.
  static List<(DateTime, DateTime, String, String)> programmesFor(String channelUrl) {
    final now = DateTime.now();
    return [
      for (final p in _byUrl[channelUrl] ?? const <(DateTime, DateTime, String, String)>[])
        if (p.$2.isAfter(now)) p,
    ];
  }

  /// Every saved website channel's programmes, by address.
  static Map<String, List<(DateTime, DateTime, String, String)>> get all => _byUrl;

  /// The listings a saved channel is using, if any.
  static String? usingFor(String channelUrl) => _usedName[channelUrl];

  /// The listings' logo for a saved channel, for when the website has none.
  static String? logoFor(String channelUrl) => _logos[channelUrl];

  /// Loads what's stored on the TV, then fetches fresh listings if the
  /// stored ones are a day old. Safe to call often.
  static Future<void> start() async {
    if (!_loaded) {
      _loaded = true;
      await _loadStored();
    }
    final p = await SharedPreferences.getInstance();
    final last = p.getInt(_lastKey) ?? 0;
    final age = DateTime.now().millisecondsSinceEpoch - last;
    // A website channel saved since the last download gets its listings
    // straight away, not the next day.
    final saved = {for (final t in await PlusSaved.ofKind(PlusSavedKind.channel)) t.url};
    final had = (p.getStringList(_forKey) ?? const <String>[]).toSet();
    final newChannel = saved.difference(had).isNotEmpty;
    if (!newChannel && age < const Duration(hours: 20).inMilliseconds) return;
    unawaited(refresh());
  }

  /// Fetches the listings now (unless split screen is on, then afterwards).
  static Future<void> refresh({bool force = false}) {
    if (!force && PlusQuiet.hold('webGuide', () => unawaited(refresh()))) {
      return Future.value();
    }
    return _refreshing ??= _refresh().whenComplete(() => _refreshing = null);
  }

  static Future<void> _refresh() async {
    try {
      final saved = await PlusSaved.ofKind(PlusSavedKind.channel);
      // Lenny: fetched even with no website channels saved, for the logos
      // that fill in playlist channels without one.
      final r = await Dio().get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          receiveTimeout: const Duration(seconds: 40),
        ),
      );
      final bytes = r.data;
      if (bytes == null || bytes.isEmpty) return;
      final p = await SharedPreferences.getInstance();
      final picks = _picks(p);
      // Unpacking and reading the file happens away from the screen, so
      // menus and video don't notice.
      final result = await compute(_pick, {
        'bytes': bytes,
        'channels': [
          for (final t in saved) {'url': t.url, 'name': t.title, 'pick': picks[t.url]},
        ],
      });
      final dir = await getApplicationSupportDirectory();
      await File('${dir.path}/$_cacheName').writeAsString(jsonEncode(result['kept']));
      await File('${dir.path}/$_namesName').writeAsString(jsonEncode(result['names']));
      final more = result['more'] as Map;
      if (more.isNotEmpty) {
        await File('${dir.path}/$_moreName').writeAsString(jsonEncode(more));
        plexIptvLogoFallback = {for (final e in more.entries) '${e.key}': '${e.value}'};
      }
      await p.setInt(_lastKey, DateTime.now().millisecondsSinceEpoch);
      await p.setStringList(_forKey, [for (final t in saved) t.url]);
      _apply(result['kept'] as Map);
      // Saved channels take the listings' logo, which is cleaner than the
      // picture guessed from the website. Channels with no listings (a
      // 24-hour stream like Court TV) take one found by name.
      final found = {
        for (final e in (result['logoOnly'] as Map).entries) '${e.key}': '${e.value}',
        ..._logos,
      };
      if (found.isNotEmpty) await PlusSaved.setLogos(found);
      // A channel saved with the website's page title ("Watch Court TV Live
      // | ...") takes the listings' tidy name.
      await _tidyNames(saved);
    } catch (e) {
      debugPrint('[PlusWebGuide] $e');
    }
  }

  /// Every channel name in the listings, for choosing one by hand.
  static Future<List<String>> allNames() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}/$_namesName');
      if (!f.existsSync()) {
        await refresh(force: true);
      }
      if (!f.existsSync()) return const [];
      return [for (final n in jsonDecode(await f.readAsString()) as List) '$n'];
    } catch (_) {
      return const [];
    }
  }

  /// Uses [listingName]'s programmes for a saved channel (null goes back to
  /// matching by name), then fetches them.
  static Future<void> choose(String channelUrl, String? listingName) async {
    final p = await SharedPreferences.getInstance();
    final picks = _picks(p);
    if (listingName == null) {
      picks.remove(channelUrl);
    } else {
      picks[channelUrl] = listingName;
    }
    await p.setString(_picksKey, jsonEncode(picks));
    await refresh(force: true);
  }

  static Map<String, String> _picks(SharedPreferences p) {
    try {
      return {
        for (final e in (jsonDecode(p.getString(_picksKey) ?? '{}') as Map).entries)
          '${e.key}': '${e.value}',
      };
    } catch (_) {
      return {};
    }
  }

  static Future<void> _tidyNames(List<PlusSavedTitle> saved) async {
    for (final t in saved) {
      final listing = _usedName[t.url];
      if (listing == null || listing == t.title) continue;
      final messy = t.title.contains('|') ||
          t.title.contains(' - ') ||
          t.title.contains(' – ') ||
          RegExp(r'\b(watch|live stream|stream|free|online)\b', caseSensitive: false).hasMatch(t.title) ||
          t.title.length > listing.length + 12;
      if (!messy) continue;
      await PlusSaved.save(PlusSavedTitle(
        url: t.url,
        title: listing,
        kind: t.kind,
        poster: t.poster,
        service: t.service,
        savedAt: t.savedAt,
        year: t.year,
        art: t.art,
      ));
    }
  }

  static Future<void> _loadStored() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final m = File('${dir.path}/$_moreName');
      if (m.existsSync()) {
        final more = jsonDecode(await m.readAsString()) as Map;
        plexIptvLogoFallback = {for (final e in more.entries) '${e.key}': '${e.value}'};
      }
      final f = File('${dir.path}/$_cacheName');
      if (f.existsSync()) _apply(jsonDecode(await f.readAsString()) as Map);
    } catch (_) {}
  }

  static void _apply(Map kept) {
    final byUrl = <String, List<(DateTime, DateTime, String, String)>>{};
    final used = <String, String>{};
    final logos = <String, String>{};
    kept.forEach((u, v) {
      if (v is! Map) return;
      used['$u'] = '${v['name']}';
      final logo = v['logo'];
      if (logo is String && logo.startsWith('http')) logos['$u'] = logo;
      byUrl['$u'] = [
        for (final p in (v['progs'] as List? ?? const []))
          if (p is List && p.length >= 3)
            (
              DateTime.fromMillisecondsSinceEpoch((p[0] as num).toInt() * 1000),
              DateTime.fromMillisecondsSinceEpoch((p[1] as num).toInt() * 1000),
              '${p[2]}',
              p.length > 3 ? '${p[3]}' : '',
            ),
      ];
    });
    _byUrl = byUrl;
    _usedName = used;
    _logos = logos;
    changed.value++;
  }
}

List<String> _words(String name) => [
  for (final w in name.toLowerCase().replaceAll('&', ' and ').split(RegExp(r'[^a-z0-9]+')))
    if (w.isNotEmpty && w != 'hd' && w != 'tv' && w != 'live' && w != 'channel') w,
];

/// Runs away from the screen: unpacks the listings and keeps only the saved
/// channels' programmes, matched by name (or the listing you picked).
Map<String, Object> _pick(Map<String, Object> job) {
  final raw = gzip.decode(job['bytes']! as List<int>);
  final file = jsonDecode(utf8.decode(raw)) as Map;
  final all = file['channels'] as Map;
  final logos = (file['logos'] as Map?) ?? const {};
  final more = (file['more_logos'] as Map?) ?? const {};
  final logoOnly = <String, String>{};
  final byKey = <String, String>{};
  for (final name in all.keys) {
    final k = PlusWebGuide.key('$name');
    if (k.length >= 2) byKey.putIfAbsent(k, () => '$name');
  }
  final kept = <String, Object>{};
  for (final c in (job['channels']! as List).cast<Map>()) {
    final pick = c['pick'] as String?;
    String? name;
    if (pick != null && all.containsKey(pick)) {
      name = pick;
    } else {
      final k = PlusWebGuide.key('${c['name']}');
      name = byKey[k];
      if (name == null) {
        // "CBS New York" → "CBS": a listing whose name is the channel's
        // first word(s), with at most two words after it (a place, say).
        // "BET x Tyler Perry Comedy" doesn't become plain "BET".
        final words = _words('${c['name']}');
        var bestLen = 0;
        for (final listing in all.keys) {
          final lw = _words('$listing');
          if (lw.isEmpty || lw.length >= words.length || lw.length <= bestLen) continue;
          if (words.length - lw.length > 2) continue;
          var same = true;
          for (var i = 0; i < lw.length; i++) {
            if (lw[i] != words[i]) {
              same = false;
              break;
            }
          }
          if (same) {
            bestLen = lw.length;
            name = '$listing';
          }
        }
      }
    }
    final byName = more[PlusWebGuide.key('${c['name']}')];
    if (name == null) {
      if (byName is String) logoOnly['${c['url']}'] = byName;
      continue;
    }
    final logo = logos[name] ?? more[PlusWebGuide.key(name)] ?? byName;
    kept['${c['url']}'] = {
      'name': name,
      'progs': all[name],
      if (logo is String) 'logo': logo,
    };
  }
  return {
    'kept': kept,
    'logoOnly': logoOnly,
    'more': more,
    'names': (all.keys.map((n) => '$n').toList()..sort()),
  };
}
