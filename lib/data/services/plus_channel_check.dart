import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:get_it/get_it.dart';
import 'package:playback_core/playback_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:server_plex/server_plex.dart'
    show PlexIptvChannel, plexIptvDeadChannels, plexIptvWorkingChannels, plexIptvShowDead, plexIptvPlexOnly, plexIptvBuiltInPluto;
import 'package:shared_preferences/shared_preferences.dart';

import 'plus_plex.dart';
import 'plus_startup.dart';
import 'plus_quiet.dart';
import 'plus_presets.dart';

/// Lenny: "Check channels". Tries the first few seconds of every playlist
/// channel's stream from the TV (so through the VPN, if it's on) and hides
/// the ones that don't start. Favourites are never hidden. Runs once a week
/// by itself, or from the button in Settings, Lenny.
class PlusChannelCheck {
  PlusChannelCheck._();

  static const _deadKey = 'lenny_dead_channels';
  static const _workingKey = 'lenny_working_channels';
  static const _showKey = 'lenny_show_dead_channels';
  static const _plexOnlyKey = 'lenny_plex_channels_only';
  static const _plutoKey = 'lenny_pluto_built_in';
  // Lenny: how far an unfinished check got, so the next one carries on.
  static const _partKey = 'lenny_channel_check_part';
  static const _atKey = 'lenny_channel_check_at';

  /// Progress of a running check: (checked, total), or null when idle.
  static final ValueNotifier<(int, int)?> progress =
      ValueNotifier<(int, int)?>(null);

