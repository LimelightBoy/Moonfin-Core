import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../models/aggregated_item.dart';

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

  /// TVmaze's numbers for the two shows. TVmaze lists every weekday
  /// episode with a picture and a description; TMDB often doesn't.
  static const _tvmaze = {'lennyCbs:btg': 75194, 'lennyCbs:bb': 806};

  static final _dio = Dio(
    BaseOptions(
      baseUrl: 'https://api.tvmaze.com',
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 12),
      validateStatus: (s) => s != null && s < 500,
    ),
  );

  static String _plain(Object? html) => '${html ?? ''}'
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .trim();

  static String _image(Object? image) =>
      image is Map ? '${image['original'] ?? image['medium'] ?? ''}' : '';

  /// The rows with TVmaze's artwork, episode titles and descriptions added.
  /// Always gives both rows, even if TVmaze can't be reached.
  static Future<List<({String id, String title, List<AggregatedItem> items})>>
  rows() async {
    final out = <({String id, String title, List<AggregatedItem> items})>[];
    for (final (id, name, page) in shows) {
      var poster = '';
      var backdrop = '';
      var about = '';
      final episodes = <String, Map>{};
      final show = _tvmaze[id]!;
      try {
        final r = await _dio.get<dynamic>('/shows/$show');
        final data = r.data;
        if (r.statusCode == 200 && data is Map) {
          poster = _image(data['image']);
          about = _plain(data['summary']);
        }
      } catch (e) {
        debugPrint('[PlusCbs] $name: $e');
      }
      for (final d in days()) {
        try {
          final r = await _dio.get<dynamic>(
            '/shows/$show/episodesbydate',
            queryParameters: {'date': _ymd(d)},
          );
          final list = r.data;
          if (r.statusCode == 200 && list is List && list.isNotEmpty) {
            final e = list.first;
            if (e is Map) episodes[_ymd(d)] = e;
          }
        } catch (_) {}
      }
      // The newest episode's picture stands in for show artwork.
      for (final e in episodes.values) {
        final img = _image(e['image']);
        if (img.isNotEmpty) {
          backdrop = img;
          break;
        }
      }
      out.add((
        id: id,
        title: '$name on CBS',
        items: [
          for (final d in days())
            () {
              final e = episodes[_ymd(d)];
              return _tile(
                id,
                name,
                page,
                d,
                poster: poster,
                backdrop: backdrop,
                title: '${e?['name'] ?? ''}',
                overview: _plain(e?['summary']),
                still: _image(e?['image']),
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
