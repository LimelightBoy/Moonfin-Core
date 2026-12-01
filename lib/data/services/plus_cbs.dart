import 'package:flutter/foundation.dart';

import '../models/aggregated_item.dart';
import 'plus_tmdb.dart';

/// Lenny: the two CBS daytime soaps, each as a row of its last five weekday
/// episodes (the ones CBS shows free). Picking one opens the show's page on
/// cbs.com inside Lenny, which needs a US VPN from the UK.
class PlusCbs {
  PlusCbs._();

  /// The year each show started, so TMDB finds the right one.
  static const _years = {'lennyCbs:btg': 2025, 'lennyCbs:bb': 1987};

  static const shows = <(String id, String name, String page)>[
    (
      'lennyCbs:btg',
      'Beyond the Gates',
      'https://www.cbs.com/shows/beyond-the-gates/',
    ),
    (
      'lennyCbs:bb',
      'The Bold and the Beautiful',
      'https://www.cbs.com/shows/the-bold-and-the-beautiful/',
    ),
  ];

  /// The weekdays whose episodes CBS has up: the last five, counting today
  /// once it has aired (both shows are on by about 7:30pm UK time).
  static List<DateTime> days([DateTime? at]) {
    final now = at ?? DateTime.now();
    var day = DateTime(now.year, now.month, now.day);
    if (now.hour < 20) day = day.subtract(const Duration(days: 1));
    final out = <DateTime>[];
    while (out.length < 5) {
      if (day.weekday <= DateTime.friday) out.add(day);
      day = day.subtract(const Duration(days: 1));
    }
    return out;
  }

  static String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static AggregatedItem _tile(
    String id,
    String name,
    String page,
    DateTime date, {
    String poster = '',
    String backdrop = '',
    String title = '',
    String overview = '',
    String still = '',
    String about = '',
  }) {
    final badge = plusDayBadge(date);
    return AggregatedItem(
      id: 'cbs:$id:${_ymd(date)}',
      serverId: 'seerr',
      rawData: {
        'Name': name,
        'Type': 'PlusTile',
        'Subtitle': [badge, if (title.isNotEmpty) title].join(' · '),
        'Overview': overview.isNotEmpty ? overview : about,
        'LennyShowOverview': about,
        'LennyEpisodeOverview': overview,
        'PosterPath': poster,
        'BackdropPath': still.isNotEmpty ? still : backdrop,
        'LennyShowBackdrop': backdrop,
        'LennyEpisodeTitle': title,
        'LennyStill': still,
        'LennyBadge': badge,
        'LennyDate': _ymd(date),
        'PlusExternal': 'cbs',
        'PlusExternalId': page,
      },
    );
  }

  /// The rows straight away, with no internet needed: one tile per weekday,
  /// reusing any artwork and episode titles saved from an earlier check.
  static List<({String id, String title, List<AggregatedItem> items})> offline(
    List<({String id, List<AggregatedItem> items})> saved,
  ) {
    final out = <({String id, String title, List<AggregatedItem> items})>[];
    for (final (id, name, page) in shows) {
      final old = <String, Map<String, dynamic>>{};
      var poster = '';
      var backdrop = '';
      var about = '';
      for (final r in saved) {
        if (r.id != id) continue;
        for (final i in r.items) {
          old['${i.rawData['LennyDate'] ?? ''}'] = i.rawData;
          if (poster.isEmpty) poster = '${i.rawData['PosterPath'] ?? ''}';
          if (backdrop.isEmpty) {
            backdrop = '${i.rawData['LennyShowBackdrop'] ?? ''}';
          }
          if (about.isEmpty) about = '${i.rawData['LennyShowOverview'] ?? ''}';
        }
      }
      out.add((
        id: id,
        title: '$name on CBS',
        items: [
          for (final d in days())
            _tile(
              id,
              name,
              page,
              d,
              poster: poster,
              backdrop: backdrop,
              title: '${old[_ymd(d)]?['LennyEpisodeTitle'] ?? ''}',
              overview: '${old[_ymd(d)]?['LennyEpisodeOverview'] ?? ''}',
              still: '${old[_ymd(d)]?['LennyStill'] ?? ''}',
              about: about,
            ),
        ],
      ));
    }
    return out;
  }

  /// True when the saved rows have no show artwork yet.
  static bool needsArt(List<({String id, List<AggregatedItem> items})> rows) =>
      rows.isEmpty ||
      rows.any(
        (r) => r.items.every((i) => '${i.rawData['PosterPath'] ?? ''}'.isEmpty),
      );

  /// The rows with TMDB's artwork and episode titles added where it has
  /// them. Always gives both rows, even if TMDB has nothing.
  static Future<List<({String id, String title, List<AggregatedItem> items})>>
  rows() async {
    final out = <({String id, String title, List<AggregatedItem> items})>[];
    for (final (id, name, page) in shows) {
      var poster = '';
      var backdrop = '';
      var about = '';
      final episodes = <String, Map>{};
      try {
        final tmdb = PlusTmdb.instance;
        final tmdbId = await tmdb.searchTv(name, year: _years[id]);
        if (tmdbId != null) {
          final show = await tmdb.tv(tmdbId);
          poster = (show?['poster_path'] as String?) ?? '';
          backdrop = (show?['backdrop_path'] as String?) ?? '';
          about = (show?['overview'] as String?) ?? '';
          final last = show?['last_episode_to_air'];
          final season =
              last is Map ? (last['season_number'] as num?)?.toInt() : null;
          if (season != null) {
            final data = await tmdb.tvSeason(tmdbId, season);
            for (final e in data?['episodes'] as List? ?? const []) {
              if (e is Map && e['air_date'] != null) {
                episodes['${e['air_date']}'] = e;
              }
            }
          }
        }
      } catch (e) {
        debugPrint('[PlusCbs] $name: $e');
      }
      out.add((
        id: id,
        title: '$name on CBS',
        items: [
          for (final d in days())
            () {
              final e = episodes[_ymd(d)];
              final t = '${e?['name'] ?? ''}';
              return _tile(
                id,
                name,
                page,
                d,
                poster: poster,
                backdrop: backdrop,
                title: t.startsWith('Episode') ? '' : t,
                overview: '${e?['overview'] ?? ''}',
                still: (e?['still_path'] as String?) ?? '',
                about: about,
              );
            }(),
        ],
      ));
    }
    return out;
  }
}

/// "Today", "Tomorrow", "Yesterday", or the weekday ("Fri") within a week,
/// else the date ("12 Dec").
String plusDayBadge(DateTime date) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(date.year, date.month, date.day);
  final diff = day.difference(today).inDays;
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  if (diff == -1) return 'Yesterday';
  if (diff.abs() < 7) return days[day.weekday - 1];
  return '${day.day} ${months[day.month - 1]}';
}
