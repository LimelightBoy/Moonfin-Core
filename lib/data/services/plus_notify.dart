import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../preference/user_preferences.dart';
import 'plus_plex.dart';
import 'plus_recorder.dart';
import 'plus_saved.dart';
import 'plus_tmdb.dart';

/// Lenny: new-episode alerts on your phone. The NAS does the checking (it's
/// always on, the TV isn't), using a small script Lenny puts in the NAS's
/// Lenny folder along with what it needs to know: your saved shows, the
/// TMDB key, Plex's key, and the ntfy topic your phone listens to.
class PlusNotify {
  PlusNotify._();

  static const _channel = MethodChannel('lenny/recorder');
  static const server = 'https://ntfy.sh';
  static const scriptName = 'lenny-notify.py';
  static const _topicKey = 'lenny_ntfy_topic';
  static const _idsKey = 'lenny_notify_tmdb_ids';
  static const _followKey = 'lenny_followed_people';
  // plus_last_ settings stay out of the NAS backup.
  static const _lastKey = 'plus_last_notify_files';

  /// The ntfy topic for this home, made up once. It works like a password:
  /// anyone who knows it can read the alerts, so it's long and random.
  static Future<String> topic() async {
    // The topic set in Phone notifications (Live TV settings) wins, so all
    // of Lenny's alerts reach the one subscription on your phone.
    final prefs = GetIt.instance.isRegistered<UserPreferences>()
        ? GetIt.instance<UserPreferences>()
        : null;
    final set = prefs?.get(UserPreferences.plusNtfyTopic).trim() ?? '';
    if (set.isNotEmpty) return set;
    final p = await SharedPreferences.getInstance();
    final had = p.getString(_topicKey);
    if (had != null && had.isNotEmpty) {
      await prefs?.set(UserPreferences.plusNtfyTopic, had);
      return had;
    }
    const chars = 'abcdefghijkmnpqrstuvwxyz23456789';
    final r = Random.secure();
    final made = 'lenny-${List.generate(18, (_) => chars[r.nextInt(chars.length)]).join()}';
    await p.setString(_topicKey, made);
    await prefs?.set(UserPreferences.plusNtfyTopic, made);
    return made;
  }

  /// Actors you follow, by TMDB number, with their names.
  static Future<Map<int, String>> following() async {
    final p = await SharedPreferences.getInstance();
    try {
      final raw = jsonDecode(p.getString(_followKey) ?? '{}') as Map;
      return {
        for (final e in raw.entries)
          if (int.tryParse('${e.key}') != null) int.parse('${e.key}'): '${e.value}',
      };
    } catch (_) {
      return {};
    }
  }

  static Future<bool> isFollowing(int id) async => (await following()).containsKey(id);

  /// Follows or unfollows an actor, then tells the NAS straight away.
  /// Returns whether they're followed now.
  static Future<bool> setFollowing(int id, String name, bool on) async {
    final all = await following();
    if (on) {
      all[id] = name;
    } else {
      all.remove(id);
    }
    final p = await SharedPreferences.getInstance();
    await p.setString(_followKey, jsonEncode({for (final e in all.entries) '${e.key}': e.value}));
    unawaited(sync());
    return on;
  }

  /// Sends a test alert straight from the TV. Returns an error, or null.
  static Future<String?> test() async {
    try {
      final r = await Dio().post<dynamic>(
        server,
        data: jsonEncode({
          'topic': await topic(),
          'title': 'Lenny',
          'message': "This is where Lenny's new-episode alerts will come.",
          'tags': ['tv'],
        }),
        options: Options(
          headers: {'Content-Type': 'application/json'},
          validateStatus: (_) => true,
        ),
      );
      final ok = (r.statusCode ?? 0) >= 200 && (r.statusCode ?? 0) < 300;
      return ok ? null : 'ntfy said ${r.statusCode}.';
    } catch (e) {
      return "Couldn't reach ntfy: $e";
    }
  }

  /// Brings the NAS's copy up to date: the script and its settings file,
  /// written only when something changed. Returns an error, or null.
  static Future<String?> sync({bool force = false}) async {
    try {
      final nas = await PlusRecorder.instance.nas();
      if (!nas.isSet) return 'Set up your NAS in Lenny recordings first.';
      final p = await SharedPreferences.getInstance();
      final script = await rootBundle.loadString('assets/plus/$scriptName');
      final config = const JsonEncoder.withIndent(' ').convert({
        'app': 'Lenny',
        'ntfyServer': server,
        'ntfyTopic': await topic(),
        'tmdbKey': GetIt.instance.isRegistered<UserPreferences>()
            ? GetIt.instance<UserPreferences>().get(UserPreferences.tmdbApiKey).trim()
            : '',
        // The script runs on the NAS, where Plex is.
        'plexUrl': 'http://127.0.0.1:32400',
        'plexToken': plusPlex()?.accessToken ?? '',
        'shows': await _shows(p),
        'people': [
          for (final e in (await following()).entries) {'tmdb': e.key, 'name': e.value},
        ],
      });
      final stamp = '${script.hashCode}:${config.hashCode}';
      if (!force && p.getString(_lastKey) == stamp) return null;
      for (final (path, text) in [(scriptName, script), ('lenny-notify.json', config)]) {
        final ok = await _channel.invokeMethod<bool>('writeText', {
          'nas': nas.toJson(),
          'path': path,
          'text': text,
        });
        if (ok != true) return "Couldn't write to the NAS.";
      }
      await p.setString(_lastKey, stamp);
      return null;
    } catch (e) {
      debugPrint('[PlusNotify] sync: $e');
      return '$e';
    }
  }

  /// TMDB numbers for saved shows, by saved address, from the same kept
  /// list the alerts use (looked up once, then remembered).
  static Future<Map<String, int>> tmdbIdsFor(List<PlusSavedTitle> shows) async {
    final p = await SharedPreferences.getInstance();
    final list = await _shows(p, only: shows);
    return {
      for (final m in list)
        if (m['url'] is String && m['tmdb'] is int) m['url']! as String: m['tmdb']! as int,
    };
  }

  /// Saved shows with their TMDB numbers, looked up once and kept.
  static Future<List<Map<String, Object?>>> _shows(
    SharedPreferences p, {
    List<PlusSavedTitle>? only,
  }) async {
    final ids = <String, int>{};
    try {
      final raw = p.getString(_idsKey);
      if (raw != null) {
        (jsonDecode(raw) as Map).forEach((k, v) {
          if (v is int) ids['$k'] = v;
        });
      }
    } catch (_) {}
    final out = <Map<String, Object?>>[];
    var learned = false;
    for (final t in only ?? await PlusSaved.all()) {
      if (t.kind != PlusSavedKind.show) continue;
      final key = '${t.title.toLowerCase()}|${t.year ?? ''}';
      var id = ids[key];
      if (id == null && PlusTmdb.instance.hasKey) {
        final hit = await PlusTmdb.instance.searchOne(t.title, show: true, year: t.year);
        final found = hit?['id'];
        if (found is int) {
          id = ids[key] = found;
          learned = true;
        }
      }
      if (id == null) continue;
      out.add({'tmdb': id, 'name': t.title, 'service': t.service, 'url': t.url});
    }
    if (learned) await p.setString(_idsKey, jsonEncode(ids));
    return out;
  }
}
