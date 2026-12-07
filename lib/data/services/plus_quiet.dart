import 'package:flutter/foundation.dart';

/// Lenny: background jobs wait while split screen is on, because showing an
/// HDMI input inside the app already works the TV hard. Each job that comes
/// due in the meantime runs once when split screen ends.
class PlusQuiet {
  PlusQuiet._();

  /// On while split screen is showing.
  static final active = ValueNotifier<bool>(false);

  static final _waiting = <String, void Function()>{};

  /// Holds [run] back while it's quiet. Returns true when it was held, so the
  /// job skips this turn; the latest of each [key] runs once it's over.
  static bool hold(String key, void Function() run) {
    if (!active.value) return false;
    _waiting[key] = run;
    return true;
  }

  static void set(bool on) {
    if (active.value == on) return;
    active.value = on;
    if (on) return;
    final due = Map.of(_waiting);
    _waiting.clear();
    // A little apart, so they don't all land at once.
    for (final (i, run) in due.values.indexed) {
      Future<void>.delayed(Duration(seconds: 10 + 20 * i), () {
        if (active.value) {
          _waiting.putIfAbsent('$i', () => run);
          return;
        }
        try {
          run();
        } catch (_) {}
      });
    }
  }
}
