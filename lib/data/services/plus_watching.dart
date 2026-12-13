import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'plus_saved.dart';

/// Lenny: one saved title you've pressed Play on, for Continue watching.
class PlusWatchingEntry {
  const PlusWatchingEntry({
    required this.url,
    required this.at,
    this.episode,
    this.episodeName,
    this.opened = const [],
    this.position,
    this.duration,
    this.progressEpisode,
  });

  /// How far into the video it got, in seconds, when it played in Lenny's
  /// own browser, and which episode that was.
  final int? position;
  final int? duration;
  final String? progressEpisode;

  /// Part-way through the last thing opened: started, not near the end.
  bool get inProgress {
    final p = position, d = duration;
    if (p == null || d == null || d < 120) return false;
    if (progressEpisode != episode) return false;
    final f = p / d;
    return f > 0.02 && f < 0.9;
  }

  final String url;
  final DateTime at;

  /// The last episode opened, like "S14 E1", and its title.
  final String? episode;
  final String? episodeName;

  /// Every episode opened so far, for the ticks on the details page.
  final List<String> opened;

  Map<String, Object?> toJson() => {
    'u': url,
    'at': at.millisecondsSinceEpoch,
    'e': episode,
    'n': episodeName,
    'o': opened,
    'p': position,
    'd': duration,
    'pe': progressEpisode,
  };

  static PlusWatchingEntry? fromJson(Object? j) {
    if (j is! Map || j['u'] is! String || j['at'] is! num) return null;
    return PlusWatchingEntry(
      url: j['u'] as String,
      at: DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt()),
      episode: j['e'] as String?,
      episodeName: j['n'] as String?,
      opened: [for (final e in j['o'] as List? ?? const []) '$e'],
      position: (j['p'] as num?)?.toInt(),
      duration: (j['d'] as num?)?.toInt(),
      progressEpisode: j['pe'] as String?,
    );
  }
}

/// Lenny: Lenny can't see what you watch on a website or in another app, so
/// pressing Play on a saved title counts as watching it. Shows stay for 30
/// days after they were last opened; films for a day.
class PlusWatching {
  PlusWatching._();

  static const _key = 'lenny_saved_watching';
  static final changed = ValueNotifier<int>(0);

  static Future<List<PlusWatchingEntry>> _read() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      if (raw == null) return [];
      return [
        for (final j in jsonDecode(raw) as List) ?PlusWatchingEntry.fromJson(j),
      ];
    } catch (_) {
      return [];
    }
  }

  static Future<void> _write(List<PlusWatchingEntry> entries) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode([for (final e in entries) e.toJson()]));
    changed.value++;
  }

  /// Notes that [saved] was opened, with the episode when there is one.
  static Future<void> opened(
    PlusSavedTitle saved, {
    String? episode,
    String? episodeName,
  }) async {
    final all = await _read();
    final old = all.where((e) => e.url == saved.url).firstOrNull;
    all.removeWhere((e) => e.url == saved.url);
    all.insert(
      0,
      PlusWatchingEntry(
        url: saved.url,
        at: DateTime.now(),
        episode: episode ?? old?.episode,
        episodeName: episode == null ? old?.episodeName : episodeName,
        opened: [
          ...?old?.opened.where((o) => o != episode),
          ?episode,
        ],
        // Progress belongs to one episode, so it stays only while that's
        // still the one being watched.
        position: old?.progressEpisode == (episode ?? old?.episode) ? old?.position : null,
        duration: old?.progressEpisode == (episode ?? old?.episode) ? old?.duration : null,
        progressEpisode: old?.progressEpisode == (episode ?? old?.episode)
            ? old?.progressEpisode
            : null,
      ),
    );
    await _write(all.take(40).toList());
  }

  /// Lenny: marks [episode] (like "S40 E67") of a saved show as watched, so
  /// its tile moves on to the episode after. Without an episode (a film, or
  /// a show with nothing new), the title is taken out of Continue watching.
  static Future<void> markWatched(String url, {String? episode}) async {
    final all = await _read();
    final i = all.indexWhere((e) => e.url == url);
    if (episode == null) {
      if (i >= 0) {
        all.removeAt(i);
        await _write(all);
      }
      return;
    }
    final old = i >= 0 ? all[i] : null;
    final entry = PlusWatchingEntry(
      url: url,
      at: DateTime.now(),
      episode: episode,
      episodeName: null,
      opened: [...?old?.opened.where((o) => o != episode), episode],
    );
    if (i >= 0) {
      all[i] = entry;
    } else {
      all.insert(0, entry);
    }
    await _write(all);
  }

  /// Lenny: how far into [url]'s video it got in Lenny's own browser.
  static Future<void> progress(
    String url, {
    String? episode,
    required int position,
    required int duration,
  }) async {
    final all = await _read();
    final i = all.indexWhere((e) => e.url == url);
    if (i < 0) return;
    final e = all[i];
    all[i] = PlusWatchingEntry(
      url: e.url,
      at: DateTime.now(),
      episode: episode ?? e.episode,
      episodeName: e.episodeName,
      opened: e.opened,
      position: position,
      duration: duration,
      progressEpisode: episode ?? e.episode,
    );
    await _write(all);
  }

  static Future<void> remove(String url) async {
    final all = await _read();
    all.removeWhere((e) => e.url == url);
    await _write(all);
  }

  static Future<PlusWatchingEntry?> entryFor(String url) async =>
      (await _read()).where((e) => e.url == url).firstOrNull;

  /// The saved titles to show in Continue watching, newest first, as items
  /// like the rest of the row.
  /// [showsFor] keeps shows longer, for ones waiting on a new episode.
  static Future<List<AggregatedItemLike>> items({
    Duration showsFor = const Duration(days: 30),
  }) async {
    final now = DateTime.now();
    final out = <AggregatedItemLike>[];
    for (final e in await _read()) {
      final saved = await PlusSaved.find(e.url);
      if (saved == null) continue;
      final age = now.difference(e.at);
      final film = saved.kind == PlusSavedKind.film;
      if (age > (film ? const Duration(days: 1) : showsFor)) {
        continue;
      }
      out.add((saved: saved, entry: e));
    }
    return out;
  }
}

typedef AggregatedItemLike = ({PlusSavedTitle saved, PlusWatchingEntry entry});
