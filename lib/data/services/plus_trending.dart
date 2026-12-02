import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../preference/user_preferences.dart';
import 'plus_streaming.dart';

/// One title on the Trending tab.
class PlusTrendingTitle {
  const PlusTrendingTitle({
    required this.name,
    required this.type,
    this.poster,
    this.year,
  });

  final String name;

  /// `Movie` or `Series`.
  final String type;
  final String? poster;
  final int? year;

  Map<String, Object?> toJson() => {
    'n': name,
    't': type,
    'p': poster,
    'y': year,
  };

  static PlusTrendingTitle fromJson(Map<String, dynamic> j) =>
      PlusTrendingTitle(
        name: '${j['n'] ?? ''}',
        type: '${j['t'] ?? 'Movie'}',
        poster: j['p'] as String?,
        year: (j['y'] as num?)?.toInt(),
      );
}

/// Lenny: the Trending tab's rows, one per streaming service. Saved on the
/// TV and fetched again once a week, after Home has loaded, so opening the
/// app never waits on it.
class PlusTrending {
  PlusTrending._();

  static const _dataKey = 'lenny_trending_rows';
  static const _atKey = 'lenny_trending_at';
  static const _offKey = 'lenny_trending_off';

  /// Bumped when new rows are saved, so an open Trending tab redraws.
  static final ValueNotifier<int> changed = ValueNotifier<int>(0);
  static bool _refreshing = false;
  static bool get refreshing => _refreshing;

  /// Services switched off in Lenny settings.
  static Future<Set<String>> off() async {
    final p = await SharedPreferences.getInstance();
    return (p.getStringList(_offKey) ?? const []).toSet();
  }

  static Future<void> setOn(String service, bool on) async {
    final p = await SharedPreferences.getInstance();
    final set = (p.getStringList(_offKey) ?? const <String>[]).toSet();
    on ? set.remove(service) : set.add(service);
    await p.setStringList(_offKey, set.toList());
    changed.value++;
    // A service turned back on with nothing saved yet gets fetched.
    if (on) {
      final saved = await load();
      if (!saved.containsKey(service)) unawaited(refresh(force: true));
    }
  }

  /// The saved rows, by service name.
  static Future<Map<String, List<PlusTrendingTitle>>> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_dataKey);
    if (raw == null) return {};
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      return {
        for (final MapEntry(:key, :value) in data.entries)
          key: [
            for (final t in value as List)
              PlusTrendingTitle.fromJson(t as Map<String, dynamic>),
          ],
      };
    } catch (_) {
      return {};
    }
  }

  /// When the rows were last fetched, or null if never.
  static Future<DateTime?> lastFetched() async {
    final p = await SharedPreferences.getInstance();
    final at = p.getInt(_atKey);
    return at == null ? null : DateTime.fromMillisecondsSinceEpoch(at);
  }

  /// Fetches the rows again if a week has passed (or [force]). Only the
  /// services that are switched on are fetched.
  static Future<void> refresh({bool force = false}) async {
    if (_refreshing) return;
    final p = await SharedPreferences.getInstance();
    final at = p.getInt(_atKey) ?? 0;
    final age = DateTime.now().millisecondsSinceEpoch - at;
    if (!force && age < const Duration(days: 7).inMilliseconds) return;
    if (!GetIt.instance.isRegistered<UserPreferences>()) return;
    final key = GetIt.instance<UserPreferences>()
        .get(UserPreferences.tmdbApiKey)
        .trim();
    if (key.isEmpty) return;
    _refreshing = true;
    changed.value++;
    try {
      final off = await PlusTrending.off();
      final saved = await load();
      var fetched = 0;
      for (final service in plusTrendingServices) {
        if (off.contains(service.name)) continue;
        try {
          final items = await loadPlusStreamingRow(service, key);
          if (items.isEmpty) continue;
          saved[service.name] = [
            for (final i in items.take(30))
              PlusTrendingTitle(
                name: '${i.rawData['Name'] ?? ''}',
                type: '${i.rawData['Type'] ?? 'Movie'}',
                poster: switch ('${i.rawData['PosterPath'] ?? ''}') {
                  '' => null,
                  final path => 'https://image.tmdb.org/t/p/w342$path',
                },
                year: i.rawData['ProductionYear'] as int?,
              ),
          ];
          fetched++;
        } catch (e) {
          debugPrint('[PlusTrending] ${service.name}: $e');
        }
      }
      await p.setString(
        _dataKey,
        jsonEncode({
          for (final MapEntry(:key, :value) in saved.entries)
            key: [for (final t in value) t.toJson()],
        }),
      );
      // Nothing came back (no internet, say): try again next time instead
      // of waiting a week.
      if (fetched > 0) {
        await p.setInt(_atKey, DateTime.now().millisecondsSinceEpoch);
      }
    } finally {
      _refreshing = false;
      changed.value++;
    }
  }
}
