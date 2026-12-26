import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:server_plex/server_plex.dart' show plexPrewarm;

/// Lenny: faster start. While you're on a film or episode (its page, or its
/// card on Home for a moment), Lenny asks Plex how to play it ahead of time,
/// so pressing OK only waits for the video itself.
class PlusFastStart {
  PlusFastStart._();

  static const _key = 'lenny_fast_start';
  static bool _on = true;
  static bool get on => _on;

  static Timer? _focus;

  static Future<void> init() async {
    try {
      _on = (await SharedPreferences.getInstance()).getBool(_key) ?? true;
    } catch (_) {}
  }

  static Future<void> set(bool on) async {
    _on = on;
    try {
      await (await SharedPreferences.getInstance()).setBool(_key, on);
    } catch (_) {}
  }

  /// A Home card that stays selected for a moment gets its link ready.
  static void focused(String? id, String? type) {
    _focus?.cancel();
    if (!_on || id == null || !const {'Movie', 'Episode'}.contains(type)) return;
    _focus = Timer(const Duration(milliseconds: 1200), () {
      unawaited(plexPrewarm?.call(id));
    });
  }
}
