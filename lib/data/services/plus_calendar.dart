import 'plus_plex.dart';
import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart';
import 'package:server_plex/server_plex.dart';

import '../../preference/user_preferences.dart';
import '../models/calendar_entry.dart';
import 'plus_notify.dart';
import 'plus_recorder.dart';
import 'plus_saved.dart';
import 'plus_tmdb.dart';

/// Lenny: the calendar for a Plex server with no Moonbase. Every show in the
/// library is looked up on TMDB for the episodes airing in the window.
/// Reminders are kept on the device and sent to the phone through ntfy.
class PlusCalendar {
  PlusCalendar._();

  static final instance = PlusCalendar._();

  /// How many shows are looked up at once.
  static const _parallel = 6;

  Future<List<CalendarEntry>> load(
    MediaServerClient client, {
    required DateTime start,
    required DateTime end,
  }) async {
    final plex = plusPlex(client);
    // Lenny: your live TV reminders, on their day and time.
    final reminders = await _forReminders(start, end);
    if (!PlusTmdb.instance.hasKey) return reminders;
    // Lenny: what the actors you follow have coming out.
    final followed = _forFollowed(start, end).then((f) => [...f, ...reminders]);
    if (plex == null) return followed;
    final shows = [
      for (final m in await plex.plus.library())
        if (m['type'] == 'show') m,
    ];
    final today = DateTime.now();
    final todayDay = DateTime(today.year, today.month, today.day);
    final from = start.isBefore(todayDay) ? todayDay : start;
    final entries = <CalendarEntry>[];
    final queue = [...shows];

    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final show = queue.removeLast();
        try {
          entries.addAll(await _forShow(show, from, end));
        } catch (e) {
          debugPrint('[PlusCalendar] ${show['title']}: $e');
        }
      }
    }

    await Future.wait([for (var i = 0; i < _parallel; i++) worker()]);
    // Lenny: saved shows (from websites and services) that are still
    // running, unless the same show is on Plex already.
    final onPlex = {for (final e in entries) if (e.tmdbId != null) e.tmdbId!};
    for (final e in await _forSaved(from, end)) {
      if (!onPlex.contains(e.tmdbId)) entries.add(e);
    }
    // A followed actor's new show can also be one already in the library.
    final have = {for (final e in entries) if (e.tmdbId != null) '${e.kind.name}:${e.tmdbId}'};
    entries.addAll([
      for (final e in await followed)
        if (!have.contains('${e.kind.name}:${e.tmdbId}')) e,
    ]);
    unawaited(_scheduleDueReminders(entries));
    return entries;
  }

  /// Lenny: upcoming films and new shows of the actors you follow (the Follow
  /// button on an actor's page) are added by [_forFollowed].
  /// Lenny: followed actors' titles out in the last five days or coming in
  /// the next week, one entry per title (its nearest date), for the
  /// Continue watching row.
  Future<List<CalendarEntry>> followedSoon() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final all = await _forFollowed(
      today.subtract(const Duration(days: 5)),
      today.add(const Duration(days: 8)),
      past: true,
    );
    final best = <String, CalendarEntry>{};
    for (final e in all) {
      final id = '${e.kind.name}:${e.tmdbId}';
      final had = best[id];
      if (had == null || e.date.isBefore(had.date)) best[id] = e;
    }
    return best.values.toList()..sort((a, b) => a.date.compareTo(b.date));
  }

  Future<List<CalendarEntry>> _forFollowed(
    DateTime start,
    DateTime end, {
    bool past = false,
  }) async {
    final people = await PlusNotify.following();
    if (people.isEmpty) return const [];
    final now = DateTime.now();
    final todayDay = DateTime(now.year, now.month, now.day);
    final from = past || !start.isBefore(todayDay) ? start : todayDay;
    bool inWindow(DateTime d) => !d.isBefore(from) && d.isBefore(end);
    DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);

    // Who's in each title, so two followed actors in one film share an entry.
    final titles = <String, (Map<dynamic, dynamic>, List<String>)>{};
    await Future.wait([
      for (final MapEntry(key: id, value: name) in people.entries)
        PlusTmdb.instance.fetch('/person/$id/combined_credits', {'language': 'en-GB'}).then((d) {
          for (final c in [
            ...(d?['cast'] as List?) ?? const [],
            ...((d?['crew'] as List?) ?? const []).where(
              (c) => c is Map && (c['job'] == 'Director' || c['job'] == 'Creator'),
            ),
          ]) {
            if (c is! Map) continue;
            final media = c['media_type'];
            if (media != 'movie' && media != 'tv') continue;
            final genres = (c['genre_ids'] as List?) ?? const [];
            if (genres.any((g) => g == 10767 || g == 10763)) continue;
            final when = DateTime.tryParse('${c['release_date'] ?? c['first_air_date'] ?? ''}');
            // Films can have UK dates later than the first one, so anything
            // from the last few months is checked too.
            if (when == null || when.isBefore(from.subtract(const Duration(days: 120))) || !when.isBefore(end)) {
              continue;
            }
            final key = '$media:${c['id']}';
            final had = titles[key];
            if (had == null) {
              titles[key] = (c, [name]);
            } else if (!had.$2.contains(name)) {
              had.$2.add(name);
            }
          }
        }),
    ]);

    final out = <CalendarEntry>[];
    for (final (c, names) in titles.values) {
      final id = (c['id'] as num?)?.toInt();
      if (id == null) continue;
      final isShow = c['media_type'] == 'tv';
      final title = '${c['title'] ?? c['name'] ?? ''}';
      final poster = c['poster_path'];
      final backdrop = c['backdrop_path'];
      final withWho = 'With ${names.join(' & ')}';
      CalendarEntry entry(DateTime d, CalendarRelease release) => CalendarEntry(
        key: 'lenny-follow:${c['media_type']}:$id:${release.name}',
        kind: isShow ? CalendarEntryKind.episode : CalendarEntryKind.movie,
        release: release,
        date: day(d),
        hasTime: false,
        title: title,
        seasonNumber: isShow ? 1 : null,
        episodeNumber: isShow ? 1 : null,
        overview: c['overview'] as String?,
        posterUrl: poster is String ? '${PlusTmdb.imageBase}w342$poster' : null,
        backdropUrl: backdrop is String ? '${PlusTmdb.imageBase}w780$backdrop' : null,
        network: withWho,
        year: (DateTime.tryParse('${c['release_date'] ?? c['first_air_date'] ?? ''}'))?.year,
        tmdbId: id,
        badge: isShow ? CalendarBadge.seriesPremiere : null,
      );

      if (isShow) {
        final d = DateTime.tryParse('${c['first_air_date'] ?? ''}');
        if (d != null && inWindow(d)) out.add(entry(d, CalendarRelease.airing));
        continue;
      }
      // UK dates for a film: in cinemas, then digital, then on disc.
      final dates = await PlusTmdb.instance.fetch('/movie/$id/release_dates');
      final uk = ((dates?['results'] as List?) ?? const []).whereType<Map>().where(
        (r) => r['iso_3166_1'] == 'GB',
      ).firstOrNull;
      final found = <CalendarRelease, DateTime>{};
      for (final r in (uk?['release_dates'] as List?) ?? const []) {
        if (r is! Map) continue;
        final d = DateTime.tryParse('${r['release_date'] ?? ''}');
        final release = switch ((r['type'] as num?)?.toInt()) {
          2 || 3 => CalendarRelease.cinema,
          4 => CalendarRelease.digital,
          5 => CalendarRelease.physical,
          _ => null,
        };
        if (d == null || release == null) continue;
        final local = d.toLocal();
        if (found[release] == null || local.isBefore(found[release]!)) found[release] = local;
      }
      if (found.isEmpty) {
        final d = DateTime.tryParse('${c['release_date'] ?? ''}');
        if (d != null) found[CalendarRelease.cinema] = d;
      }
      for (final MapEntry(key: release, value: d) in found.entries) {
        if (inWindow(d)) out.add(entry(d, release));
      }
    }
    return out;
  }

  static Map<String, String> _ids(Map<String, dynamic> show) {
    final ids = <String, String>{};
    for (final guid in show['Guid'] as List? ?? const []) {
      if (guid is! Map) continue;
      final parts = '${guid['id']}'.split('://');
      if (parts.length == 2) ids[parts[0]] = parts[1];
    }
    return ids;
  }

  /// Lenny: live TV reminders as calendar entries, "8:00pm · Match of the
  /// Day · BBC One". Their key carries the reminder's id, so pressing one
  /// opens its channel.
  Future<List<CalendarEntry>> _forReminders(DateTime start, DateTime end) async {
    try {
      return [
        for (final r in await PlusRecorder.instance.reminders())
          if (!r.start.isBefore(start) && r.start.isBefore(end))
            CalendarEntry(
              key: 'lenny-reminder:${r.id}',
              kind: CalendarEntryKind.episode,
              release: CalendarRelease.airing,
              date: r.start,
              hasTime: true,
              title: r.title,
              episodeTitle: 'Reminder · ${r.channelName}',
              network: r.channelName,
              // The channel's logo, shown whole (the calendar fits pictures
              // marked this way instead of cropping them).
              stillUrl: r.logo == null ? null : '${r.logo}$calendarLogoMark',
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Lenny: which saved title each saved show's TMDB number belongs to, so
  /// its calendar entries open its own page.
  static final savedUrls = <int, String>{};

  Future<List<CalendarEntry>> _forSaved(DateTime from, DateTime end) async {
    final shows = [
      for (final t in await PlusSaved.all())
        if (t.kind == PlusSavedKind.show) t,
    ];
    final ids = await PlusNotify.tmdbIdsFor(shows);
    final out = <CalendarEntry>[];
    await Future.wait([
      for (final t in shows)
        if (ids[t.url] != null)
          () async {
            savedUrls[ids[t.url]!] = t.url;
            try {
              out.addAll(await _forShow({
                'title': t.title,
                'Guid': [
                  {'id': 'tmdb://${ids[t.url]}'},
                ],
              }, from, end));
            } catch (e) {
              debugPrint('[PlusCalendar] ${t.title}: $e');
            }
          }(),
    ]);
    return out;
  }

  Future<List<CalendarEntry>> _forShow(
    Map<String, dynamic> show,
    DateTime from,
    DateTime end,
  ) async {
    final ids = _ids(show);
    final tvdb = int.tryParse(ids['tvdb'] ?? '');
    final tmdb =
        int.tryParse(ids['tmdb'] ?? '') ??
        await PlusTmdb.instance.findTv(tvdb: tvdb, imdb: ids['imdb']);
    if (tmdb == null) return const [];
    final details = await PlusTmdb.instance.tv(tmdb);
    final next = details?['next_episode_to_air'];
    if (details == null || next is! Map) return const [];
    final nextDate = DateTime.tryParse('${next['air_date']}');
    if (nextDate == null || !nextDate.isBefore(end)) return const [];

    // The rest of that season's dates, so a weekly show fills the window.
    final seasonNumber = (next['season_number'] as num?)?.toInt();
    final episodes = <Map<dynamic, dynamic>>[next];
    if (seasonNumber != null) {
      final season = await PlusTmdb.instance.season(tmdb, seasonNumber);
      final list = season?['episodes'];
      if (list is List) {
        episodes
          ..clear()
          ..addAll(list.whereType<Map>());
      }
    }
    final externalTvdb =
        tvdb ?? ((details['external_ids'] as Map?)?['tvdb_id'] as num?)?.toInt();
    final networks = details['networks'];
    final network = networks is List && networks.isNotEmpty && networks.first is Map
        ? '${(networks.first as Map)['name'] ?? ''}'
        : null;
    final poster = details['poster_path'];
    final backdrop = details['backdrop_path'];
    final lastSeason = (details['number_of_seasons'] as num?)?.toInt();
    final ended = details['status'] == 'Ended' || details['status'] == 'Canceled';

    final out = <CalendarEntry>[];
    for (final ep in episodes) {
      final date = DateTime.tryParse('${ep['air_date']}');
      if (date == null) continue;
      final day = DateTime(date.year, date.month, date.day);
      if (day.isBefore(from) || !day.isBefore(end)) continue;
      final s = (ep['season_number'] as num?)?.toInt();
      final e = (ep['episode_number'] as num?)?.toInt();
      final type = '${ep['episode_type'] ?? ''}';
      final still = ep['still_path'];
      out.add(
        CalendarEntry(
          key: 'tmdb:$tmdb:$s:$e',
          kind: CalendarEntryKind.episode,
          release: CalendarRelease.airing,
          date: day,
          hasTime: false,
          title: '${show['title'] ?? details['name'] ?? ''}',
          episodeTitle: ep['name'] as String?,
          seasonNumber: s,
          episodeNumber: e,
          overview: ep['overview'] as String?,
          posterUrl: poster is String
              ? '${PlusTmdb.imageBase}w342$poster'
              : null,
          backdropUrl: backdrop is String
              ? '${PlusTmdb.imageBase}w780$backdrop'
              : null,
          stillUrl: still is String ? '${PlusTmdb.imageBase}w300$still' : null,
          network: network,
          runtimeMinutes: (ep['runtime'] as num?)?.toInt(),
          tvdbId: externalTvdb,
          tmdbId: tmdb,
          imdbId: ids['imdb'],
          itemId: show['ratingKey'] == null ? null : '${show['ratingKey']}',
          libraryIds: [
            if (show['librarySectionID'] != null)
              '${show['librarySectionID']}',
          ],
          badge: switch ((s, e, type)) {
            (1, 1, _) => CalendarBadge.seriesPremiere,
            (_, 1, _) => CalendarBadge.seasonPremiere,
            (_, _, 'mid_season') => CalendarBadge.midseasonFinale,
            (_, _, 'finale') when ended && s == lastSeason =>
              CalendarBadge.seriesFinale,
            (_, _, 'finale') => CalendarBadge.seasonFinale,
            _ => null,
          },
        ),
      );
    }
    return out;
  }

  // ----- Reminders -----

  UserPreferences get _prefs => GetIt.instance<UserPreferences>();

  Map<String, dynamic> _reminders() {
    try {
      final raw = _prefs.get(UserPreferences.plusCalendarReminders);
      if (raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      // An older list of keys becomes a map with nothing sent yet.
      if (decoded is List) {
        return {for (final k in decoded) '$k': <String, dynamic>{}};
      }
      return decoded is Map<String, dynamic> ? decoded : {};
    } catch (_) {
      return {};
    }
  }

  Future<void> _save(Map<String, dynamic> all) =>
      _prefs.set(UserPreferences.plusCalendarReminders, jsonEncode(all));

  Set<String> reminderKeys() => _reminders().keys.toSet();

  /// Turns the reminder for [entry] on or off. Returns whether it is now on.
  Future<bool> setReminder(CalendarEntry entry, bool on) async {
    final key = entry.reminderKey;
    if (key == null) return false;
    final all = _reminders();
    if (on) {
      all[key] = {
        'title': entry.title,
        'subtitle': entry.isEpisode
            ? 'S${entry.seasonNumber} E${entry.episodeNumber}'
                  '${entry.episodeTitle == null ? '' : ': ${entry.episodeTitle}'}'
            : null,
        'date': entry.day.toIso8601String(),
        'sent': false,
      };
    } else {
      all.remove(key);
    }
    await _save(all);
    if (on) await _scheduleDueReminders(const []);
    return on;
  }

  /// ntfy holds a message for up to three days, so each reminder is handed
  /// over once its day is that close: when it's set, and again every time the
  /// calendar loads.
  Future<void> _scheduleDueReminders(List<CalendarEntry> fresh) async {
    final topic = _prefs.get(UserPreferences.plusNtfyTopic).trim();
    if (topic.isEmpty) return;
    final all = _reminders();
    var changed = false;
    final now = DateTime.now();
    for (final MapEntry(key: key, value: value) in all.entries.toList()) {
      if (value is! Map || value['sent'] == true) continue;
      final day = DateTime.tryParse('${value['date']}');
      if (day == null) continue;
      // 6pm on the day it airs, or in a minute if that's already gone.
      var at = DateTime(day.year, day.month, day.day, 18);
      if (at.isBefore(now)) {
        if (now.difference(at) > const Duration(days: 1)) {
          all.remove(key);
          changed = true;
          continue;
        }
        at = now.add(const Duration(minutes: 1));
      }
      if (at.difference(now) > const Duration(hours: 70)) continue;
      final sent = await sendNtfy(
        topic,
        title: 'On today: ${value['title']}',
        message: '${value['subtitle'] ?? 'New episode'} airs today.',
        at: at,
        tags: 'tv',
      );
      if (sent) {
        all[key] = {...value, 'sent': true};
        changed = true;
      }
    }
    if (changed) await _save(all);
  }
}

/// Sends a push alert to the ntfy topic the phone is subscribed to. [at]
/// holds it back until then, up to three days ahead.
/// Lenny: added to a picture's address to say it's a logo, to be shown whole
/// on a dark tile rather than cropped to fill.
const calendarLogoMark = '#lenny-logo';

Future<bool> sendNtfy(
  String topic, {
  required String title,
  required String message,
  DateTime? at,
  String? tags,
}) async {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 8),
    ),
  );
  try {
    final response = await dio.post<dynamic>(
      'https://ntfy.sh/',
      data: jsonEncode({
        'topic': topic,
        'title': title,
        'message': message,
        if (tags != null) 'tags': [tags],
        if (at != null) 'delay': '${at.toUtc().millisecondsSinceEpoch ~/ 1000}',
      }),
      options: Options(contentType: 'application/json'),
    );
    return (response.statusCode ?? 0) < 300;
  } catch (e) {
    debugPrint('[ntfy] send failed: $e');
    return false;
  } finally {
    dio.close();
  }
}
