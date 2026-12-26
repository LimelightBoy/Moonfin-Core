import 'package:shared_preferences/shared_preferences.dart';

/// Lenny: faster start. While a film or episode's page is open, Lenny asks
/// Plex how to play it ahead of time, so pressing Play only waits for the
/// video itself.
class PlusFastStart {
  PlusFastStart._();

  static const _key = 'lenny_fast_start';
  static bool _on = true;
  static bool get on => _on;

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
}
