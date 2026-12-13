import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'plus_saved.dart';
import 'plus_tmdb.dart';
import 'plus_watching.dart';

/// Lenny: what a saved show's Continue watching tile should say next.
class PlusNextEpisode {
  const PlusNextEpisode({
    required this.season,
    required this.episode,
    this.name,
    this.airs,
    this.still,
    this.overview,
    this.after = 0,
  });

  /// How many episodes have already aired after this one, for "2 more
  /// episodes to go" while catching up.
  final int after;

  /// What the episode is about, when TMDB has it.
  final String? overview;

  /// A picture from the episode, when TMDB has one.
  final String? still;

  final int season;
  final int episode;
  final String? name;

  /// When it airs (or aired), when TMDB knows.
  final DateTime? airs;

  String get label => 'S$season:E$episode';

  bool aired(DateTime now) => airs != null && !airs!.isAfter(now);

  /// New: aired within the last five days, so it sits at the front of the
  /// row until it's opened or the five days are up.
  bool isNew(DateTime now) =>
      aired(now) && now.difference(airs!) <= const Duration(days: 5);

  bool upcoming(DateTime now) => airs != null && airs!.isAfter(now);

  Map<String, Object?> toJson() => {
    's': season,
    'e': episode,
    'n': name,
    'a': airs?.millisecondsSinceEpoch,
    't': still,
    'o': overview,
    'r': after,
  };

