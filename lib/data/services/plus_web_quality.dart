import 'package:shared_preferences/shared_preferences.dart';

import '../../ui/widgets/plus/plus_split_screen.dart';

/// Lenny: how sharp website channels may play. Lower is smoother on the TV,
/// most of all in split screen, where the TV is also showing an input.
class PlusWebQuality {
  PlusWebQuality._();

  static const _key = 'lenny_web_quality';

  /// 'auto' (the site picks; up to 720p in split screen), '720' or '480'.
  static Future<String> get() async =>
      (await SharedPreferences.getInstance()).getString(_key) ?? 'auto';

  static Future<void> set(String v) async =>
      (await SharedPreferences.getInstance()).setString(_key, v);

  static String label(String v) => switch (v) {
        '720' => 'Up to 720p: smoother',
        '480' => 'Up to 480p: smoothest',
        _ => 'Automatic (up to 720p in split screen)',
      };

  /// The tallest picture a page should pick, or null for no limit.
  static Future<int?> cap() async {
    final v = await get();
    if (v == '480') return 480;
    if (v == '720') return 720;
    return PlusSplitScreen.instance.active ? 720 : null;
  }

  /// A page script that makes the site's player choose a smaller stream:
  /// it reports a screen of that size, and limits hls.js players directly.
  static String script(int cap) => '''
(function(){
  if (window.__lennyCap) return; window.__lennyCap = $cap;
  var h = $cap, w = Math.round($cap * 16 / 9);
  try { Object.defineProperty(window, 'devicePixelRatio', {get: function(){ return 1; }}); } catch(e) {}
  ['width','availWidth'].forEach(function(k){ try { Object.defineProperty(screen, k, {get: function(){ return w; }}); } catch(e) {} });
  ['height','availHeight'].forEach(function(k){ try { Object.defineProperty(screen, k, {get: function(){ return h; }}); } catch(e) {} });
  function capHls(Hls){
    try {
      if (!Hls || Hls.__lennyCapped || !Hls.prototype) return;
      Hls.__lennyCapped = true;
      var attach = Hls.prototype.attachMedia;
      Hls.prototype.attachMedia = function(){
        var self = this;
        try {
          self.on(Hls.Events.MANIFEST_PARSED, function(){
            var best = -1;
            (self.levels || []).forEach(function(l, i){ if (l.height && l.height <= h) best = i; });
            if (best >= 0) self.autoLevelCapping = best;
          });
        } catch(e) {}
        return attach.apply(this, arguments);
      };
    } catch(e) {}
  }
  var held = window.Hls;
  if (held) capHls(held);
  try {
    Object.defineProperty(window, 'Hls', {
      configurable: true,
      get: function(){ return held; },
      set: function(v){ held = v; capHls(v); }
    });
  } catch(e) {}
})();
''';
}
