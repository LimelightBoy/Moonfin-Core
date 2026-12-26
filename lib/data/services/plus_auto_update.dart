import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../ui/navigation/app_router.dart';

/// Lenny: automatic updates. Lenny checks GitHub for a newer release at
/// start-up and every few hours, and downloads it quietly. On Android 12 or
/// newer, once Lenny has installed itself one time, Android lets it update
/// without asking: it installs a minute after you leave Lenny or turn the TV
/// off, never while something is on screen. Where Android must ask (older
/// Android, such as Fire Sticks), Lenny offers it the next time it opens.
class PlusAutoUpdate with WidgetsBindingObserver {
  PlusAutoUpdate._();
  static final instance = PlusAutoUpdate._();

  static const _channel = MethodChannel('lenny/updater');
  static const _latest =
      'https://api.github.com/repos/LimelightBoy/Moonfin-Core/releases/latest';
  static const enabledKey = 'lenny_auto_update';
  static const _readyKey = 'lenny_auto_update_ready';
  static const _readyNameKey = 'lenny_auto_update_name';

  bool _started = false;
  Timer? _every;
  Timer? _whenAway;
  bool _busy = false;

  static Future<bool> enabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(enabledKey) ?? true;
  }

  static Future<void> setEnabled(bool on) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(enabledKey, on);
    if (on) instance.start();
  }

  static Future<File> _file() async =>
      File('${(await getTemporaryDirectory()).path}/lenny-auto.apk');

  static int? _buildOf(String tag) =>
      int.tryParse(RegExp(r'(\d+)$').firstMatch(tag)?.group(1) ?? '');

  static Future<int?> _mine() async =>
      int.tryParse((await PackageInfo.fromPlatform()).buildNumber);

  /// Call once at start-up.
  void start() {
    if (_started || !Platform.isAndroid) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    unawaited(() async {
      await _tidy();
      await Future<void>.delayed(const Duration(seconds: 45));
      if (!await enabled()) return;
      await _offerIfAsking();
      await _check();
      _every = Timer.periodic(const Duration(hours: 4), (_) => unawaited(_check()));
    }());
  }

  /// Drops a download that's already installed.
  Future<void> _tidy() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ready = prefs.getInt(_readyKey);
      final mine = await _mine();
      if (ready == null || mine == null || ready <= mine) {
        await prefs.remove(_readyKey);
        final f = await _file();
        if (await f.exists()) await f.delete();
      }
    } catch (_) {}
  }

  Future<bool> _ready() async {
    final prefs = await SharedPreferences.getInstance();
    final ready = prefs.getInt(_readyKey);
    final mine = await _mine();
    return ready != null && mine != null && ready > mine && await (await _file()).exists();
  }

  Future<void> _check() async {
    if (_busy || !await enabled()) return;
    _busy = true;
    try {
      final dio = Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(minutes: 5),
        headers: {'Accept': 'application/vnd.github+json'},
      ));
      final release = (await dio.get<Map<String, dynamic>>(_latest)).data;
      final latest = _buildOf('${release?['tag_name'] ?? ''}');
      final mine = await _mine();
      final url = (release?['assets'] as List? ?? const [])
          .whereType<Map>()
          .where((a) => a['name'] == 'Lenny.apk')
          .firstOrNull?['browser_download_url'] as String?;
      if (latest == null || mine == null || url == null || latest <= mine) return;
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getInt(_readyKey) == latest && await _ready()) return;
      final file = await _file();
      final part = File('${file.path}.part');
      await dio.download(url, part.path);
      await part.rename(file.path);
      await prefs.setInt(_readyKey, latest);
      await prefs.setString(_readyNameKey, '${release?['name'] ?? release?['tag_name']}');
    } catch (_) {
      // Tried again at the next check.
    } finally {
      _busy = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _whenAway?.cancel();
      _whenAway = null;
    } else if (state == AppLifecycleState.paused) {
      _whenAway?.cancel();
      _whenAway = Timer(const Duration(minutes: 1), () => unawaited(_installQuietly()));
    }
  }

  /// A minute after Lenny left the screen: installs if Android allows it
  /// without asking and nothing is playing in a small window.
  Future<void> _installQuietly() async {
    try {
      if (!await enabled() || !await _ready()) return;
      if (await _channel.invokeMethod<bool>('canSilent') != true) return;
      if (await _channel.invokeMethod<bool>('inPip') == true) return;
      await _channel.invokeMethod<String>(
        'install',
        {'path': (await _file()).path, 'quiet': true},
      );
    } catch (_) {}
  }

  /// Where Android has to ask, Lenny offers a downloaded update when it
  /// opens, before anything is playing.
  Future<void> _offerIfAsking() async {
    try {
      if (!await _ready()) return;
      if (await _channel.invokeMethod<bool>('canSilent') == true) return;
      if (await _channel.invokeMethod<bool>('canInstall') != true) return;
      final context = appRouter.routerDelegate.navigatorKey.currentContext;
      if (context == null || !context.mounted) return;
      final prefs = await SharedPreferences.getInstance();
      final name = prefs.getString(_readyNameKey) ?? 'A new Lenny';
      if (!context.mounted) return;
      final go = await showDialog<bool>(
        context: context,
        useRootNavigator: true,
        builder: (c) => AlertDialog(
          backgroundColor: const Color(0xFF15121C),
          title: Text('$name is ready', style: const TextStyle(color: Colors.white)),
          content: const Text(
            "It's downloaded. Install it now? Android will ask you to confirm, "
            'and Lenny reopens in a few seconds.',
            style: TextStyle(color: Colors.white70),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Later')),
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.of(c).pop(true),
              child: const Text('Install'),
            ),
          ],
        ),
      );
      if (go == true) {
        await _channel.invokeMethod<String>(
          'install',
          {'path': (await _file()).path, 'quiet': false},
        );
      }
    } catch (_) {}
  }

  void stop() {
    _every?.cancel();
    _whenAway?.cancel();
  }
}
