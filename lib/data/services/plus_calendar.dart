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
    if (plex == null || !PlusTmdb.instance.hasKey) {
      return const [];
    }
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
    unawaited(_scheduleDueReminders(entries));
    return entries;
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
          itemId: '${show['ratingKey']}',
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
