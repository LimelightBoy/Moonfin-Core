import 'package:shared_preferences/shared_preferences.dart';

/// Lenny: which followed actors' titles you've already opened from Continue
/// watching, so their tiles step aside.
class PlusFollowedTiles {
  PlusFollowedTiles._();

  static const _key = 'lenny_followed_tiles_opened';

  static String keyOf(bool isShow, int? tmdbId) => '${isShow ? 'tv' : 'movie'}-$tmdbId';

  static Future<Set<String>> opened() async {
    final p = await SharedPreferences.getInstance();
    return (p.getStringList(_key) ?? const []).toSet();
  }

  static Future<void> markOpened(String key) async {
    final p = await SharedPreferences.getInstance();
    final list = p.getStringList(_key) ?? <String>[];
    if (list.contains(key)) return;
    // Only the last couple of hundred are worth remembering.
    await p.setStringList(_key, [...list, key].reversed.take(200).toList().reversed.toList());
  }
}