  static final _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 10),
      followRedirects: true,
      maxRedirects: 5,
      responseType: ResponseType.bytes,
      validateStatus: (s) => s != null && s < 400,
      headers: {
        'User-Agent':
            'Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/131.0 Safari/537.36',
      },
    ),
  );

  static Future<void> init() async {
    try {
      final p = await SharedPreferences.getInstance();
      plexIptvDeadChannels = (p.getStringList(_deadKey) ?? const []).toSet();
      plexIptvWorkingChannels =
          (p.getStringList(_workingKey) ?? const []).toSet();
      // Plus what an unfinished check has found working so far.
      try {
        final part = jsonDecode(p.getString(_partKey) ?? '{}') as Map;
        final dead = {for (final k in part['dead'] as List? ?? const []) '$k'};
        plexIptvWorkingChannels.addAll([
          for (final k in part['done'] as List? ?? const [])
            if (!dead.contains('$k')) '$k',
        ]);
      } catch (_) {}
      plexIptvShowDead = p.getBool(_showKey) ?? false;
      plexIptvPlexOnly = p.getBool(_plexOnlyKey) ?? false;
      plexIptvBuiltInPluto = (p.getBool(_plutoKey) ?? true)
          ? plusPlutoPresets.first.playlist
          : null;
      final at = p.getInt(_atKey) ?? 0;
      final due = DateTime.now().millisecondsSinceEpoch - at >
          const Duration(days: 7).inMilliseconds;
      // Weekly, well after start-up so it never slows the app opening.
      if (due) {
        unawaited(Future<void>.delayed(const Duration(minutes: 5), () {
          if (PlusQuiet.hold('check', () => unawaited(run()))) return;
          unawaited(run());
        }));
      }
    } catch (_) {}
  }

  static Future<void> setShowHidden(bool show) async {
    plexIptvShowDead = show;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_showKey, show);
  }

  /// Lenny: the last remote press, so the check only runs while the TV is
  /// left alone for a minute and never slows down browsing.
  static DateTime _lastKey = DateTime.fromMillisecondsSinceEpoch(0);
  static bool _listening = false;

  static bool _inUse() {
    if (!_listening) {
      _listening = true;
      _lastKey = DateTime.now();
      HardwareKeyboard.instance.addHandler((_) {
        _lastKey = DateTime.now();
        return false;
      });
    }
    return DateTime.now().difference(_lastKey) < const Duration(minutes: 1);
  }

  static bool _somethingPlaying() {
    try {
      if (!GetIt.instance.isRegistered<PlaybackManager>()) return false;
      final m = GetIt.instance<PlaybackManager>();
      return m.queueService.currentItem != null || m.state.isPlaying;
    } catch (_) {
      return false;
    }
  }

  static bool get plutoOn => plexIptvBuiltInPluto != null;

  /// Lenny: Pluto TV's channels, built in, on or off.
  static Future<void> setPluto(bool on) async {
    plexIptvBuiltInPluto = on ? plusPlutoPresets.first.playlist : null;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_plutoKey, on);
  }

  /// Lenny: Live TV with only Plex's own channels, like the original Moonfin.
  static Future<void> setPlexOnly(bool on) async {
    plexIptvPlexOnly = on;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_plexOnlyKey, on);
  }

  static Future<DateTime?> lastRun() async {
    final p = await SharedPreferences.getInstance();
    final at = p.getInt(_atKey);
    return at == null ? null : DateTime.fromMillisecondsSinceEpoch(at);
  }

  /// Checks every playlist channel. Returns (working, not working), or null
  /// if a check is already running or there are no playlist channels.
  static Future<(int, int)?> run() async {
    if (progress.value != null) return null;
    final iptv = plusPlex()?.iptv;
    if (iptv == null) return null;
    List<PlexIptvChannel> channels;
    try {
      channels = await iptv.channels();
    } catch (_) {
      return null;
    }
    if (channels.isEmpty) return null;
    final p0 = await SharedPreferences.getInstance();
    // Carry on from an unfinished check, if it's from this week.
    final checked = <String>{};
    final dead = <String>{};
    try {
      final part = jsonDecode(p0.getString(_partKey) ?? '{}') as Map;
      final started = (part['at'] as num?)?.toInt() ?? 0;
      if (DateTime.now().millisecondsSinceEpoch - started <
          const Duration(days: 7).inMilliseconds) {
        checked.addAll([for (final k in part['done'] as List? ?? const []) '$k']);
        dead.addAll([for (final k in part['dead'] as List? ?? const []) '$k']);
      }
    } catch (_) {}
    final startedAt = checked.isEmpty
        ? DateTime.now().millisecondsSinceEpoch
        : ((jsonDecode(p0.getString(_partKey) ?? '{}') as Map)['at'] as num?)
                  ?.toInt() ??
              DateTime.now().millisecondsSinceEpoch;
    final keys = {for (final c in channels) c.key};
    checked.retainAll(keys);
    dead.retainAll(keys);
    final todo = [for (final c in channels) if (!checked.contains(c.key)) c];
    var done = checked.length;
    progress.value = (done, channels.length);
    PlusStartup.showNotice(
      done == 0 ? 'Checking channels…' : 'Checking channels · $done of ${channels.length}',
      progress: done / channels.length,
    );
    var sinceSave = 0;
    Future<void> save() => p0.setString(
      _partKey,
      jsonEncode({
        'at': startedAt,
        'done': checked.toList(),
        'dead': dead.toList(),
      }),
    );
    var next = 0;
    Future<void> worker() async {
      while (next < todo.length) {
        // Waits while split screen is on.
        // Waits while split screen is on or anything is playing, so it never
        // competes with what you're watching.
        while (PlusQuiet.active.value || _somethingPlaying() || _inUse()) {
          // Paused: the banner goes, and comes back when it carries on.
          if (PlusStartup.notice.value?.$1.startsWith('Checking channels') ??
              false) {
            PlusStartup.notice.value = null;
          }
          await Future<void>.delayed(const Duration(seconds: 10));
        }
        final channel = todo[next++];
        final url = channel.url;
        // Fifteen seconds at most per channel, whatever the stream does.
        final works = url.isNotEmpty &&
            await _works(url).timeout(
              const Duration(seconds: 15),
              onTimeout: () => false,
            );
        if (!works) {
          dead.add(channel.key);
        } else {
          plexIptvWorkingChannels.add(channel.key);
        }
        checked.add(channel.key);
        done++;
        progress.value = (done, channels.length);
        PlusStartup.showNotice(
          'Checking channels · $done of ${channels.length}',
          progress: done / channels.length,
        );
        if (++sinceSave >= 100) {
          sinceSave = 0;
          unawaited(save());
        }
      }
    }

    try {
      // Two at a time, so it stays in the background.
      await Future.wait([for (var i = 0; i < 2; i++) worker()]);
      await p0.remove(_partKey);
      // A check where nearly everything failed means the connection was
      // down, not the channels: keep the old results.
      if (dead.length < channels.length * 0.9) {
        plexIptvDeadChannels = dead;
        plexIptvWorkingChannels = {
          for (final c in channels)
            if (!dead.contains(c.key)) c.key,
        };
        final p = await SharedPreferences.getInstance();
        await p.setStringList(_deadKey, dead.toList());
        await p.setStringList(_workingKey, plexIptvWorkingChannels.toList());
        await p.setInt(_atKey, DateTime.now().millisecondsSinceEpoch);
      }
      final working = channels.length - dead.length;
      PlusStartup.showNotice(
        'Channel check done: $working work, ${dead.length} hidden',
        hideAfter: const Duration(seconds: 8),
      );
      return (working, dead.length);
    } catch (e) {
      PlusStartup.showNotice(
        "Channel check couldn't finish",
        hideAfter: const Duration(seconds: 8),
      );
      rethrow;
    } finally {
      progress.value = null;
    }
  }

  /// Lenny: reads just the start of a stream, at most 64 KB, then hangs up.
  /// Some live streams never end and ignore a byte range, so reading the
  /// whole answer meant downloading video for seconds at a time, thousands of
  /// times over, and that slowed everything on the TV down.
  static Future<(List<int>, Uri)?> _peek(String url) async {
    final cancel = CancelToken();
    try {
      final r = await _dio.get<ResponseBody>(
        url,
        cancelToken: cancel,
        options: Options(
          responseType: ResponseType.stream,
          headers: {'Range': 'bytes=0-65535'},
        ),
      );
      final body = r.data;
      if (body == null) return null;
      final out = <int>[];
      await for (final chunk in body.stream.timeout(const Duration(seconds: 8))) {
        out.addAll(chunk);
        if (out.length >= 65536) break;
      }
      return (out, r.realUri);
    } catch (_) {
      return null;
    } finally {
      if (!cancel.isCancelled) cancel.cancel();
    }
  }

  /// True if the stream starts: a playlist that leads to real video, or
  /// video bytes straight away.
  static Future<bool> _works(String url, [int depth = 0]) async {
    try {
      final got = await _peek(url);
      if (got == null) return false;
      final (bytes, realUri) = got;
      if (bytes.isEmpty) return false;
      final head = utf8.decode(
        bytes.length > 8192 ? bytes.sublist(0, 8192) : bytes,
        allowMalformed: true,
      );
      if (!head.contains('#EXTM3U')) return true;
      // An HLS playlist: follow it to the next playlist or first segment.
      if (depth >= 2) return true;
      final line = head
          .split('\n')
          .map((l) => l.trim())
          .firstWhere((l) => l.isNotEmpty && !l.startsWith('#'), orElse: () => '');
      if (line.isEmpty) return false;
      return _works(realUri.resolve(line).toString(), depth + 1);
    } catch (_) {
      return false;
    }
  }
}