  static PlusNextEpisode? fromJson(Object? j) {
    if (j is! Map || j['s'] is! num || j['e'] is! num) return null;
    return PlusNextEpisode(
      season: (j['s'] as num).toInt(),
      episode: (j['e'] as num).toInt(),
      name: j['n'] as String?,
      airs: j['a'] is num
          ? DateTime.fromMillisecondsSinceEpoch((j['a'] as num).toInt())
          : null,
      still: j['t'] as String?,
      overview: j['o'] as String?,
      after: (j['r'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Lenny: works out the episode after the last one opened for each saved
/// show, from TMDB. Answers are kept for six hours, and Home never waits
/// more than a few seconds for new ones; a slow answer shows next time.
class PlusNextUp {
  PlusNextUp._();

  static const _key = 'lenny_saved_next_up_v3';
  static const _keep = Duration(hours: 6);
  static Map<String, ({DateTime at, PlusNextEpisode? next})>? _cache;
  static final _running = <String, Future<PlusNextEpisode?>>{};

  static String _cacheKey(PlusWatchingEntry e) => '${e.url}|${e.episode ?? ''}';

  static Future<Map<String, ({DateTime at, PlusNextEpisode? next})>> _load() async {
    if (_cache != null) return _cache!;
    final out = <String, ({DateTime at, PlusNextEpisode? next})>{};
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      if (raw != null) {
        final map = jsonDecode(raw) as Map;
        for (final entry in map.entries) {
          final v = entry.value;
          if (v is Map && v['at'] is num) {
            out['${entry.key}'] = (
              at: DateTime.fromMillisecondsSinceEpoch((v['at'] as num).toInt()),
              next: PlusNextEpisode.fromJson(v['n']),
            );
          }
        }
      }
    } catch (_) {}
    return _cache = out;
  }

  static Future<void> _save() async {
    final cache = _cache;
    if (cache == null) return;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(
        _key,
        jsonEncode({
          for (final e in cache.entries)
            e.key: {'at': e.value.at.millisecondsSinceEpoch, 'n': e.value.next?.toJson()},
        }),
      );
    } catch (_) {}
  }

  /// The next episode for each show in [entries], by url. Shows that
  /// aren't worked out within [wait] use what was found last time.
  static Future<Map<String, PlusNextEpisode?>> forShows(
    List<AggregatedItemLike> entries, {
    Duration wait = const Duration(seconds: 4),
  }) async {
    final cache = await _load();
    final now = DateTime.now();
    final out = <String, PlusNextEpisode?>{};
    final pending = <Future<void>>[];
    for (final w in entries) {
      if (w.saved.kind != PlusSavedKind.show) continue;
      final key = _cacheKey(w.entry);
      final known = cache[key];
      if (known != null) out[w.saved.url] = known.next;
      if (known != null && now.difference(known.at) < _keep) continue;
      final job = _running.putIfAbsent(key, () async {
        try {
          final next = await _work(w.saved, w.entry);
          cache[key] = (at: DateTime.now(), next: next);
          unawaited(_save());
          return next;
        } finally {
          _running.remove(key);
        }
      });
      pending.add(
        job.then((next) => out[w.saved.url] = next).catchError((_) => null),
      );
    }
    if (pending.isNotEmpty) {
      await Future.wait(pending).timeout(wait, onTimeout: () => const []);
    }
    return out;
  }

  static String? _text(Object? t) =>
      t is String && t.trim().isNotEmpty ? t.trim() : null;

  static String? _still(Object? p) =>
      p is String && p.isNotEmpty ? '${PlusTmdb.imageBase}w780$p' : null;

  static DateTime? _date(Object? v) =>
      v is String && v.length >= 10 ? DateTime.tryParse(v) : null;

  static Future<PlusNextEpisode?> _work(
    PlusSavedTitle saved,
    PlusWatchingEntry entry,
  ) async {
    final tmdb = PlusTmdb.instance;
    final hit = await tmdb.searchOne(saved.title, show: true, year: saved.year);
    final id = (hit?['id'] as num?)?.toInt();
    if (id == null) return null;
    final show = await tmdb.fetch('/tv/$id', {'language': 'en-GB'});
    if (show == null) return null;

    final last = RegExp(r'^S(\d+)\s*E(\d+)').firstMatch(entry.episode ?? '');
    var season = int.tryParse(last?.group(1) ?? '') ?? 1;
    // Nothing opened yet starts at the first episode.
    var wanted = last == null ? 1 : (int.tryParse(last.group(2)!) ?? 0) + 1;

    final seasons = [
      for (final s in show['seasons'] as List? ?? const [])
        if (s is Map && (s['season_number'] as num? ?? 0) > 0)
          (s['season_number'] as num).toInt(),
    ]..sort();

    // The newest episode out so far, to count how far behind you are.
    final newest = show['last_episode_to_air'];
    final lastSeason = newest is Map ? (newest['season_number'] as num?)?.toInt() : null;
    final lastEpisode = newest is Map ? (newest['episode_number'] as num?)?.toInt() : null;
    final counts = {
      for (final s in show['seasons'] as List? ?? const [])
        if (s is Map && s['season_number'] is num)
          (s['season_number'] as num).toInt(): (s['episode_count'] as num?)?.toInt() ?? 0,
    };
    int airedAfter(int season, int episode) {
      if (lastSeason == null || lastEpisode == null) return 0;
      if (season > lastSeason) return 0;
      if (season == lastSeason) return (lastEpisode - episode).clamp(0, 100000);
      var n = ((counts[season] ?? episode) - episode).clamp(0, 100000);
      for (var x = season + 1; x < lastSeason; x++) {
        n += counts[x] ?? 0;
      }
      return n + lastEpisode;
    }

    for (var tries = 0; tries < 2; tries++) {
      final details = await tmdb.tvSeason(id, season);
      for (final e in details?['episodes'] as List? ?? const []) {
        if (e is Map && (e['episode_number'] as num?)?.toInt() == wanted) {
          return PlusNextEpisode(
            after: airedAfter(season, wanted),
            season: season,
            episode: wanted,
            name: e['name'] as String?,
            airs: _date(e['air_date']),
            still: _still(e['still_path']),
            overview: _text(e['overview']),
          );
        }
      }
      // Past the end of this season, so the first episode of the next.
      final later = seasons.where((s) => s > season);
      if (later.isEmpty) break;
      season = later.first;
      wanted = 1;
    }

    // Not listed yet, but TMDB may still know the next one's date.
    final next = show['next_episode_to_air'];
    if (next is Map) {
      return PlusNextEpisode(
        season: (next['season_number'] as num?)?.toInt() ?? season,
        episode: (next['episode_number'] as num?)?.toInt() ?? wanted,
        name: next['name'] as String?,
        airs: _date(next['air_date']),
        still: _still(next['still_path']),
        overview: _text(next['overview']),
      );
    }
    return null;
  }
}
