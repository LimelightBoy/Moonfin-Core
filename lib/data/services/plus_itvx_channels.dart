import 'package:shared_preferences/shared_preferences.dart';

import 'plus_saved.dart';
import 'plus_web_guide.dart';

/// Lenny: ITVX's live channels, added once as website channels. They play
/// on ITVX's own live pages in Lenny's browser (sign in to ITVX there the
/// first time), with their listings and logos found by name like any other
/// saved channel.
class PlusItvxChannels {
  PlusItvxChannels._();

  static const _doneKey = 'lenny_itvx_channels_added';

  static const channels = [
    ('ITV1', 'https://www.itv.com/watch?channel=itv'),
    ('ITV2', 'https://www.itv.com/watch?channel=itv2'),
    ('ITV3', 'https://www.itv.com/watch?channel=itv3'),
    ('ITV4', 'https://www.itv.com/watch?channel=itv4'),
  ];

  static Future<void> addOnce() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_doneKey) ?? false) return;
      final have = {for (final t in await PlusSaved.ofKind(PlusSavedKind.channel)) t.url};
      var added = false;
      for (final (name, url) in channels) {
        if (have.contains(url)) continue;
        await PlusSaved.save(PlusSavedTitle(
          url: url,
          title: name,
          kind: PlusSavedKind.channel,
          service: 'ITVX',
          savedAt: DateTime.now(),
        ));
        added = true;
      }
      await prefs.setBool(_doneKey, true);
      if (added) await PlusWebGuide.refresh(force: true);
    } catch (_) {}
  }
}
