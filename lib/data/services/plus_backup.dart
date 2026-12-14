import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'plus_notify.dart';
import 'plus_recorder.dart';
import 'plus_quiet.dart';

/// Lenny: keeps a copy of Lenny's own settings on the NAS (the TMDB key,
/// streaming favourites, playlists, starred channels, websites, Trending
/// choices, Fix guide picks, reminders and so on) and puts them back if they
/// ever go missing on the TV.
class PlusBackup {
  PlusBackup._();

  static const _channel = MethodChannel('lenny/recorder');
  static const fileName = 'lenny-settings-backup.json';
  static const _lastKey = 'lenny_backup_last';

  /// Saved settings worth keeping. Caches and timings are left out, and so
  /// are the NAS details themselves (they're needed to reach the backup).
  static bool _keep(String key) {
    if (key == 'plus_nas' || key == _lastKey) return false;
    const caches = [
      'plus_outside_',
      'plus_last_',
      'plus_cache_version',
      'lenny_trending_rows',
      'lenny_trending_at',
      'plus_intro_notice',
    ];
    if (caches.any(key.startsWith)) return false;
    return key.startsWith('plus_') ||
        key.startsWith('lenny_') ||
        key == 'tmdbApiKey' ||
        key.startsWith('tmdbApiKey_');
  }

  static Map<String, Object> _snapshot(SharedPreferences p) {
    final out = <String, Object>{};
    for (final key in p.getKeys()) {
      if (!_keep(key)) continue;
      final v = p.get(key);
      if (v == null) continue;
      out[key] = switch (v) {
        final bool b => {'t': 'b', 'v': b},
        final int i => {'t': 'i', 'v': i},
        final double d => {'t': 'd', 'v': d},
        final String str => {'t': 's', 'v': str},
        final List<Object?> l => {'t': 'l', 'v': [for (final e in l) '$e']},
        _ => {'t': 's', 'v': '$v'},
      };
    }
    return out;
  }

  static Timer? _timer;

  /// Starts the background backups: a first one a couple of minutes after
  /// start-up, then a check every half hour, writing only when something
  /// changed. Also restores straight away if the TV's settings look wiped.
  static void start() {
    unawaited(Future<void>.delayed(const Duration(seconds: 20), () async {
      try {
        if (await _looksWiped()) await restore(onlyMissing: true);
      } catch (_) {}
      await _keyFromFile();
    }));
    unawaited(Future<void>.delayed(const Duration(minutes: 2), _both));
    _timer ??= Timer.periodic(const Duration(minutes: 30), (_) {
      // Lenny: waits while split screen is on.
      if (PlusQuiet.hold('backup', () => unawaited(_both()))) return;
      unawaited(_both());
    });
  }

  /// The settings backup, then the new-episode alerts' copy of your saved
  /// shows, so the NAS knows what to check.
  static Future<void> _both() async {
    await backup();
    await PlusNotify.sync();
  }

  /// A TMDB key in a text file called lenny-tmdb-key.txt in the NAS's Lenny
  /// folder is picked up when the TV has none: a way in that needs no typing
  /// on the TV at all.
  static Future<void> _keyFromFile() async {
    try {
      final p = await SharedPreferences.getInstance();
      if ((p.getString('tmdbApiKey') ?? '').trim().isNotEmpty) return;
      final nas = await PlusRecorder.instance.nas();
      if (!nas.isSet) return;
      final text = await _channel.invokeMethod<String>('readText', {
        'nas': nas.toJson(),
        'path': 'lenny-tmdb-key.txt',
      });
      final key = (text ?? '').replaceAll(RegExp(r'\s'), '');
      if (RegExp(r'^[A-Za-z0-9._-]{16,400}$').hasMatch(key)) {
        await p.setString('tmdbApiKey', key);
      }
    } catch (_) {}
  }

  static Future<bool> _looksWiped() async {
    final p = await SharedPreferences.getInstance();
    final keys = p.getKeys();
    final hasKey = keys.any(
      (k) =>
          (k == 'tmdbApiKey' || k.startsWith('tmdbApiKey_')) &&
          (p.getString(k) ?? '').trim().isNotEmpty,
    );
    final hasPlaylists = keys.any((k) => k.startsWith('plus_iptv_playlists'));
    return !hasKey || !hasPlaylists;
  }

  /// Writes the backup to the NAS if anything changed since the last one.
  /// Returns an error message, or null when it worked (or had nothing to do).
  static Future<String?> backup({bool force = false}) async {
    try {
      final nas = await PlusRecorder.instance.nas();
      if (!nas.isSet) return 'Set up your NAS in Lenny recordings first.';
      final p = await SharedPreferences.getInstance();
      final values = _snapshot(p);
      if (values.isEmpty) return null;
      final body = jsonEncode(values);
      final hash = body.hashCode.toString();
      if (!force && p.getString(_lastKey) == hash) return null;
      final text = const JsonEncoder.withIndent(' ').convert({
        'app': 'Lenny',
        'savedAt': DateTime.now().toIso8601String(),
        'values': values,
      });
      final ok = await _channel.invokeMethod<bool>('writeText', {
        'nas': nas.toJson(),
        'path': fileName,
        'text': text,
      });
      if (ok == true) await p.setString(_lastKey, hash);
      return ok == true ? null : "Couldn't write to the NAS.";
    } catch (e) {
      debugPrint('[PlusBackup] backup: $e');
      return '$e';
    }
  }

  /// Puts settings back from the NAS. With [onlyMissing], only settings the
  /// TV no longer has (or that are blank) are restored. Returns how many
  /// were restored, or throws with what went wrong.
  static Future<int> restore({bool onlyMissing = false}) async {
    final nas = await PlusRecorder.instance.nas();
    if (!nas.isSet) throw StateError('Set up your NAS in Lenny recordings first.');
    final text = await _channel.invokeMethod<String>('readText', {
      'nas': nas.toJson(),
      'path': fileName,
    });
    if (text == null) throw StateError('No backup on the NAS yet.');
    final data = jsonDecode(text) as Map<String, dynamic>;
    final values = (data['values'] as Map?)?.cast<String, dynamic>() ?? {};
    final p = await SharedPreferences.getInstance();
    var count = 0;
    for (final MapEntry(:key, :value) in values.entries) {
      if (!_keep(key) || value is! Map) continue;
      if (onlyMissing) {
        final now = p.get(key);
        final blank = now == null || (now is String && now.trim().isEmpty);
        if (!blank) continue;
      }
      final v = value['v'];
      switch (value['t']) {
        case 'b':
          await p.setBool(key, v == true);
        case 'i':
          await p.setInt(key, (v as num).toInt());
        case 'd':
          await p.setDouble(key, (v as num).toDouble());
        case 'l':
          await p.setStringList(key, [for (final e in v as List) '$e']);
        default:
          await p.setString(key, '$v');
      }
      count++;
    }
    return count;
  }
}
