import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../preference/user_preferences.dart';
import 'plus_calendar.dart';
import 'plus_recorder.dart';

/// Lenny: a phone alert when the NAS stops answering, and another when it's
/// back. Checked every ten minutes while the TV is on, through the same ntfy
/// topic as Lenny's other phone alerts.
class PlusNasWatch {
  PlusNasWatch._();

  static const nasKey = 'lenny_ntfy_nas';
  static const recordingsKey = 'lenny_ntfy_recordings';

  static Timer? _timer;
  static bool? _wasUp;

  static Future<bool> nasOn() async =>
      (await SharedPreferences.getInstance()).getBool(nasKey) ?? true;

  static Future<bool> recordingsOn() async =>
      (await SharedPreferences.getInstance()).getBool(recordingsKey) ?? true;

  static Future<void> setNasOn(bool on) async {
    await (await SharedPreferences.getInstance()).setBool(nasKey, on);
    _wasUp = null;
    start();
  }

  static Future<void> setRecordingsOn(bool on) async =>
      (await SharedPreferences.getInstance()).setBool(recordingsKey, on);

  static String _topic() => GetIt.instance.isRegistered<UserPreferences>()
      ? GetIt.instance<UserPreferences>().get(UserPreferences.plusNtfyTopic).trim()
      : '';

  static void start() {
    _timer?.cancel();
    if (defaultTargetPlatform != TargetPlatform.android) return;
    _timer = Timer.periodic(const Duration(minutes: 10), (_) => unawaited(_check()));
    Timer(const Duration(minutes: 2), () => unawaited(_check()));
  }

  static Future<void> _check() async {
    final topic = _topic();
    if (topic.isEmpty || !await nasOn()) return;
    final nas = await PlusRecorder.instance.nas();
    if (!nas.isSet) return;
    var error = await PlusRecorder.instance.testNas(nas);
    if (error != null) {
      // Asked again a minute later before it counts as down.
      await Future<void>.delayed(const Duration(minutes: 1));
      error = await PlusRecorder.instance.testNas(nas);
    }
    final up = error == null;
    final was = _wasUp;
    _wasUp = up;
    if (!up && was != false) {
      await sendNtfy(
        topic,
        title: 'NAS offline',
        message: "Lenny can't reach your NAS, so recordings and catch-up can't be saved.",
        tags: 'warning',
      );
    } else if (up && was == false) {
      await sendNtfy(
        topic,
        title: 'NAS back online',
        message: 'Lenny can reach your NAS again.',
        tags: 'white_check_mark',
      );
    }
  }
}
