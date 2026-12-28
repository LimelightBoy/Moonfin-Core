import 'dart:async';
import 'dart:convert';

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'plus_device_copy.dart';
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

  /// Lenny: this device's own name for the shared copy, and the copy on the
  /// NAS it last took in or wrote, so each device knows when another one
  /// changed something.
  static const _idKey = 'lenny_device_id';
  static const _seenKey = 'lenny_sync_seen';

  /// Settings that belong to this device only and are never shared.
  static const deviceOnly = {
    'plus_nas',
    _lastKey,
    _idKey,
    _seenKey,
    'lenny_phone_token',
    'lenny_copy_declined',
  };

  /// Saved settings worth keeping. Caches and timings are left out, and so
  /// are the NAS details themselves (they're needed to reach the backup).
  static bool _keep(String key) {
    if (deviceOnly.contains(key)) return false;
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

  static Map<String, Object> snapshot(SharedPreferences p) => _snapshot(p);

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
        if (await _looksWiped()) {
          if ((await PlusRecorder.instance.nas()).isSet) {
            await restore(onlyMissing: true);
          } else {
            // Lenny: a new device: offer to copy everything from the TV.
            await PlusDeviceCopy.offer();
          }
        }
      } catch (_) {}
      await _keyFromFile();
    }));
    unawaited(Future<void>.delayed(const Duration(minutes: 2), _both));
    // Lenny: every few minutes, so a change on one device reaches the rest.
    _timer ??= Timer.periodic(const Duration(minutes: 5), (t) {
      final notify = t.tick % 6 == 0;
      Future<void> run() => notify ? _both() : sync();
      // Waits while split screen is on.
      if (PlusQuiet.hold('backup', () => unawaited(run()))) return;
      unawaited(run());
    });
  }

  static bool _syncing = false;

  /// Lenny: keeps every device's settings the same through the NAS copy.
  /// A change here is written to the NAS; a newer copy written by another
  /// device is taken in. A new device always takes in first.
  static Future<void> sync() async {
    if (_syncing) return;
    _syncing = true;
    try {
      final nas = await PlusRecorder.instance.nas();
      if (!nas.isSet) return;
      final p = await SharedPreferences.getInstance();
      var id = p.getString(_idKey);
      if (id == null) {
        final r = Random.secure();
        id = List.generate(12, (_) => r.nextInt(36).toRadixString(36)).join();
        await p.setString(_idKey, id);
      }
      final hash = jsonEncode(_snapshot(p)).hashCode.toString();
      final changedHere = p.getString(_lastKey) != hash;
      final seen = p.getString(_seenKey);
      Map<String, dynamic>? remote;
      try {
        final text = await _channel.invokeMethod<String>('readText', {
          'nas': nas.toJson(),
          'path': fileName,
        });
        if (text != null && text.trim().isNotEmpty) {
          remote = jsonDecode(text) as Map<String, dynamic>;
        }
      } catch (_) {}
      final rDevice = remote?['device'] as String?;
      final rSaved = remote?['savedAt'] as String?;
      final rValues = (remote?['values'] as Map?)?.cast<String, dynamic>() ?? const {};
      final fromElsewhere =
          rDevice != null && rDevice != id && rSaved != seen && rValues.isNotEmpty;
      if (fromElsewhere && (!changedHere || seen == null)) {
        await apply(rValues, removeMissing: true);
        await p.setString(_lastKey, jsonEncode(_snapshot(p)).hashCode.toString());
        await p.setString(_seenKey, rSaved ?? '');
        return;
      }
      if (changedHere || remote == null || rDevice == null) {
        await backup(force: true);
      }
    } catch (e) {
      debugPrint('[PlusBackup] sync: $e');
    } finally {
      _syncing = false;
    }
  }

  /// The settings backup, then the new-episode alerts' copy of your saved
  /// shows, so the NAS knows what to check.
  static Future<void> _both() async {
    await sync();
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

  static Future<bool> looksWiped() => _looksWiped();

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
      final savedAt = DateTime.now().toIso8601String();
      final text = const JsonEncoder.withIndent(' ').convert({
        'app': 'Lenny',
        'savedAt': savedAt,
        'device': p.getString(_idKey),
        'values': values,
      });
      final ok = await _channel.invokeMethod<bool>('writeText', {
        'nas': nas.toJson(),
        'path': fileName,
        'text': text,
      });
      if (ok == true) {
        await p.setString(_lastKey, hash);
        await p.setString(_seenKey, savedAt);
      }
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
    return apply(values, onlyMissing: onlyMissing);
  }

  /// Writes saved settings in. With [removeMissing], shared settings this
  /// device has but [values] doesn't are removed, so a removal on another
  /// device carries over. [alsoAllow] lets device-only keys in (the NAS
  /// details, when copying from the TV).
  static Future<int> apply(
    Map<String, dynamic> values, {
    bool onlyMissing = false,
    bool removeMissing = false,
    Set<String> alsoAllow = const {},
  }) async {
    final p = await SharedPreferences.getInstance();
    var count = 0;
    if (removeMissing && values.isNotEmpty) {
      for (final key in p.getKeys().toList()) {
        if (_keep(key) && !values.containsKey(key)) await p.remove(key);
      }
    }
    for (final MapEntry(:key, :value) in values.entries) {
      if (!(_keep(key) || alsoAllow.contains(key)) || value is! Map) continue;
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
