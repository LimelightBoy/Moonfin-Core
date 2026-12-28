import 'package:shared_preferences/shared_preferences.dart';

import 'plus_saved.dart';
import 'plus_web_guide.dart';

/// Lenny: the UK broadcasters' own live channels (ITVX, Channel 4, Channel
/// 5), added once each as website channels. They play on the broadcaster's
/// own live pages in Lenny's browser (sign in there the first time), with
/// listings and logos found by name like any other saved channel.
class PlusBroadcasterChannels {
  PlusBroadcasterChannels._();

  static const groups = [
    (
      'lenny_itvx_channels_added',
      'ITVX',
      [
        ('ITV1', 'https://www.itv.com/watch?channel=itv'),
        ('ITV2', 'https://www.itv.com/watch?channel=itv2'),
        ('ITV3', 'https://www.itv.com/watch?channel=itv3'),
        ('ITV4', 'https://www.itv.com/watch?channel=itv4'),
      ],
    ),
    (
      'lenny_channel4_channels_added',
      'Channel 4',
      [
        ('Channel 4', 'https://www.channel4.com/now/C4'),
        ('E4', 'https://www.channel4.com/now/E4'),
        ('More4', 'https://www.channel4.com/now/M4'),
        ('Film4', 'https://www.channel4.com/now/F4'),
        ('4seven', 'https://www.channel4.com/now/4S'),
      ],
    ),
    (
      'lenny_channel5_channels_added',
      'Channel 5',
      [
        // 5's site has one live page, where you pick 5, 5STAR, 5USA,
        // 5ACTION or 5SELECT.
        ('Channel 5', 'https://www.channel5.com/live'),
      ],
    ),
  ];

  static Future<void> addOnce() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final have = {for (final t in await PlusSaved.ofKind(PlusSavedKind.channel)) t.url};
      var added = false;
      for (final (doneKey, service, channels) in groups) {
        if (prefs.getBool(doneKey) ?? false) continue;
        for (final (name, url) in channels) {
          if (have.contains(url)) continue;
          await PlusSaved.save(PlusSavedTitle(
            url: url,
            title: name,
            kind: PlusSavedKind.channel,
            service: service,
            savedAt: DateTime.now(),
          ));
          added = true;
        }
        await prefs.setBool(doneKey, true);
      }
      if (added) await PlusWebGuide.refresh(force: true);
    } catch (_) {}
  }
}
