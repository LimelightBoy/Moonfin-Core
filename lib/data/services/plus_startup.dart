import 'dart:io';

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'plus_presets.dart';

/// Lenny: start-up bits that must be ready before the first screen. Keeps the
/// folder for saved channel lists and guides, empties it after an update so
/// the new version starts from fresh lists, and times how long start-up took.
class PlusStartup {
  PlusStartup._();

  static final Stopwatch _clock = Stopwatch()..start();

  /// Where saved channel lists and guides live. Null on the web.
  static String? cacheDir;

  /// How long the last start took, to the first home screen, in ms.
  static final ValueNotifier<int?> lastStartMs = ValueNotifier<int?>(null);

  static const _versionKey = 'plus_cache_version';
  static const _startKey = 'plus_last_start_ms';

  static Future<void> init() async {
    try {
      final status = await rootBundle.loadString(
        'assets/plus/preset_status.json',
      );
      PlusPresetStatus.load(jsonDecode(status) as Map<String, dynamic>);
    } catch (_) {}
    if (kIsWeb) return;
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory('${support.path}/lenny_cache');
      final prefs = await SharedPreferences.getInstance();
      lastStartMs.value = prefs.getInt(_startKey);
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

  /// Called once the home screen has shown its rows.
  static Future<void> markHomeShown() async {
    if (_marked) return;
    _marked = true;
    final ms = _clock.elapsedMilliseconds;
    lastStartMs.value = ms;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_startKey, ms);
    } catch (_) {}
  }
}
