import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lenny: whether episode lists show newest first, remembered for every show
/// (Plex seasons and shows saved from websites alike).
class PlusEpisodeOrder {
  PlusEpisodeOrder._();

  static const _key = 'lenny_episodes_newest_first';
  static final ValueNotifier<bool> newestFirst = _make();

  static ValueNotifier<bool> _make() {
    final n = ValueNotifier<bool>(false);
    unawaited(() async {
      try {
        final v = (await SharedPreferences.getInstance()).getBool(_key);
        if (v != null) n.value = v;
      } catch (_) {}
    }());
    return n;
  }

  static Future<void> set(bool v) async {
    newestFirst.value = v;
    try {
      await (await SharedPreferences.getInstance()).setBool(_key, v);
    } catch (_) {}
  }

  static List<T> sorted<T>(List<T> episodes) =>
      newestFirst.value ? episodes.reversed.toList() : episodes;
}
