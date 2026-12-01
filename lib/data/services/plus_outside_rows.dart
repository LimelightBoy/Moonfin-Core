import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:server_plex/server_plex.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/aggregated_item.dart';
import 'plus_calendar.dart';
import 'plus_cbs.dart';
import 'plus_free_rows.dart';

/// One saved Home row from outside Plex.
class PlusSavedRow {
  const PlusSavedRow(this.id, this.title, this.items);

  final String id;
  final String title;
  final List<AggregatedItem> items;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'items': [
      for (final i in items) {'id': i.id, 'serverId': i.serverId, 'raw': i.rawData},
    ],
  };

  static PlusSavedRow fromJson(Map<String, dynamic> j) => PlusSavedRow(
    '${j['id']}',
    '${j['title']}',
    [
      for (final i in j['items'] as List? ?? const [])
        if (i is Map)
          AggregatedItem(
            id: '${i['id']}',
            serverId: '${i['serverId']}',
            rawData: (i['raw'] as Map).cast<String, dynamic>(),
          ),
    ],
  );
}

/// Lenny: Home's rows from outside Plex (Upcoming, the CBS soaps, the free
/// films), kept on the TV so Home doesn't wait for them. Upcoming is fetched
/// again once a week, the rest once a day, always behind Home.
class PlusOutsideRows {
  PlusOutsideRows._();

  static const _key = 'plus_outside_rows_v1';
  static const _upcomingAtKey = 'plus_outside_upcoming_at';
  static const _dailyAtKey = 'plus_outside_daily_at';
  static const _cbsAtKey = 'plus_outside_cbs_at_v2';

  static bool _refreshing = false;

