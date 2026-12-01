import 'dart:io';

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'plus_presets.dart';
import '../../ui/widgets/plus/plus_fix_guide_dialog.dart';

/// Lenny: start-up bits that must be ready before the first screen. Keeps the
/// folder for saved channel lists and guides, empties it after an update so
/// the new version starts from fresh lists, and times how long start-up took.
class PlusStartup {
  PlusStartup._();

  // Started by begin(), the first line of main(). The native side adds the
  // time Android took to start the app before Dart ran.
  static final Stopwatch _clock = Stopwatch();
  static const _platform = MethodChannel('org.moonfin.androidtv/platform');

  /// Starts the start-up clock. Call first thing in main().
  static void begin() {
    if (!_clock.isRunning) _clock.start();
  }

  /// Ms since Lenny was opened: from Android's own process start where it
  /// can tell, else from when Dart started.
  static Future<int> _sinceOpened() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final ms = await _platform.invokeMethod<int>('lennyUptimeMs');
        if (ms != null && ms > 0) return ms;
      } catch (_) {}
    }
    return _clock.elapsedMilliseconds;
  }

  /// Where saved channel lists and guides live. Null on the web.
  static String? cacheDir;

  /// How long the last start took, to the first home rows, in ms.
  static final ValueNotifier<int?> lastStartMs = ValueNotifier<int?>(null);

  /// How long the last start took until every home row had loaded, in ms.
  static final ValueNotifier<int?> lastAllLoadedMs = ValueNotifier<int?>(null);

  static const _versionKey = 'plus_cache_version';
  static const _startKey = 'plus_last_start_ms_v2';
  static const _allKey = 'plus_last_all_loaded_ms';

  static Future<void> init() async {
    try {
      final status = await rootBundle.loadString(
        'assets/plus/preset_status.json',
      );
      PlusPresetStatus.load(jsonDecode(status) as Map<String, dynamic>);
    } catch (_) {}
    if (kIsWeb) return;
    await PlusFixGuideDialog.loadOverrides();
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory('${support.path}/lenny_cache');
      final prefs = await SharedPreferences.getInstance();
      lastStartMs.value = prefs.getInt(_startKey);
      lastAllLoadedMs.value = prefs.getInt(_allKey);
      final info = await PackageInfo.fromPlatform();
      final version = '${info.version}+${info.buildNumber}';
      if (prefs.getString(_versionKey) != version) {
        // A new version: fetch every list and guide again.
        if (await dir.exists()) await dir.delete(recursive: true);
        await prefs.setString(_versionKey, version);
      }
      await dir.create(recursive: true);
      cacheDir = dir.path;
    } catch (e) {
      debugPrint('[PlusStartup] $e');
    }
  }

  static bool _marked = false;
  static bool _allMarked = false;

  /// Called once the home screen first has rows to show.
  static Future<void> markHomeShown() async {
    if (_marked) return;
    _marked = true;
    final ms = await _sinceOpened();
    lastStartMs.value = ms;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_startKey, ms);
    } catch (_) {}
  }

  /// Called once every home row has finished loading.
  static Future<void> markAllLoaded() async {
    if (_allMarked) return;
    _allMarked = true;
    if (!_marked) await markHomeShown();
    final ms = await _sinceOpened();
    lastAllLoadedMs.value = ms;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_allKey, ms);
    } catch (_) {}
  }
}
