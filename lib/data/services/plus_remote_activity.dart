import 'package:flutter/services.dart';

/// Lenny: when a remote button (or the phone companion's remote) was last
/// pressed, for "Are you still watching?".
class PlusRemoteActivity {
  PlusRemoteActivity._();

  static DateTime last = DateTime.now();
  static bool _started = false;

  static void start() {
    if (_started) return;
    _started = true;
    HardwareKeyboard.instance.addHandler((event) {
      if (event is KeyDownEvent) last = DateTime.now();
      return false;
    });
  }

  /// Whether a button was pressed after [time].
  static bool pressedSince(DateTime time) => last.isAfter(time);

  static Duration get idle => DateTime.now().difference(last);
}
