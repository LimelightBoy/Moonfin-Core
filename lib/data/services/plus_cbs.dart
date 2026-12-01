import 'package:flutter/foundation.dart';

import '../models/aggregated_item.dart';
import 'plus_tmdb.dart';

/// Lenny: the two CBS daytime soaps, each as a row of its last five weekday
/// episodes (the ones CBS shows free). Picking one opens the show's page on
/// cbs.com inside Lenny, which needs a US VPN from the UK.
class PlusCbs {
  PlusCbs._();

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

  static Future<List<({String id, String title, List<AggregatedItem> items})>>
  rows() async {
    final out = <({String id, String title, List<AggregatedItem> items})>[];
    for (final (id, name, page) in shows) {
      try {
        final items = await _episodes(name, page);
        if (items.isNotEmpty) {
          out.add((id: id, title: '$name on CBS', items: items));
        }
      } catch (e) {
        debugPrint('[PlusCbs] $name: $e');
      }
    }
    return out;
  }

  static Future<List<AggregatedItem>> _episodes(String name, String page) async {
    final tmdb = PlusTmdb.instance;
    final id = await tmdb.searchTv(name);
    if (id == null) return const [];
    final show = await tmdb.tv(id);
    final last = show?['last_episode_to_air'];
    final season = last is Map ? (last['season_number'] as num?)?.toInt() : null;
    if (season == null) return const [];
    final data = await tmdb.tvSeason(id, season);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final episodes = <Map>[];
    for (final e in data?['episodes'] as List? ?? const []) {
      if (e is! Map) continue;
      final date = DateTime.tryParse('${e['air_date'] ?? ''}');
      if (date == null || date.isAfter(today)) continue;
      if (date.weekday > DateTime.friday) continue;
      if (today.difference(date).inDays > 9) continue;
      episodes.add(e);
    }
    episodes.sort(
      (a, b) => '${b['air_date']}'.compareTo('${a['air_date']}'),
    );
    final poster = show?['poster_path'] as String?;
    final backdrop = show?['backdrop_path'] as String?;
    return [
      for (final e in episodes.take(5))
        AggregatedItem(
          id: 'cbs:$id:${e['id']}',
          serverId: 'seerr',
          rawData: {
            'Name': name,
            'Type': 'PlusTile',
            'Subtitle': [
              plusDayBadge(DateTime.parse('${e['air_date']}')),
              if ('${e['name'] ?? ''}'.isNotEmpty &&
                  !'${e['name']}'.startsWith('Episode'))
                '${e['name']}',
            ].join(' · '),
            'Overview': e['overview'] ?? '',
            'PosterPath': poster ?? '',
            'BackdropPath': (e['still_path'] as String?) ?? backdrop ?? '',
            'LennyBadge': plusDayBadge(DateTime.parse('${e['air_date']}')),
            'LennyDate': '${e['air_date']}',
            'PlusExternal': 'cbs',
            'PlusExternalId': page,
          },
        ),
    ];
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