  static Future<
    ({
      List<PlusSavedRow> before,
      List<PlusSavedRow> after,
      bool stale,
      bool empty,
      bool cbsStale,
    })
  >
  load() async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().millisecondsSinceEpoch;
    final upcomingAt = prefs.getInt(_upcomingAtKey) ?? 0;
    final dailyAt = prefs.getInt(_dailyAtKey) ?? 0;
    final stale =
        now - upcomingAt > const Duration(days: 7).inMilliseconds ||
        now - dailyAt > const Duration(days: 1).inMilliseconds;
    final before = <PlusSavedRow>[];
    final after = <PlusSavedRow>[];
    try {
      final raw = prefs.getString(_key);
      if (raw != null) {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        for (final r in json['before'] as List? ?? const []) {
          before.add(PlusSavedRow.fromJson((r as Map).cast<String, dynamic>()));
        }
        for (final r in json['after'] as List? ?? const []) {
          after.add(PlusSavedRow.fromJson((r as Map).cast<String, dynamic>()));
        }
      }
    } catch (_) {}
    // Day badges ("Tomorrow", "Fri") are worked out again from the dates.
    for (final row in before) {
      for (final item in row.items) {
        final date = DateTime.tryParse('${item.rawData['LennyDate'] ?? ''}');
        if (date != null) item.rawData['LennyBadge'] = plusDayBadge(date);
      }
    }
    final savedNothing = before.isEmpty && after.isEmpty;
    // Lenny: the CBS rows are made fresh every time from the date, so they
    // always show, even before the first daily check has worked.
    final cbsAt = before.indexWhere((r) => r.id.startsWith('lennyCbs:'));
    final cbsSaved = [
      for (final r in before)
        if (r.id.startsWith('lennyCbs:')) (id: r.id, items: r.items),
    ];
    // No artwork yet: check TMDB again, at most every six hours.
    final cbsStale = PlusCbs.needsArt(cbsSaved) &&
        now - (prefs.getInt(_cbsAtKey) ?? 0) >
            const Duration(hours: 6).inMilliseconds;
    before.removeWhere((r) => r.id.startsWith('lennyCbs:'));
    before.insertAll(cbsAt < 0 ? before.length : cbsAt, [
      for (final r in PlusCbs.offline(cbsSaved))
        PlusSavedRow(r.id, r.title, r.items),
    ]);
    // Upcoming episodes that have aired are dropped.
    final today = DateTime.now();
    final cutoff = DateTime(today.year, today.month, today.day);
    final upcomingIndex = before.indexWhere((r) => r.id == 'lennyUpcoming');
    if (upcomingIndex >= 0) {
      final row = before[upcomingIndex];
      final kept = [
        for (final i in row.items)
          if (DateTime.tryParse('${i.rawData['LennyDate'] ?? ''}')
                  ?.isBefore(cutoff) !=
              true)
            i,
      ];
      if (kept.isEmpty) {
        before.removeAt(upcomingIndex);
      } else {
        before[upcomingIndex] = PlusSavedRow(row.id, row.title, kept);
      }
    }
    return (
      before: before,
      after: after,
      stale: stale || cbsStale,
      empty: savedNothing,
      cbsStale: cbsStale,
    );
  }

  /// Makes Upcoming fetch again on the next Home load.
  static Future<void> refreshUpcomingSoon() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_upcomingAtKey);
  }

  /// Fetches whatever is due and saves it for the next Home load.
  static Future<void> refresh(
    PlexMediaServerClient client, {
    required bool classics,
    required bool youTube,
  }) async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now().millisecondsSinceEpoch;
      final current = await load();
      var before = [...current.before];
      var after = [...current.after];

      if (now - (prefs.getInt(_upcomingAtKey) ?? 0) >
          const Duration(days: 7).inMilliseconds) {
        try {
          final entries = await PlusCalendar.instance.load(
            client,
            start: DateTime.now(),
            end: DateTime.now().add(const Duration(days: 14)),
          );
          entries.sort((a, b) => a.date.compareTo(b.date));
          before.removeWhere((r) => r.id == 'lennyUpcoming');
          if (entries.isNotEmpty) {
            before.insert(
              0,
              PlusSavedRow('lennyUpcoming', 'Upcoming', [
                for (final e in entries.take(15))
                  AggregatedItem(
                    id: 'upcoming:${e.key}',
                    serverId: 'seerr',
                    rawData: {
                      'Name': e.title,
                      'Type': 'PlusTile',
                      'Subtitle': [
                        if (e.seasonNumber != null && e.episodeNumber != null)
                          'S${e.seasonNumber}E${e.episodeNumber}',
                        if ((e.episodeTitle ?? '').isNotEmpty) e.episodeTitle!,
                      ].join(' · '),
                      'PosterPath': e.posterUrl ?? '',
                      'BackdropPath': e.stillUrl ?? e.backdropUrl ?? '',
                      'LennyDate': e.date.toIso8601String(),
                      'LennyBadge': plusDayBadge(e.date),
                      'PlusExternal': 'upcoming',
                      'PlusExternalId': e.key,
                    },
                  ),
              ]),
            );
          }
          await prefs.setInt(_upcomingAtKey, now);
        } catch (e) {
          debugPrint('[PlusOutsideRows] upcoming: $e');
          // Try again in about six hours, not on every start.
          await prefs.setInt(
            _upcomingAtKey,
            now - const Duration(days: 7).inMilliseconds + const Duration(hours: 6).inMilliseconds,
          );
        }
      }

      final dailyDue = now - (prefs.getInt(_dailyAtKey) ?? 0) >
          const Duration(days: 1).inMilliseconds;
      if (current.cbsStale && !dailyDue) {
        await prefs.setInt(_cbsAtKey, now);
        final cbs = await PlusCbs.rows();
        final at = before.indexWhere((r) => r.id.startsWith('lennyCbs:'));
        before.removeWhere((r) => r.id.startsWith('lennyCbs:'));
        before.insertAll(at < 0 ? before.length : at, [
          for (final r in cbs) PlusSavedRow(r.id, r.title, r.items),
        ]);
      }
      if (dailyDue) {
        await prefs.setInt(_cbsAtKey, now);
        try {
          final cbs = await PlusCbs.rows();
          before.removeWhere((r) => r.id.startsWith('lennyCbs:'));
          before.addAll([for (final r in cbs) PlusSavedRow(r.id, r.title, r.items)]);
          final free = <PlusSavedRow>[];
          if (classics) {
            final items = await PlusFreeRows.classics();
            if (items.isNotEmpty) {
              free.add(
                PlusSavedRow(
                  'lennyClassics',
                  'Free classics from the Internet Archive',
                  items,
                ),
              );
            }
          }
          if (youTube) {
            for (final MapEntry(key: handle, value: name)
                in PlusFreeRows.youTubeChannels.entries) {
              try {
                final items = await PlusFreeRows.youTube(handle);
                if (items.isNotEmpty) {
                  free.add(
                    PlusSavedRow(
                      'lennyYouTube:$handle',
                      'Free films from $name on YouTube',
                      items,
                    ),
                  );
                }
              } catch (_) {}
            }
          }
          after = free;
          await prefs.setInt(_dailyAtKey, now);
        } catch (e) {
          debugPrint('[PlusOutsideRows] daily: $e');
          await prefs.setInt(
            _dailyAtKey,
            now - const Duration(days: 1).inMilliseconds + const Duration(hours: 6).inMilliseconds,
          );
        }
      }

      await prefs.setString(
        _key,
        jsonEncode({
          'before': [for (final r in before) r.toJson()],
          'after': [for (final r in after) r.toJson()],
        }),
      );
    } finally {
      _refreshing = false;
    }
  }
}
