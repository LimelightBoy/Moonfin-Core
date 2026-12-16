import 'dart:async';

import 'package:server_plex/server_plex.dart';

import 'plus_plex.dart';
import 'plus_saved.dart';
import 'plus_web_guide.dart';

/// Lenny: one found channel or programme for Search.
class PlusTvHit {
  const PlusTvHit({
    required this.title,
    required this.channelId,
    required this.channelName,
    this.logo,
    this.webUrl,
    this.start,
    this.end,
  });

  final String title;

  /// The Live TV channel id ("lennyweb:…" for a website channel).
  final String channelId;
  final String channelName;
  final String? logo;

  /// A website channel's address.
  final String? webUrl;

  /// Null for a channel; a programme's times.
  final DateTime? start;
  final DateTime? end;

  bool get isProgramme => start != null;

  bool get onNow {
    final s = start, e = end;
    if (s == null || e == null) return false;
    final now = DateTime.now();
    return !s.isAfter(now) && e.isAfter(now);
  }
}

/// Lenny: Search's look through your channels and the TV guide.
///
/// Playlist channel names come from the list Lenny already holds. The guide
/// is only read for your favourite (or recently watched) channels and the
/// website channels, over the next day, and kept for ten minutes, so typing
/// costs the TV almost nothing.
class PlusTvSearch {
  PlusTvSearch._();

  static List<PlexIptvChannel>? _channels;
  static List<(PlexIptvChannel, PlexIptvProgramme)>? _programmes;
  static DateTime? _at;
  static Future<void>? _loading;

  static String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

  static Future<void> _load() async {
    final at = _at;
    if (at != null && DateTime.now().difference(at) < const Duration(minutes: 10)) return;
    final iptv = plusPlex()?.iptv;
    if (iptv == null) {
      _channels = const [];
      _programmes = const [];
      _at = DateTime.now();
      return;
    }
    try {
      final channels = await iptv.channels().timeout(const Duration(seconds: 20));
      final favourites = {
        for (final id in iptv.store.favoriteChannels()) ?plexIptvKeyFromChannelId(id),
      };
      final keys = favourites.isNotEmpty
          ? favourites
          : {
              for (final id in iptv.store.recentChannels()) ?plexIptvKeyFromChannelId(id),
            };
      final now = DateTime.now();
      final programmes = keys.isEmpty
          ? const <(PlexIptvChannel, PlexIptvProgramme)>[]
          : await iptv
                .programmes(now, now.add(const Duration(hours: 24)), keys: keys)
                .timeout(const Duration(seconds: 25));
      _channels = channels;
      _programmes = programmes;
      _at = DateTime.now();
    } catch (_) {
      _channels ??= const [];
      _programmes ??= const [];
    }
  }

  /// Channels and programmes matching [query] (two letters at least).
  static Future<({List<PlusTvHit> channels, List<PlusTvHit> programmes})> search(
    String query,
  ) async {
    final q = _norm(query);
    if (q.length < 2) return (channels: const <PlusTvHit>[], programmes: const <PlusTvHit>[]);
    await (_loading ??= _load().whenComplete(() => _loading = null));
    final web = await PlusSaved.ofKind(PlusSavedKind.channel).catchError((_) => <PlusSavedTitle>[]);
    unawaited(PlusWebGuide.start());

    int rank(String name) {
      final n = _norm(name);
      if (n == q) return 0;
      if (n.startsWith(q)) return 1;
      if (n.contains(' $q')) return 2;
      return n.contains(q) ? 3 : -1;
    }

    final channels = <(int, PlusTvHit)>[];
    for (final t in web) {
      final r = rank(t.title);
      if (r >= 0) {
        channels.add((
          r,
          PlusTvHit(
            title: t.title,
            channelId: 'lennyweb:${t.url.hashCode}',
            channelName: t.title,
            logo: t.poster,
            webUrl: t.url,
          ),
        ));
      }
    }
    final seen = <String>{};
    for (final c in _channels ?? const <PlexIptvChannel>[]) {
      final r = rank(c.name);
      if (r < 0 || !seen.add(_norm(c.name))) continue;
      channels.add((
        r,
        PlusTvHit(
          title: c.name,
          channelId: 'channel-$plexIptvSource-${c.key}',
          channelName: c.name,
          logo: c.logo,
        ),
      ));
      if (channels.length > 200) break;
    }
    channels.sort((a, b) => a.$1.compareTo(b.$1));

    final now = DateTime.now();
    final programmes = <PlusTvHit>[];
    for (final (c, p) in _programmes ?? const <(PlexIptvChannel, PlexIptvProgramme)>[]) {
      if (!p.stop.isAfter(now) || rank(p.title) < 0) continue;
      programmes.add(
        PlusTvHit(
          title: p.title,
          channelId: 'channel-$plexIptvSource-${c.key}',
          channelName: c.name,
          logo: p.icon ?? c.logo,
          start: p.start,
          end: p.stop,
        ),
      );
    }
    final byUrl = {for (final t in web) t.url: t};
    PlusWebGuide.all.forEach((url, list) {
      final t = byUrl[url];
      if (t == null) return;
      for (final (start, stop, title, _) in list) {
        if (!stop.isAfter(now) || rank(title) < 0) continue;
        programmes.add(
          PlusTvHit(
            title: title,
            channelId: 'lennyweb:${t.url.hashCode}',
            channelName: t.title,
            logo: t.poster,
            webUrl: t.url,
            start: start,
            end: stop,
          ),
        );
      }
    });
    programmes.sort((a, b) => a.start!.compareTo(b.start!));
    return (
      channels: [for (final c in channels.take(30)) c.$2],
      programmes: programmes.take(30).toList(),
    );
  }
}
