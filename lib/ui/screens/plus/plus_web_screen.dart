import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get_it/get_it.dart';

import '../../../data/services/plus_recorder.dart';
import '../../../data/services/plus_web_quality.dart';
import '../../../data/services/plus_start_elsewhere.dart';
import '../../../data/services/plus_streaming.dart';
import '../../../data/services/plus_web_guide.dart';
import '../../navigation/app_router.dart';
import '../../widgets/plus/plus_live_window.dart';
import '../../../data/services/plus_watching.dart';
import '../../../data/services/theme_music_service.dart';
import '../../screensaver/screensaver_controller.dart';

import '../../../util/system_ui.dart';
import '../../widgets/plus_vpn_chip.dart';
import '../../widgets/plus/plus_save_dialogs.dart';
import '../../../data/services/plus_phone_keyboard.dart';
import '../../widgets/plus/plus_quick_settings.dart';
import '../../widgets/plus/plus_split_screen.dart';
import '../../../data/services/plus_startup.dart';
import '../../../data/services/plus_websites.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../widgets/plus/lenny_glass.dart';

/// Lenny: a website inside the app, driven with the TV remote. The arrows
/// move a pointer, OK clicks, the pointer scrolls the page at the edges, and
/// Back goes back a page, then back to Lenny.
class PlusWebScreen extends StatefulWidget {
  const PlusWebScreen({
    super.key,
    required this.url,
    required this.title,
    this.showVpnChip = false,
    this.findEpisode,
    this.watchKey,
    this.watchEpisode,
    this.nextLabel,
    this.onPlayNext,
    this.liveChannel = false,
  });

  /// Lenny: opened as a saved live channel, so its stream always plays with
  /// sound.
  final bool liveChannel;

  /// Lenny: the website channel open full screen now, if any.
  static String? liveUrl;

  /// Lenny: the next episode, for the Up next card near the end, and what
  /// opens it.
  final String? nextLabel;
  final VoidCallback? onPlayNext;

  /// Lenny: the saved title this is playing, so how far the video got is
  /// kept for Continue watching, and the episode it is.
  final String? watchKey;
  final String? watchEpisode;

  final String url;
  final String title;

  /// Lenny: an episode to look for on the page and open, by its number, name
  /// or air date.
  final PlusEpisodeHint? findEpisode;

  /// For US-only sites like CBS: shows whether the VPN looks to be on.
  final bool showVpnChip;

  static Future<void> open(
    BuildContext context, {
    required String url,
    required String title,
    bool showVpnChip = false,
    PlusEpisodeHint? findEpisode,
    String? watchKey,
    String? watchEpisode,
    String? nextLabel,
    VoidCallback? onPlayNext,
    bool liveChannel = false,
  }) {
    // Lenny: over everything (the top bar and menus too), full screen.
    return Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => PlusWebScreen(
          url: url,
          title: title,
          showVpnChip: showVpnChip,
          findEpisode: findEpisode,
          watchKey: watchKey,
          watchEpisode: watchEpisode,
          nextLabel: nextLabel,
          onPlayNext: onPlayNext,
          liveChannel: liveChannel,
        ),
      ),
    );
  }

  @override
  State<PlusWebScreen> createState() => _PlusWebScreenState();
}

/// Lenny: what to look for when opening one episode of a saved show.
class PlusEpisodeHint {
  const PlusEpisodeHint({this.season, this.number, this.name, this.aired});
  final int? season;
  final int? number;
  final String? name;
  final DateTime? aired;
}

/// Lenny: moves a white outline between the things on a page that can be
/// selected, like a TV app: arrows go to the nearest one that way, OK presses
/// it. While a video plays, OK pauses and left and right skip 10 seconds.
const _lennyNavJs = r'''
if(!window.__lenny){window.__lenny=(function(){
 var cur=null;
 var st=document.createElement('style');
 st.textContent='.__lennyf{outline:4px solid #fff !important;outline-offset:3px !important;box-shadow:0 0 0 8px rgba(0,0,0,.5),0 0 24px rgba(255,255,255,.65) !important;border-radius:6px;}';
 (document.head||document.documentElement).appendChild(st);
 function vis(e){var r=e.getBoundingClientRect();if(r.width<6||r.height<6)return false;var s=getComputedStyle(e);return s.visibility!='hidden'&&s.display!='none'&&s.opacity!='0';}
 var cache=null,cacheAt=0;
 function items(){var now=Date.now();if(cache&&now-cacheAt<700)return cache;var q='a[href],button,input,select,textarea,video,summary,[role=button],[role=link],[role=tab],[role=menuitem],[role=option],[onclick],[tabindex]:not([tabindex="-1"]),iframe';
  var all=[].slice.call(document.querySelectorAll(q)).filter(vis);
  var set1=new Set(all);
  cache=all.filter(function(e){for(var p=e.parentElement;p;p=p.parentElement){if(set1.has(p)&&p.tagName!='BODY')return false;}return true;});cacheAt=now;return cache;}
 function set(e){if(cur)cur.classList.remove('__lennyf');cur=e;if(!e)return;e.classList.add('__lennyf');var r=e.getBoundingClientRect(),m=Math.min(120,innerHeight*0.15);if(r.top<m||r.bottom>innerHeight-m){if(window.__lennyPinned&&window.__lennyRelease)window.__lennyRelease();var y=r.top<m?r.top-m:r.bottom-(innerHeight-m);window.scrollBy({top:y,behavior:'instant'});cacheAt=0;}if(r.left<0||r.right>innerWidth){e.scrollIntoView({block:'nearest',inline:'nearest'});cacheAt=0;}}
 function ok(){return cur&&document.contains(cur)&&vis(cur);}
 function first(){var vh=innerHeight,best=null,bd=1e12;items().forEach(function(e){var r=e.getBoundingClientRect();if(r.bottom<0||r.top>vh)return;var d=Math.max(0,r.top)*3+r.left;if(d<bd){bd=d;best=e;}});return best||items()[0]||null;}
 function move(dir){if(!ok()){set(first());return cur?'ok':'none';}
  var c=cur.getBoundingClientRect(),cx=c.left+c.width/2,cy=c.top+c.height/2,best=null,bs=1e12;
  items().forEach(function(e){if(e===cur||cur.contains(e)||e.contains(cur))return;
   var r=e.getBoundingClientRect(),x=r.left+r.width/2,y=r.top+r.height/2,main,cross;
   if(dir=='right'){if(r.left<c.right-4&&x<=cx+4)return;main=Math.max(0,r.left-c.right);cross=Math.abs(y-cy);}
   if(dir=='left'){if(r.right>c.left+4&&x>=cx-4)return;main=Math.max(0,c.left-r.right);cross=Math.abs(y-cy);}
   if(dir=='down'){if(r.top<c.bottom-4&&y<=cy+4)return;main=Math.max(0,r.top-c.bottom);cross=Math.abs(x-cx);}
   if(dir=='up'){if(r.bottom>c.top+4&&y>=cy-4)return;main=Math.max(0,c.top-r.bottom);cross=Math.abs(x-cx);}
   var sc=main+cross*2.5;if(sc<bs){bs=sc;best=e;}});
  if(best){set(best);return 'ok';}return 'edge';}
 function video(){var v=[].slice.call(document.querySelectorAll('video')).filter(function(v){var r=v.getBoundingClientRect();return !v.paused&&r.width*r.height>innerWidth*innerHeight*0.35;});return v[0]||null;}
 function key(k){var v=video();
  if(v){if(k=='left'){v.currentTime=Math.max(0,v.currentTime-10);return 'seek';}
   if(k=='right'){v.currentTime=v.currentTime+10;return 'seek';}
   if(k=='ok'){v.pause();return 'pause';}}
  if(k=='ok'){if(!ok()){set(first());return 'none';}var e=cur;
   if(e.tagName=='VIDEO'){if(e.paused)e.play();else e.pause();return 'video';}
   if(e.tagName=='IFRAME'){var r=e.getBoundingClientRect();var small=r.width>=200&&r.height<=140;
    var x=small?r.left+Math.min(40,r.width*0.15):r.left+r.width/2;return 'tap:'+x+','+(r.top+r.height/2)+','+innerWidth;}
   if(e.tagName=='INPUT'||e.tagName=='TEXTAREA'||e.tagName=='SELECT'){e.focus();if(e.tagName!='SELECT')return 'input';}
   if(e.focus)e.focus();e.click();return 'click';}
  return move(k);}
 return {key:key,clear:function(){set(null);}};
})();}
''';

class _PlusWebScreenState extends State<PlusWebScreen> {
  bool _lennyEpisodeTried = false;

  /// Lenny: app-style moving (true) or the free cursor, per site.
  bool _appMode = true;
  static const _cursorSitesKey = 'lenny_web_cursor_sites';
  bool _appBusy = false;

  String get _host =>
      (Uri.tryParse(widget.url)?.host ?? '').replaceFirst('www.', '');

  Future<void> _loadMode() async {
    try {
      final p = await SharedPreferences.getInstance();
      final cursor = p.getStringList(_cursorSitesKey) ?? const [];
      if (mounted) setState(() => _appMode = !cursor.contains(_host));
    } catch (_) {}
  }

  Future<void> _toggleMode() async {
    setState(() => _appMode = !_appMode);
    if (_appMode) {
      _showBar = false;
    } else {
      unawaited(_web?.evaluateJavascript(source: '$_lennyNavJs window.__lenny.clear();'));
    }
    PlusStartup.showNotice(
      _appMode
          ? 'Moving like an app. Yellow for the cursor.'
          : 'Cursor. Yellow to move like an app.',
      hideAfter: const Duration(seconds: 3),
    );
    try {
      final p = await SharedPreferences.getInstance();
      final cursor = {...?p.getStringList(_cursorSitesKey)};
      _appMode ? cursor.remove(_host) : cursor.add(_host);
      await p.setStringList(_cursorSitesKey, cursor.toList());
    } catch (_) {}
  }

  /// Lenny: the biggest icon the site offers (an app icon first), kept as
  /// the site's logo for its tile and badges.
  Future<void> _lennyKeepLogo() async {
    try {
      final found = await _web?.evaluateJavascript(source: r'''
(function(){
  var best=null,bs=-1;
  var links=document.querySelectorAll('link[rel~="icon"],link[rel="apple-touch-icon"],link[rel="apple-touch-icon-precomposed"],link[rel="shortcut icon"],link[rel="mask-icon"]');
  for (var i=0;i<links.length;i++){
    var l=links[i], rel=(l.rel||'').toLowerCase();
    if (rel.indexOf('mask')>=0) continue;
    var size=0, sz=(l.getAttribute('sizes')||'').split(/\s+/)[0];
    if (sz && sz.indexOf('x')>0) size=parseInt(sz,10)||0;
    if (/\.svg(\?|$)/i.test(l.href)) size=Math.max(size,200);
    if (rel.indexOf('apple-touch-icon')>=0) size=Math.max(size,180);
    if (size>bs){bs=size;best=l.href;}
  }
  return best||'';
})();
''');
      final page = (await _web?.getUrl())?.toString() ?? widget.url;
      if (found is String && found.startsWith('http')) {
        await PlusSiteLogos.remember(page, found);
      }
    } catch (_) {}
  }

  /// Sends a key to the page's own navigation; at the top or bottom of the
  /// page with nothing further that way, the page scrolls instead.
  // Lenny: a press that arrives while the last is still going is kept and
  // sent straight after, instead of being lost; held arrows don't pile up
  // more than one behind.
  String? _appQueued;

  Future<void> _appKey(String key) async {
    if (_appBusy) {
      _appQueued = key;
      return;
    }
    _appBusy = true;
    try {
      // The page keeps the navigator once it has it, so most presses only
      // send the key.
      var r = await _web?.evaluateJavascript(
        source: 'window.__lenny?window.__lenny.key(${jsonEncode(key)}):"__load"',
      );
      if (r == '__load') {
        r = await _web?.evaluateJavascript(
          source: '$_lennyNavJs window.__lenny.key(${jsonEncode(key)});',
        );
      }
      // Lenny: a box inside another site's frame, like "Verify you are
      // human", only takes a real press, so Lenny presses the screen there.
      if (r is String && r.startsWith('tap:')) {
        final parts = r.substring(4).split(',').map(double.tryParse).toList();
        if (parts.length == 3 && !parts.contains(null) && mounted) {
          final box = _webKey.currentContext?.findRenderObject();
          final width = box is RenderBox && box.hasSize
              ? box.size.width
              : MediaQuery.sizeOf(context).width;
          final scale = parts[2]! / width;
          await _realTap(Offset(parts[0]! / scale, parts[1]! / scale));
        }
        return;
      }
      if (r == 'edge' || r == 'none') {
        final h = MediaQuery.sizeOf(context).height;
        if (key == 'down') await _scroll(0, h * 0.6);
        if (key == 'up') await _scroll(0, -h * 0.6);
      }
    } catch (_) {
    } finally {
      _appBusy = false;
      final next = _appQueued;
      _appQueued = null;
      if (next != null) unawaited(_appKey(next));
    }
  }

  static const _months = [
    'january', 'february', 'march', 'april', 'may', 'june', 'july',
    'august', 'september', 'october', 'november', 'december',
  ];

  /// Looks through the page's links for the episode, scoring each on its
  /// name, its number and its air date, and opens the best one. Pages that
  /// load more as you scroll get a second look further down.
  Future<void> _lennyFindEpisode() async {
    final hint = widget.findEpisode;
    if (hint == null || _lennyEpisodeTried) return;
    _lennyEpisodeTried = true;
    final d = hint.aired;
    final dates = <String>[
      if (d != null) ...[
        '${_months[d.month - 1]} ${d.day}, ${d.year}',
        '${_months[d.month - 1].substring(0, 3)} ${d.day}, ${d.year}',
        '${d.day} ${_months[d.month - 1]} ${d.year}',
        '${d.day} ${_months[d.month - 1].substring(0, 3)} ${d.year}',
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
        '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}-${d.year}',
        '${d.month}/${d.day}/${d.year}',
        '${_months[d.month - 1]}-${d.day}-${d.year}',
      ],
    ];
    final s = hint.season;
    final n = hint.number;
    final numbers = <String>[
      if (s != null && n != null) ...[
        's${s}e$n',
        's${s.toString().padLeft(2, '0')}e${n.toString().padLeft(2, '0')}',
        'season $s episode $n',
        'season-$s-episode-$n',
        'season/$s/episode/$n',
        'season=$s&episode=$n',
        'season-$s/episode-$n',
        '${s}x${n.toString().padLeft(2, '0')}',
      ],
    ];
    final looseNumbers = <String>[
      if (n != null) ...['episode $n', 'episode-$n', 'ep $n', 'ep. $n', 'ep$n'],
    ];
    final name = (hint.name ?? '').toLowerCase().trim();
    // Links are scored on the episode's title, its full season-and-episode
    // number and its air date. An "Episode 1" with nothing else only counts
    // once the right season is showing, so another season's episode 1
    // isn't picked by mistake.
    String find(bool allowLoose) => '''
(function(){
  var dates=${jsonEncode(dates)}, nums=${jsonEncode(numbers)}, loose=${jsonEncode(looseNumbers)};
  var name=${jsonEncode(name.length > 3 ? name : '')};
  var allowLoose=${allowLoose ? 'true' : 'false'};
  function has(text, w){ var k=text.indexOf(w); while(k>=0){ if(!/[0-9]/.test(text.charAt(k+w.length))) return true; k=text.indexOf(w,k+1);} return false; }
  var best=null, bestScore=0;
  var links=document.querySelectorAll('a[href]');
  for (var i=0;i<links.length;i++){
    var a=links[i];
    var text=((a.innerText||'')+' '+(a.getAttribute('aria-label')||'')+' '+(a.title||'')+' '+(function(h){try{return decodeURIComponent(h);}catch(e){return h;}})(a.getAttribute('href')||'')).toLowerCase().replace(/\\s+/g,' ');
    var score=0;
    if (name && text.indexOf(name)>=0) score+=4;
    for (var j=0;j<nums.length;j++){ if (has(text, nums[j])){ score+=4; break; } }
    for (var j=0;j<dates.length;j++){ if (text.indexOf(dates[j])>=0){ score+=4; break; } }
    if (allowLoose){ for (var j=0;j<loose.length;j++){ if (has(text, loose[j])){ score+=2; break; } } }
    if (score>bestScore){ bestScore=score; best=a.href; }
  }
  if (best && (bestScore>=4 || (allowLoose && bestScore>=2))){ window.location.href=best; return best; }
  return '';
})();
''';
    // Picks the season on the page, from a tab, button, link or drop-down.
    final pickSeason = s == null
        ? ''
        : '''
(function(){
  var want=[${jsonEncode('season $s')}, ${jsonEncode('s$s')}, ${jsonEncode('series $s')}, ${jsonEncode('$s')}];
  var sels=document.querySelectorAll('select');
  for (var i=0;i<sels.length;i++){
    var o=sels[i].options;
    for (var j=0;j<o.length;j++){
      var t=(o[j].text||'').toLowerCase().trim();
      if (t===want[0]||t===want[1]||t===want[2]||(t===want[3]&&/season/i.test(sels[i].name+sels[i].id+sels[i].className))){
        sels[i].selectedIndex=j; sels[i].dispatchEvent(new Event('change',{bubbles:true})); return 'select';
      }
    }
  }
  var els=document.querySelectorAll('a,button,li,[role=tab],[role=button],span,div');
  for (var i=0;i<els.length;i++){
    var e=els[i];
    if (e.children.length>2) continue;
    var t=(e.innerText||'').toLowerCase().replace(/\\s+/g,' ').trim();
    if (t===want[0]||t===want[1]||t===want[2]){ e.click(); return 'click'; }
  }
  return '';
})();
''';
    var pickedSeason = false;
    for (var attempt = 0; attempt < 4; attempt++) {
      await Future<void>.delayed(
        Duration(milliseconds: attempt == 0 ? 1500 : 2500),
      );
      if (!mounted) return;
      try {
        final found = await _web?.evaluateJavascript(
          source: find(pickedSeason || s == null),
        );
        if (found is String && found.isNotEmpty) return;
        if (!pickedSeason && pickSeason.isNotEmpty) {
          final how = await _web?.evaluateJavascript(source: pickSeason);
          if (how is String && how.isNotEmpty) {
            pickedSeason = true;
            continue;
          }
        }
        await _web?.evaluateJavascript(
          source: 'window.scrollTo(0, document.body.scrollHeight);',
        );
      } catch (_) {}
    }
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text("Couldn't find that episode here. Pick it from the page."),
        duration: Duration(seconds: 5),
      ),
    );
  }

  static const _desktopAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  bool get _desktopSite {
    final host = Uri.tryParse(widget.url)?.host ?? '';
    return host.endsWith('cbs.com') || host.endsWith('paramountplus.com');
  }

  /// Null to load [uri] as it is, '' to drop it, else the web page to load
  /// instead of an app link.
  static String? _webVersionOf(Uri uri) {
    String? fromApp(String link) {
      final u = Uri.tryParse(link);
      if (u == null) return null;
      if (u.scheme == 'http' || u.scheme == 'https') return link;
      // cbs://www.cbs.com/shows/video/ID -> https://www.cbs.com/shows/video/ID/
      if (u.host.contains('.')) {
        return Uri(
          scheme: 'https',
          host: u.host,
          path: u.path,
          query: u.query.isEmpty ? null : u.query,
        ).toString();
      }
      return null;
    }

    final scheme = uri.scheme;
    if (scheme == 'http' || scheme == 'https') {
      final host = uri.host;
      final redirector = host == 'smart.link' ||
          host.endsWith('.smart.link') ||
          host.endsWith('app.link') ||
          host.endsWith('onelink.me') ||
          host.endsWith('adj.st');
      if (!redirector) return null;
      for (final key in ['deeplink', 'deep_link', 'url', 'link', 'fallback_url']) {
        final v = uri.queryParameters[key];
        if (v != null && v.isNotEmpty) {
          final web = fromApp(v);
          if (web != null) return web;
        }
      }
      return '';
    }
    if (scheme == 'intent') {
      final fallback = RegExp(r'S\.browser_fallback_url=([^;]+)')
          .firstMatch(uri.toString())
          ?.group(1);
      if (fallback != null) return Uri.decodeComponent(fallback);
      final path = uri.toString().replaceFirst(RegExp(r'^intent://'), '');
      final host = path.split('#').first;
      return host.contains('.') ? 'https://$host' : '';
    }
    if (scheme == 'about' || scheme == 'data' || scheme == 'blob' ||
        scheme == 'javascript') {
      return null;
    }
    return fromApp(uri.toString()) ?? '';
  }

  InAppWebViewController? _web;

  // Lenny: the video's place, as the page last reported it.
  int? _videoPos;
  int? _videoLen;
  DateTime _lastSaved = DateTime.fromMillisecondsSinceEpoch(0);

  /// Lenny: every frame, players inside other sites' frames included, sends
  /// the longest video's place to the page, which hands it to Lenny.
  /// Lenny: tells Lenny when a text box on the page has focus, so the
  /// "type from your phone" code can show, and lets the phone type into it.
  static const _typingJs = r'''
(function(){if(window.__lennyTypeOn)return;window.__lennyTypeOn=1;
function ok(e){if(!e)return false;if(e.isContentEditable)return true;if(e.tagName=='TEXTAREA')return true;if(e.tagName!='INPUT')return false;var t=(e.type||'text').toLowerCase();return ['text','search','email','password','url','tel','number',''].indexOf(t)>=0;}
function val(e){return e.isContentEditable?e.innerText:e.value;}
function send(e){try{window.flutter_inappwebview.callHandler('lennyInput',!!e,e?(e.type||'').toLowerCase()=='password':false,e?String(val(e)||''):'');}catch(x){}}
document.addEventListener('focusin',function(ev){var e=ev.target;if(ok(e)){window.__lennyField=e;send(e);}},true);
document.addEventListener('focusout',function(ev){if(ev.target===window.__lennyField){setTimeout(function(){if(document.activeElement!==window.__lennyField){window.__lennyField=null;send(null);}},300);}},true);
window.__lennySetText=function(t){var e=window.__lennyField;if(!e)return;if(e.isContentEditable){e.innerText=t;}else{var p=e.tagName=='TEXTAREA'?HTMLTextAreaElement.prototype:HTMLInputElement.prototype;var d=Object.getOwnPropertyDescriptor(p,'value');if(d&&d.set){d.set.call(e,t);}else{e.value=t;}}e.dispatchEvent(new Event('input',{bubbles:true}));e.dispatchEvent(new Event('change',{bubbles:true}));};
window.__lennySubmit=function(){var e=window.__lennyField;if(!e)return;['keydown','keypress','keyup'].forEach(function(k){e.dispatchEvent(new KeyboardEvent(k,{key:'Enter',code:'Enter',keyCode:13,which:13,bubbles:true}));});var f=e.form;if(f){if(f.requestSubmit){f.requestSubmit();}else{f.submit();}}};
})();
''';

  void _onWebInput(List<dynamic> args) {
    if (defaultTargetPlatform == TargetPlatform.iOS) return;
    final open = args.isNotEmpty && args[0] == true;
    final phone = PlusPhoneKeyboard.instance;
    if (!open) {
      phone.webField.value = null;
      return;
    }
    phone.webField.value = PlusWebField(
      password: args.length > 1 && args[1] == true,
      text: args.length > 2 ? '${args[2]}' : '',
      setText: (t) => unawaited(
        _web?.evaluateJavascript(source: 'window.__lennySetText&&window.__lennySetText(${jsonEncode(t)});'),
      ),
      submit: () => unawaited(
        _web?.evaluateJavascript(source: 'window.__lennySubmit&&window.__lennySubmit();'),
      ),
    );
  }

  static const _progressJs = r'''
(function(){
  if (window.__lennyProgress) return; window.__lennyProgress = true;
  var top = window.top === window;
  function report(t, d, playing){
    if (top && window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
      window.flutter_inappwebview.callHandler('lennyVideo', t, d, playing);
    } else if (!top) {
      try { window.top.postMessage({lennyVideo: [t, d, playing]}, '*'); } catch(e) {}
    }
  }
  // Lenny: the player, a big video here or the frame another site's video
  // plays in, stays pinned to the screen so the page can't slide away.
  var playerFrame = null;
  if (top) window.addEventListener('message', function(e){
    var v = e.data && e.data.lennyVideo;
    if (v && v.length === 3) {
      report(v[0], v[1], v[2]);
      document.querySelectorAll('iframe').forEach(function(f){
        // Only a frame that's playing with sound counts as the player.
        try { if (f.contentWindow === e.source && v[2]) playerFrame = f; } catch(x) {}
      });
    }
  });
  function player(){
    var area = innerWidth * innerHeight, best = null, bestA = 0;
    // Only a video you're actually watching: one that's played with sound.
    // Silent previews and trailers on a show's page don't hold the page.
    document.querySelectorAll('video').forEach(function(v){
      if (!v.__lennyWatched) return;
      var r = v.getBoundingClientRect(), a = r.width * r.height;
      if (a > area * 0.45 && a > bestA) { best = v; bestA = a; }
    });
    if (!best && playerFrame && document.contains(playerFrame)) {
      var r = playerFrame.getBoundingClientRect();
      if (r.width * r.height > area * 0.45) best = playerFrame;
    }
    return best;
  }
  var pinY = null;
  // The player box: the picture and the site's own controls with it (a bar
  // under the picture, or one laid over it), but not the rest of the page.
  function rootOf(p){
    if (p.tagName !== 'VIDEO') return p;
    var rv = p.getBoundingClientRect(), root = p;
    for (var a = p.parentElement; a && a !== document.body && a !== document.documentElement; a = a.parentElement) {
      var ra = a.getBoundingClientRect();
      if (ra.width > rv.width * 1.1 + 10 || ra.height > rv.height * 1.35 + 10) break;
      // A box that scrolls is the page around the player, not the player.
      var oy = getComputedStyle(a).overflowY;
      if ((oy === 'auto' || oy === 'scroll' || oy === 'overlay') && a.scrollHeight > a.clientHeight + 2) break;
      root = a;
    }
    return root;
  }
  // When the picture and a control bar under it don't both fit on the screen,
  // the picture is made a little shorter so the whole player shows.
  function fit(root, v){
    if (v.tagName !== 'VIDEO' || root === v || v.__lennyFit) return;
    var rr = root.getBoundingClientRect(), rv = v.getBoundingClientRect();
    var extra = rr.height - rv.height;
    if (rr.height <= innerHeight + 2 || extra < 8 || extra > innerHeight * 0.35) return;
    var target = Math.floor(innerHeight - extra);
    v.__lennyFit = true;
    for (var el = v; el && el !== root; el = el.parentElement) {
      if (Math.abs(el.getBoundingClientRect().height - rv.height) > 3) continue;
      el.style.setProperty('height', target + 'px', 'important');
      el.style.setProperty('max-height', target + 'px', 'important');
    }
    v.style.setProperty('object-fit', 'contain', 'important');
  }
  var lastHref = location.href;
  function pin(){
    // Lenny: a new page (sites that change page without reloading) forgets
    // the old player, which may still sit at the bottom of the new one.
    if (location.href !== lastHref) {
      lastHref = location.href;
      pinY = null;
      window.__lennyPinned = false;
      document.querySelectorAll('video').forEach(function(v){ v.__lennyWatched = false; });
      try { letGo(); } catch(x) {}
    }
    // Channel up/down lets the page move on purpose, until a video plays.
    if (window.__lennyFree) { window.__lennyPinned = false; pinY = null; return; }
    var p = player();
    if (!p) { pinY = null; window.__lennyPinned = false; return; }
    window.__lennyPinned = true;
    var box = rootOf(p);
    // Lenny: on a live channel the playing picture is held over the whole
    // screen straight away, so nothing the site adds above it (adverts,
    // banners, a schedule loading) can push it up and back. Holding OK lets
    // it go if you want the page.
    if (window.__lennyLive && !fitUserOff && !box.__lennyFull && !(p.__lennyHeldAt > Date.now() - 3000)) {
      p.__lennyHeldAt = Date.now();
      holdFull(p);
      fitOn = true;
      document.documentElement.style.overflow = 'hidden';
      return;
    }
    if (box.__lennyFull) return;
    fit(box, p);
    var r = box.getBoundingClientRect();
    if (pinY === null) {
      // Line the player box up with the screen: its top with the screen's,
      // or centred when it's shorter than the screen.
      pinY = Math.max(0, Math.round(window.scrollY + r.top - Math.max(0, (innerHeight - r.height) / 2)));
    }
    if (Math.abs(window.scrollY - pinY) > 2 || window.scrollX !== 0) window.scrollTo(0, pinY);
    // Many players sit in a box of their own that scrolls, not the page, so
    // if the player is still part off the screen, every box around it is
    // scrolled back to show it whole.
    var r2 = box.getBoundingClientRect();
    var off = r2.height <= innerHeight + 4 && (r2.top < -4 || r2.bottom > innerHeight + 4);
    if (off && !box.__lennyFull) {
      try { box.scrollIntoView({block: 'center', inline: 'center', behavior: 'instant'}); } catch(x) { box.scrollIntoView(); }
      setTimeout(function(){
        // Still off (moved by the site's own layout, not scrolling): hold
        // the whole player box, controls included, over the screen.
        var r3 = box.getBoundingClientRect();
        if (r3.top < -4 || r3.bottom > innerHeight + 4) holdFull(p);
      }, 400);
    }
  }
  // Holds a player over the whole screen: its box in this frame, and the
  // frames it sits in, all the way up.
  function holdFull(p){
    var box = rootOf(p);
    stretch(box);
    if (p.tagName === 'VIDEO') p.style.setProperty('object-fit', 'contain', 'important');
    if (!top) { try { window.parent.postMessage({lennyFull: true}, '*'); } catch(x) {} }
  }
  function letGo(){
    document.querySelectorAll('[style*="2147483647"]').forEach(function(el){ unstretch(el); });
    if (!top) { try { window.parent.postMessage({lennyFull: false}, '*'); } catch(x) {} }
  }
  // Lenny's "fit to screen" (holding OK): every frame holds its own big
  // picture, or lets it go again, and passes the word to frames inside it.
  var fitOn = false, fitUserOff = false;
  function fitAll(on){
    fitOn = on;
    var v = null, a = 0;
    document.querySelectorAll('video').forEach(function(x){
      var r = x.getBoundingClientRect(); if (r.width * r.height > a) { a = r.width * r.height; v = x; }
    });
    if (on && v && a > 20000) holdFull(v);
    if (!on) letGo();
    for (var i = 0; i < window.frames.length; i++) {
      try { window.frames[i].postMessage({lennyFit: on}, '*'); } catch(x) {}
    }
  }
  window.addEventListener('message', function(e){
    if (e.data && typeof e.data.lennyFit === 'boolean' && e.source === window.parent) fitAll(e.data.lennyFit);
  });
  if (top) window.__lennyFitToggle = function(){ fitAll(!fitOn); fitUserOff = !fitOn; if (!fitOn) document.documentElement.style.overflow = ''; return fitOn ? 'on' : 'off'; };
  // Every frame pins its own page, so a player inside another site's frame
  // can't slide either when its menus open.
  // A video counts as being watched once it plays with sound. Pausing and
  // playing again keeps the player exactly where it was held.
  function watched(e){
    var v = e.target;
    if (v && v.tagName === 'VIDEO' && !v.muted && v.volume > 0) v.__lennyWatched = true;
  }
  document.addEventListener('play', function(e){
    watched(e);
    if (window.__lennyFree) { window.__lennyFree = false; pinY = null; }
  }, true);
  document.addEventListener('playing', watched, true);
  document.addEventListener('volumechange', function(e){ if (!e.target.paused) watched(e); }, true);
  if (top) window.addEventListener('message', function(e){
    if (e.data && e.data.lennyVideo && e.data.lennyVideo[2]) window.__lennyFree = false;
  });
  window.addEventListener('scroll', function(){ if (pinY !== null) pin(); }, {passive: true});
  setInterval(pin, 1000);
  // Lenny: the page changing size (adverts or a schedule loading above the
  // player) puts the player back at once, rather than up to a second later.
  try {
    var shifted = null;
    new ResizeObserver(function(){
      if (pinY === null) return;
      clearTimeout(shifted);
      shifted = setTimeout(function(){ pinY = null; pin(); }, 60);
    }).observe(document.documentElement);
  } catch(x) {}
  // Lenny: scrolling with the remote lets go of a held player (except on a
  // live channel), so the page can always be moved.
  window.__lennyRelease = function(){
    if (window.__lennyLive) return false;
    window.__lennyFree = true; window.__lennyPinned = false; pinY = null;
    try { letGo(); } catch(x) {}
    return true;
  };

  // Lenny: live channels sometimes start muted (sites mute autoplay). A big
  // video that's live (a saved live channel, or a stream with no end) gets
  // its sound turned on once; if you mute it yourself after that, it stays
  // muted. Small or silent background clips are left alone.
  function soundOn(v){
    if (!v || v.tagName !== 'VIDEO' || v.__lennySoundOn) return;
    if (!(window.__lennyLive || v.duration === Infinity)) return;
    var r = v.getBoundingClientRect();
    if (r.width * r.height < innerWidth * innerHeight * 0.2) return;
    v.__lennySoundOn = true;
    function unmute(){
      try { v.muted = false; if (v.volume < 0.05) v.volume = 1; } catch(x) {}
    }
    unmute();
    // Some players put their own mute back; try once more, and press the
    // player's own unmute button if it has one.
    setTimeout(function(){
      if (!v.muted && v.volume > 0.05) return;
      unmute();
      var b = document.querySelector('[aria-label*="unmute" i],[title*="unmute" i],[aria-label*="sound on" i],[class*="unmute" i]');
      if (b) { try { b.click(); } catch(x) {} }
    }, 1500);
  }
  document.addEventListener('playing', function(e){ soundOn(e.target); }, true);

  // Lenny's own full screen: when a player asks for full screen, the player
  // (and the frame it sits in) is stretched over the whole page and held
  // there, so the picture can't move. Its full-screen button again undoes it.
  var FULL = ';position:fixed!important;left:0!important;top:0!important;right:0!important;bottom:0!important;width:100vw!important;height:100vh!important;max-width:none!important;max-height:none!important;margin:0!important;transform:none!important;z-index:2147483647!important;background:#000!important';
  // Anything above the player that's moved, tilted or filtered would carry
  // a "fixed" player along with it, so those are set straight while it's held.
  var straightened = [];
  function straighten(el){
    for (var a = el.parentElement; a && a !== document.documentElement; a = a.parentElement) {
      var cs = getComputedStyle(a);
      if (cs.transform !== 'none' || cs.filter !== 'none' || cs.perspective !== 'none' ||
          /paint|layout|strict|content/.test(cs.contain || '') || cs.willChange.indexOf('transform') >= 0) {
        straightened.push([a, a.getAttribute('style')]);
        a.style.setProperty('transform', 'none', 'important');
        a.style.setProperty('filter', 'none', 'important');
        a.style.setProperty('perspective', 'none', 'important');
        a.style.setProperty('contain', 'none', 'important');
        a.style.setProperty('will-change', 'auto', 'important');
      }
    }
  }
  function unstraighten(){
    straightened.forEach(function(p){ if (p[1] == null) p[0].removeAttribute('style'); else p[0].setAttribute('style', p[1]); });
    straightened = [];
  }
  function stretch(el){
    if (!el || el.__lennyFull) return;
    el.__lennyFull = true; el.__lennyStyle = el.getAttribute('style');
    el.setAttribute('style', (el.__lennyStyle || '') + FULL);
    straighten(el);
  }
  function unstretch(el){
    if (!el || !el.__lennyFull) return;
    el.__lennyFull = false;
    if (el.__lennyStyle == null) el.removeAttribute('style'); else el.setAttribute('style', el.__lennyStyle);
    unstraighten();
  }
  var fullEl = null;
  function changed(el){
    try { document.dispatchEvent(new Event('fullscreenchange', {bubbles: true})); } catch(x) {}
    try { document.dispatchEvent(new Event('webkitfullscreenchange', {bubbles: true})); } catch(x) {}
    try { if (el) el.dispatchEvent(new Event('fullscreenchange', {bubbles: true})); } catch(x) {}
  }
  function enter(){
    var el = this; if (fullEl && fullEl !== el) unstretch(fullEl);
    fullEl = el; stretch(el); document.documentElement.style.overflow = 'hidden';
    if (!top) { try { window.top.postMessage({lennyFull: true}, '*'); } catch(x) {} }
    pinY = null; changed(el); return Promise.resolve();
  }
  function leave(){
    var el = fullEl; fullEl = null; unstretch(el); document.documentElement.style.overflow = '';
    if (!top) { try { window.top.postMessage({lennyFull: false}, '*'); } catch(x) {} }
    changed(el); return Promise.resolve();
  }
  try {
    Element.prototype.requestFullscreen = enter;
    Element.prototype.webkitRequestFullscreen = enter;
    Element.prototype.webkitRequestFullScreen = enter;
    HTMLVideoElement.prototype.webkitEnterFullscreen = enter;
    Document.prototype.exitFullscreen = leave;
    Document.prototype.webkitExitFullscreen = leave;
    Document.prototype.webkitCancelFullScreen = leave;
    ['fullscreenElement','webkitFullscreenElement','webkitCurrentFullScreenElement'].forEach(function(k){
      Object.defineProperty(Document.prototype, k, {configurable: true, get: function(){ return fullEl; }});
    });
    ['fullscreenEnabled','webkitFullscreenEnabled'].forEach(function(k){
      Object.defineProperty(Document.prototype, k, {configurable: true, get: function(){ return true; }});
    });
  } catch(x) {}
  window.addEventListener('message', function(e){
    if (!e.data || typeof e.data.lennyFull !== 'boolean') return;
    document.querySelectorAll('iframe').forEach(function(f){
      try {
        if (f.contentWindow !== e.source) return;
        if (e.data.lennyFull) { stretch(f); document.documentElement.style.overflow = 'hidden'; }
        else { unstretch(f); document.documentElement.style.overflow = ''; }
        // Frames inside frames: the one around this one is held too.
        if (!top) { try { window.parent.postMessage({lennyFull: e.data.lennyFull}, '*'); } catch(x) {} }
      } catch(x) {}
    });
  });
  setInterval(function(){
    var best = null;
    document.querySelectorAll('video').forEach(function(v){
      if (isFinite(v.duration) && v.duration > 120 && (!best || v.duration > best.duration)) best = v;
    });
    if (best && best.currentTime > 5) report(Math.floor(best.currentTime), Math.floor(best.duration), !best.paused && !best.ended && !best.muted);
  }, 5000);
})();
''';

  // Lenny: the Up next card, like the one after a Plex episode.
  bool _upNextShown = false;
  bool _upNextDismissed = false;
  int _upNextCount = 15;
  Timer? _upNextTimer;
  final _upNextFocus = FocusNode(debugLabel: 'lenny-up-next');

  void _checkUpNext() {
    if (widget.onPlayNext == null || _upNextShown || _upNextDismissed) return;
    final pos = _videoPos, len = _videoLen;
    if (pos == null || len == null || len < 300) return;
    // The last 40 seconds, or the last 4% for credits on a long episode.
    final left = len - pos;
    if (left > 40 && pos / len < 0.96) return;
    if (!mounted) return;
    setState(() {
      _upNextShown = true;
      _upNextCount = 15;
    });
    _upNextFocus.requestFocus();
    _upNextTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (_upNextCount <= 1) {
        t.cancel();
        _playNext();
      } else {
        setState(() => _upNextCount--);
      }
    });
  }

  void _dismissUpNext() {
    _upNextTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _upNextShown = false;
      _upNextDismissed = true;
    });
    _focus.requestFocus();
  }

  void _playNext() {
    _upNextTimer?.cancel();
    final next = widget.onPlayNext;
    unawaited(_saveProgress());
    Navigator.of(context).maybePop();
    if (next != null) Future<void>.delayed(const Duration(milliseconds: 300), next);
  }

  Widget _upNextCard() => Positioned(
    right: 40,
    bottom: 40,
    child: Material(
      type: MaterialType.transparency,
      child: LennyGlassBox(
        radius: 18,
        frosted: false,
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'UP NEXT',
              style: TextStyle(color: LennyGlass.softText, fontSize: 13, letterSpacing: 1.2),
            ),
            const SizedBox(height: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                widget.nextLabel ?? 'Next episode',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton.icon(
                  focusNode: _upNextFocus,
                  style: LennyGlass.button(),
                  onPressed: _playNext,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text('Play now ($_upNextCount)'),
                ),
                const SizedBox(width: 12),
                OutlinedButton(
                  style: LennyGlass.button(),
                  onPressed: _dismissUpNext,
                  child: const Text('Keep watching'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _saveProgress({bool force = true}) async {
    final key = widget.watchKey, pos = _videoPos, len = _videoLen;
    if (key == null || pos == null || len == null) return;
    if (!force && DateTime.now().difference(_lastSaved) < const Duration(seconds: 30)) return;
    _lastSaved = DateTime.now();
    await PlusWatching.progress(
      key,
      episode: widget.watchEpisode,
      position: pos,
      duration: len,
    );
  }
  final _focus = FocusNode(debugLabel: 'lenny-web');
  Offset _pointer = const Offset(400, 300);
  double _step = 18;
  DateTime _lastMove = DateTime.now();
  double _progress = 0;
  bool _showBar = true;

  /// Lenny: a video has played on this page, so the button bar is hidden.
  bool _watching = false;
  Timer? _barTimer;

  /// Lenny: on a live channel the button bar shows for its first 30
  /// seconds, then goes, even while the stream keeps playing.
  bool _liveBarGone = false;

  /// Lenny: the tallest stream a live channel may pick (null: no limit),
  /// worked out before the page loads.
  int? _qualityCap;
  bool _qualityReady = false;
  Timer? _liveBarTimer;

  @override
  void initState() {
    super.initState();
    plusQuickSettingsHeld++;
    _hideBarSoon();
    // Lenny: opening a page closes the small window, and gives it the page
    // script it uses for website channels.
    PlusLiveWindow.webScript = _progressJs;
    unawaited(PlusLiveWindow.instance.close());
    if (widget.liveChannel) PlusWebScreen.liveUrl = widget.url;
    if (widget.liveChannel) {
      PlusWebQuality.cap().then((c) {
        if (mounted) setState(() {
          _qualityCap = c;
          _qualityReady = true;
        });
      });
    } else {
      _qualityReady = true;
    }
    if (widget.liveChannel) {
      // Lenny: checks what's on for catch-up, now and as programmes change.
      _startCheckTimer = Timer.periodic(const Duration(seconds: 30), (_) => _checkStart());
      Future<void>.delayed(const Duration(seconds: 8), _checkStart);
    }
    if (widget.liveChannel) {
      _liveBarTimer = Timer(const Duration(seconds: 30), () {
        if (mounted) setState(() => _liveBarGone = true);
      });
    }
    SystemUi.hold(this);
    unawaited(_loadMode());
    // Lenny: no theme music while this is showing a stream.
    if (GetIt.instance.isRegistered<ThemeMusicService>()) {
      GetIt.instance<ThemeMusicService>().holdForStream(this);
    }
    // Lenny: no screensaver while a website is open; its video can't be
    // seen from here in every player, so the whole visit counts.
    if (GetIt.instance.isRegistered<ScreensaverController>()) {
      GetIt.instance<ScreensaverController>().hold(this);
    }
  }

  @override
  void dispose() {
    if (PlusWebScreen.liveUrl == widget.url) PlusWebScreen.liveUrl = null;
    // Lenny: a website channel that was playing carries on in the small
    // window, when that's switched on.
    _startCheckTimer?.cancel();
    _startCardTimer?.cancel();
    if (widget.liveChannel && _watching && !_leavingForCatchup) {
      final url = widget.url;
      final name = widget.title;
      final agent = _desktopSite ? _desktopAgent : '';
      unawaited(PlusRecorder.instance.liveWindowOn().then((on) {
        if (on) unawaited(PlusLiveWindow.instance.showWeb(url, name, agent: agent));
      }));
    }
    plusQuickSettingsHeld--;
    PlusPhoneKeyboard.instance.webField.value = null;
    if (GetIt.instance.isRegistered<ThemeMusicService>()) {
      GetIt.instance<ThemeMusicService>().releaseStream(this);
    }
    if (GetIt.instance.isRegistered<ScreensaverController>()) {
      GetIt.instance<ScreensaverController>().release(this);
    }
    unawaited(_saveProgress());
    _upNextTimer?.cancel();
    _okTimer?.cancel();
    _upNextFocus.dispose();
    SystemUi.release(this);
    _barTimer?.cancel();
    _liveBarTimer?.cancel();
    _focus.dispose();
    super.dispose();
  }

  Widget _chip(Widget child) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.7),
      borderRadius: BorderRadius.circular(999),
    ),
    child: child,
  );

  Widget _key(Color colour, String label, {bool last = false}) => Padding(
    padding: EdgeInsets.only(right: last ? 0 : 16),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Text(label, style: const TextStyle(color: Colors.white, fontSize: 13)),
      ],
    ),
  );

  void _hideBarSoon() {
    _barTimer?.cancel();
    _barTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _showBar = false);
    });
  }

  Future<void> _scroll(double dx, double dy) async {
    // Not while a video is pinned to the screen.
    await _web?.evaluateJavascript(
      source:
          'if(window.__lennyPinned&&!window.__lennyFree&&window.__lennyRelease){window.__lennyRelease();}'
          'if(!window.__lennyPinned||window.__lennyFree){window.scrollBy($dx,$dy);}',
    );
  }

  final _webKey = GlobalKey(debugLabel: 'lenny-webview');
  int _tapId = 900000;

  /// Lenny: a real press on the screen at [local] (a point on the page as
  /// Lenny draws it), the same as a finger on a touch screen. Pages treat it
  /// as a person pressing, which checkboxes like "Verify you are human"
  /// need; you still answer them yourself.
  Future<void> _realTap(Offset local) async {
    final box = _webKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final at = box.localToGlobal(local);
    final id = ++_tapId;
    GestureBinding.instance.handlePointerEvent(
      PointerDownEvent(pointer: id, position: at, kind: PointerDeviceKind.touch),
    );
    await Future<void>.delayed(const Duration(milliseconds: 70));
    GestureBinding.instance.handlePointerEvent(
      PointerUpEvent(pointer: id, position: at, kind: PointerDeviceKind.touch),
    );
    // A press can hand the remote to the web page itself, after which Lenny
    // never hears OK held or the arrows, and the page scrolls on its own.
    // The remote is taken back straight away.
    await Future<void>.delayed(const Duration(milliseconds: 60));
    try {
      await _web?.clearFocus();
    } catch (_) {}
    _focus.requestFocus();
  }

  Future<void> _click() async {
    // A real press reaches inside other sites' frames too.
    if (_webKey.currentContext != null) {
      await _realTap(_pointer);
      return;
    }
    final size = MediaQuery.sizeOf(context);
    final x = _pointer.dx;
    final y = _pointer.dy;
    // CSS pixels can differ from Flutter's, so the page works out its own
    // scale from its width.
    await _web?.evaluateJavascript(
      source:
          '''
(function(){
  var s = window.innerWidth / ${size.width};
  var x = $x * s, y = $y * s;
  var el = document.elementFromPoint(x, y);
  if (!el) return;
  ['pointerdown','mousedown','pointerup','mouseup'].forEach(function(t){
    el.dispatchEvent(new MouseEvent(t,{bubbles:true,cancelable:true,clientX:x,clientY:y,view:window}));
  });
  if (el.focus) el.focus();
  el.click();
})();
''',
    );
  }

  Future<void> _togglePlay() async {
    await _web?.evaluateJavascript(
      source:
          "var v=document.querySelector('video'); if(v){ if(v.paused) v.play(); else v.pause(); }",
    );
  }

  /// Lenny: what's on screen now, for saving it: the page's address, its
  /// title and its poster image.
  List<String> _otherTitles = const [];

  String? _logo;

  Future<(String, String, String?)> _pageInfo() async {
    final web = _web;
    final url = (await web?.getUrl())?.toString() ?? widget.url;
    String title = widget.title;
    String? poster;
    try {
      final r = await web?.evaluateJavascript(
        source: r'''
(function(){
  function m(n){var e=document.querySelector('meta[property="'+n+'"],meta[name="'+n+'"]');return e?e.content:'';}
  var t=m('og:title')||document.title||'';
  var i=m('og:image')||m('twitter:image')||'';
  var h=document.querySelector('h1');
  // Lenny: the channel's logo on the page: a picture named, labelled or
  // titled like the channel, near the top, preferring ones called a logo.
  function key(s){return (s||'').toLowerCase().replace(/\b(watch|live|stream|online|free|hd|tv)\b/g,'').replace(/[^a-z0-9]/g,'');}
  var name=key((h&&h.innerText)||t||document.title);
  var best='',bestScore=0;
  if(name.length>=2) document.querySelectorAll('img').forEach(function(im){
    var r=im.getBoundingClientRect(); if(r.width<24||r.height<12) return;
    var file=(im.currentSrc||im.src||'').split('/').pop().split('?')[0];
    var label=key(im.alt)+' '+key(im.title)+' '+key(file)+' '+key(im.getAttribute('aria-label'));
    if(label.indexOf(name)<0 && !(name.length>3 && label.replace(/ /g,'').indexOf(name.slice(0,Math.max(3,name.length-2)))>=0)) return;
    var sc=10;
    if(/logo/i.test((im.className||'')+' '+(im.src||'')+' '+(im.alt||''))) sc+=10;
    if(/\.(png|svg|webp)/i.test(im.src||'')) sc+=3;
    if(r.top<innerHeight*1.2) sc+=4;
    if(r.width>500) sc-=8;
    if(sc>bestScore){bestScore=sc;best=im.currentSrc||im.src;}
  });
  // Lenny: the best guess at the channel's (or title's) own name, for pages
  // whose title is just the website's name ("TV · watched"). Parts naming
  // the site, or plain words like "Live TV", are skipped; then the heading,
  // the logo's label, the rest of the title, and the address's last part.
  var site=key(location.hostname.replace(/^www\./,'').split('.')[0]);
  function ok(s){var k=key(s);return k.length>=2&&(!site||(k.indexOf(site)<0&&site.indexOf(k)<0));}
  var cands=[];
  if(h&&h.innerText) cands.push(h.innerText.trim());
  var logoEl=best?document.querySelector('img[src="'+best.replace(/"/g,'\\"')+'"]'):null;
  if(logoEl&&logoEl.alt) cands.push(logoEl.alt.replace(/\blogo\b/i,'').trim());
  (t+' | '+(document.title||'')).split(/\s*[|\u00b7\u2013\u2014:]\s*|\s-\s/).forEach(function(p){if(p.trim())cands.push(p.trim());});
  var seg=location.pathname.split('/').filter(function(x){return x&&!/^\d+$/.test(x);}).pop()||'';
  seg=decodeURIComponent(seg).replace(/\.[a-z0-9]+$/i,'').replace(/[-_+]+/g,' ').trim();
  if(seg) cands.push(seg.length<=4?seg.toUpperCase():seg.replace(/\b\w/g,function(c){return c.toUpperCase();}));
  var n='';for(var ci=0;ci<cands.length;ci++){if(ok(cands[ci])&&cands[ci].length<=60){n=cands[ci];break;}}
  return JSON.stringify({t:t,i:i,d:document.title||'',h:h?h.innerText:'',l:best,n:n,site:site});
})();
''',
      );
      final data = r is String ? jsonDecode(r) : r;
      if (data is Map) {
        var t = '${data['t'] ?? ''}'.trim();
        final i = '${data['i'] ?? ''}'.trim();
        // Lenny: a title that's only the website's name gives way to the
        // page's own name (heading, logo label or address).
        final guess = '${data['n'] ?? ''}'.trim();
        final site = '${data['site'] ?? ''}';
        String k(String v) => v.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
        final siteOnly = t.isEmpty ||
            (site.isNotEmpty &&
                k(t.split(RegExp(r'\s*[|·–—:]\s*|\s-\s')).first).contains(site));
        if (guess.isNotEmpty && siteOnly) t = guess;
        if (t.isNotEmpty) title = t;
        if (i.isNotEmpty) poster = i;
        final l = '${data['l'] ?? ''}'.trim();
        _logo = l.isEmpty ? null : l;
        _otherTitles = [
          for (final k in const ['h', 'd'])
            if ('${data[k] ?? ''}'.trim() case final v when v.isNotEmpty) v,
        ];
      }
    } catch (_) {}
    // Site names tacked on the end ("Film | Site") are dropped.
    title = title.split(RegExp(r'\s[|–—-]\s')).first.trim();
    return (url, title.isEmpty ? widget.title : title, poster);
  }

  Future<void> _saveThis() async {
    final (url, title, poster) = await _pageInfo();
    if (!mounted) return;
    await plusAskToSave(
      context,
      url: url,
      title: title,
      poster: poster,
      logo: _logo,
      allowChannel: true,
      otherTitles: _otherTitles,
    );
    if (mounted) _focus.requestFocus();
  }

  Future<void> _removeThis() async {
    final (url, _, _) = await _pageInfo();
    if (!mounted) return;
    await plusAskToRemove(context, url: url);
    if (mounted) _focus.requestFocus();
  }

  // Lenny: holding OK fits the picture to the screen (or lets it go); a
  // normal press still clicks, when OK is let go.
  Timer? _okTimer;
  bool _okHeld = false;

  // ---- Lenny: watch from the start, on a website channel ------------------

  Timer? _startCheckTimer;
  Timer? _startCardTimer;
  String? _startKey;
  String? _startShownFor;
  String? _startTitle;
  List<PlusStreamingService> _startPlaces = const [];
  bool _startCard = false;
  bool _leavingForCatchup = false;

  /// Looks up the programme on now in this channel's guide, and whether it's
  /// on catch-up; a programme that's been on a while gets the card.
  void _checkStart() {
    if (!mounted || _leavingForCatchup) return;
    final now = DateTime.now();
    final on = PlusWebGuide.programmesFor(widget.url)
        .where((p) => !p.$1.isAfter(now))
        .firstOrNull;
    if (on == null) return;
    final title = on.$3;
    final key = '${widget.title}|$title';
    if (key == _startKey) return;
    _startKey = key;
    _startTitle = title;
    _startPlaces = const [];
    void got(List<PlusStreamingService> v) {
      if (!mounted || _startKey != key || v.length < _startPlaces.length) return;
      _startPlaces = v;
      if (v.isNotEmpty &&
          _startShownFor != key &&
          !_upNextShown &&
          DateTime.now().difference(on.$1) > const Duration(minutes: 2)) {
        _startShownFor = key;
        _showStartCard();
      }
    }
    PlusStartElsewhere.quick(widget.title, title).then(got);
    PlusStartElsewhere.find(widget.title, title).then(got);
  }

  void _showStartCard() {
    _startCardTimer?.cancel();
    setState(() => _startCard = true);
    _startCardTimer = Timer(const Duration(seconds: 15), _hideStartCard);
  }

  void _hideStartCard() {
    _startCardTimer?.cancel();
    if (mounted && _startCard) setState(() => _startCard = false);
  }

  /// Leaves this channel (without the small window) and opens the
  /// programme from its start.
  Future<void> _watchFromStart() async {
    final title = _startTitle;
    final places = _startPlaces;
    _hideStartCard();
    if (title == null || places.isEmpty || !mounted) return;
    _leavingForCatchup = true;
    Navigator.of(context).pop();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final c = appRouter.routerDelegate.navigatorKey.currentContext;
    if (c == null || !c.mounted) return;
    await PlusStartElsewhere.choose(c, places, title);
  }

  Widget _startCardView() => Positioned(
    right: 40,
    bottom: 40,
    child: IgnorePointer(
      child: Material(
        type: MaterialType.transparency,
        child: LennyGlassBox(
          radius: 18,
          frosted: false,
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'ON CATCH-UP',
                style: TextStyle(color: LennyGlass.softText, fontSize: 13, letterSpacing: 1.2),
              ),
              const SizedBox(height: 4),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Text(
                  _startTitle ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(
                  color: const Color(0xFF2F7DF6),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _startPlaces.length == 1
                      ? 'OK: watch from the start on ${_startPlaces.first.name}'
                      : 'OK: watch from the start',
                  style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Back: keep watching live',
                style: TextStyle(color: LennyGlass.softText, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    ),
  );


  Future<void> _toggleFit() async {
    final r = await _web?.evaluateJavascript(
      source: 'window.__lennyFitToggle ? window.__lennyFitToggle() : "none"',
    );
    PlusStartup.showNotice(
      r == 'on'
          ? 'Picture fitted to the screen. Hold OK again to undo.'
          : r == 'off'
          ? 'Picture back to normal'
          : 'No picture found on this page',
      hideAfter: const Duration(seconds: 3),
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    // Lenny: while the catch-up card shows, OK takes it, Back closes it, and
    // any other key closes it and does its usual job.
    if (_startCard) {
      final k = event.logicalKey;
      final ok = k == LogicalKeyboardKey.select ||
          k == LogicalKeyboardKey.enter ||
          k == LogicalKeyboardKey.numpadEnter ||
          k == LogicalKeyboardKey.gameButtonA;
      if (ok) {
        if (event is KeyUpEvent) unawaited(_watchFromStart());
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.goBack || k == LogicalKeyboardKey.escape) {
        if (event is KeyDownEvent) _hideStartCard();
        return KeyEventResult.handled;
      }
      if (event is KeyDownEvent) _hideStartCard();
    }
    final okKey = event.logicalKey == LogicalKeyboardKey.select ||
        event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter ||
        event.logicalKey == LogicalKeyboardKey.gameButtonA;
    if (okKey && !_upNextShown) {
      if (event is KeyDownEvent) {
        _okHeld = false;
        _okTimer?.cancel();
        _okTimer = Timer(const Duration(milliseconds: 650), () {
          _okHeld = true;
          unawaited(_toggleFit());
        });
      } else if (event is KeyUpEvent) {
        _okTimer?.cancel();
        if (!_okHeld) {
          if (_appMode) {
            unawaited(_appKey('ok'));
          } else {
            unawaited(_click());
          }
        }
      }
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    // Lenny: while Up next is showing, its buttons take the keys; Back
    // keeps watching.
    if (_upNextShown) {
      final k = event.logicalKey;
      if (k == LogicalKeyboardKey.goBack || k == LogicalKeyboardKey.escape) {
        _dismissUpNext();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (plusIsGreenKey(event)) {
      unawaited(_saveThis());
      return KeyEventResult.handled;
    }
    if (plusIsRedKey(event)) {
      unawaited(_removeThis());
      return KeyEventResult.handled;
    }
    final key = event.logicalKey;
    // Lenny: Menu opens quick settings, except while a video plays.
    if (key == LogicalKeyboardKey.contextMenu) {
      if (!_watching && event is KeyDownEvent) {
        unawaited(plusMenuQuickSettings(context));
      }
      return KeyEventResult.handled;
    }
    // Lenny: blue opens split screen with an HDMI input beside the website.
    if (key == LogicalKeyboardKey.colorF3Blue) {
      unawaited(showPlusSplitScreenMenu(context));
      return KeyEventResult.handled;
    }
    // Lenny: yellow switches between moving like an app and the cursor.
    if (key == LogicalKeyboardKey.colorF2Yellow ||
        key == LogicalKeyboardKey.f3 ||
        event.physicalKey == PhysicalKeyboardKey.f3) {
      if (event is KeyDownEvent) unawaited(_toggleMode());
      return KeyEventResult.handled;
    }
    if (_appMode) {
      final dir = switch (key) {
        LogicalKeyboardKey.arrowLeft => 'left',
        LogicalKeyboardKey.arrowRight => 'right',
        LogicalKeyboardKey.arrowUp => 'up',
        LogicalKeyboardKey.arrowDown => 'down',
        _ => null,
      };
      final isOk = key == LogicalKeyboardKey.select ||
          key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter ||
          key == LogicalKeyboardKey.gameButtonA;
      if (isOk) {
        if (event is KeyDownEvent) unawaited(_appKey('ok'));
        return KeyEventResult.handled;
      }
      if (dir != null) {
        unawaited(_appKey(dir));
        return KeyEventResult.handled;
      }
    }
    final size = MediaQuery.sizeOf(context);
    // Held arrows speed up, so crossing the screen doesn't take forever.
    final now = DateTime.now();
    _step = now.difference(_lastMove).inMilliseconds < 150
        ? (_step * 1.25).clamp(18.0, 90.0)
        : 18.0;
    _lastMove = now;
    var dx = 0.0;
    var dy = 0.0;
    if (key == LogicalKeyboardKey.arrowLeft) dx = -_step;
    if (key == LogicalKeyboardKey.arrowRight) dx = _step;
    if (key == LogicalKeyboardKey.arrowUp) dy = -_step;
    if (key == LogicalKeyboardKey.arrowDown) dy = _step;
    if (dx != 0 || dy != 0) {
      final next = _pointer + Offset(dx, dy);
      // At an edge the page scrolls instead.
      if (next.dy < 40 && dy < 0) unawaited(_scroll(0, -220));
      if (next.dy > size.height - 40 && dy > 0) unawaited(_scroll(0, 220));
      if (next.dx < 20 && dx < 0) unawaited(_scroll(-220, 0));
      if (next.dx > size.width - 20 && dx > 0) unawaited(_scroll(220, 0));
      setState(() {
        _pointer = Offset(
          next.dx.clamp(8.0, size.width - 8),
          next.dy.clamp(8.0, size.height - 8),
        );
        _showBar = true;
      });
      _hideBarSoon();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.gameButtonA) {
      unawaited(_click());
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.mediaPlay ||
        key == LogicalKeyboardKey.mediaPause) {
      unawaited(_togglePlay());
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.channelUp ||
        key == LogicalKeyboardKey.pageUp) {
      unawaited(_web?.evaluateJavascript(source: 'window.__lennyFree=true;'));
      unawaited(_scroll(0, -size.height * 0.8));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.channelDown ||
        key == LogicalKeyboardKey.pageDown) {
      unawaited(_web?.evaluateJavascript(source: 'window.__lennyFree=true;'));
      unawaited(_scroll(0, size.height * 0.8));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<bool> _back() async {
    final web = _web;
    if (web != null && await web.canGoBack()) {
      await web.goBack();
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await _back();
        if (leave && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _onKey,
          // Lenny: if the web page itself grabs the remote (after a press on
          // its player), take it back, unless a Lenny box is open on top.
          onFocusChange: (has) {
            if (has) return;
            Future<void>.delayed(const Duration(milliseconds: 250), () async {
              if (!mounted || _focus.hasFocus || _upNextShown) return;
              if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
              try {
                await _web?.clearFocus();
              } catch (_) {}
              if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) _focus.requestFocus();
            });
          },
          child: Stack(
            children: [
              Positioned.fill(
                child: !_qualityReady
                    ? const SizedBox.shrink()
                    : InAppWebView(
                  key: _webKey,
                  initialUrlRequest: URLRequest(url: WebUri(widget.url)),
                  initialSettings: InAppWebViewSettings(
                    iframeAllowFullscreen: true,
                    javaScriptEnabled: true,
                    mediaPlaybackRequiresUserGesture: false,
                    allowsInlineMediaPlayback: true,
                    supportMultipleWindows: false,
                    javaScriptCanOpenWindowsAutomatically: false,
                    useWideViewPort: true,
                    loadWithOverviewMode: true,
                    builtInZoomControls: false,
                    useShouldOverrideUrlLoading: true,
                    // Lenny: live channels draw their video straight to the
                    // screen, which is smoother on a TV than the default.
                    useHybridComposition: !widget.liveChannel,
                    // Lenny: CBS shows its own player to a desktop browser;
                    // on a TV or phone it tries to push its app instead.
                    userAgent: _desktopSite ? _desktopAgent : '',
                  ),
                  // Lenny: links that try to open an app ("smart.link",
                  // cbs://, intent://) are turned back into the web page.
                  shouldOverrideUrlLoading: (controller, action) async {
                    final uri = action.request.url;
                    // Only the page itself; players and adverts inside it
                    // are left alone.
                    if (uri == null || action.isForMainFrame == false) {
                      return NavigationActionPolicy.ALLOW;
                    }
                    final web = _webVersionOf(uri);
                    if (web == null) return NavigationActionPolicy.ALLOW;
                    if (web.isEmpty) return NavigationActionPolicy.CANCEL;
                    await controller.loadUrl(
                      urlRequest: URLRequest(url: WebUri(web)),
                    );
                    return NavigationActionPolicy.CANCEL;
                  },
                  // Let protected video (DRM) play.
                  onPermissionRequest: (controller, request) async =>
                      PermissionResponse(
                        resources: request.resources,
                        action: PermissionResponseAction.GRANT,
                      ),
                  initialUserScripts: UnmodifiableListView([
                    // Lenny: a smaller stream when the quality setting (or
                    // split screen) asks for one.
                    if (widget.liveChannel && _qualityCap != null)
                      UserScript(
                        source: PlusWebQuality.script(_qualityCap!),
                        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
                        forMainFrameOnly: false,
                      ),
                    // Lenny: a live channel, so its stream gets its sound on.
                    if (widget.liveChannel)
                      UserScript(
                        source: 'window.__lennyLive = true;',
                        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
                        forMainFrameOnly: false,
                      ),
                    UserScript(
                      source: _typingJs,
                      injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END,
                      forMainFrameOnly: true,
                    ),
                    UserScript(
                      source: _progressJs,
                      injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
                      forMainFrameOnly: false,
                    ),
                  ]),
                  onWebViewCreated: (c) {
                    _web = c;
                    c.addJavaScriptHandler(handlerName: 'lennyInput', callback: _onWebInput);
                    c.addJavaScriptHandler(
                      handlerName: 'lennyVideo',
                      callback: (args) {
                        if (args.length >= 2 && args[0] is num && args[1] is num) {
                          _videoPos = (args[0] as num).toInt();
                          _videoLen = (args[1] as num).toInt();
                          // Lenny: once something plays, the button bar
                          // makes way for it.
                          if (args.length >= 3 && args[2] == true && !_watching && mounted) {
                            setState(() => _watching = true);
                          }
                          unawaited(_saveProgress(force: false));
                          _checkUpNext();
                        }
                        return null;
                      },
                    );
                  },
                  // Lenny: a new page brings the button bar back.
                  // Lenny: a new page clears the type-from-phone code.
                  onLoadStart: (_, _) {
                    PlusPhoneKeyboard.instance.webField.value = null;
                  },
                  onUpdateVisitedHistory: (_, _, _) {
                    if (_watching && mounted) setState(() => _watching = false);
                  },
                  onLoadStop: (_, _) {
                    unawaited(_lennyFindEpisode());
                    unawaited(_lennyKeepLogo());
                  },
                  onProgressChanged: (_, p) {
                    if (mounted) setState(() => _progress = p / 100);
                  },
                  // Pop-ups and new windows stay inside, or are dropped.
                  onCreateWindow: (controller, action) async {
                    final url = action.request.url;
                    if (url != null) {
                      await controller.loadUrl(
                        urlRequest: URLRequest(url: url),
                      );
                    }
                    return false;
                  },
                ),
              ),
              // The pointer, in cursor mode.
              if (!_appMode)
              Positioned(
                left: _pointer.dx - 4,
                top: _pointer.dy - 4,
                child: const IgnorePointer(
                  child: Icon(
                    Icons.navigation_rounded,
                    size: 34,
                    color: Color(0xFFA06CF0),
                    shadows: [Shadow(color: Colors.black, blurRadius: 6)],
                  ),
                ),
              ),
              if (_progress > 0 && _progress < 1)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: LinearProgressIndicator(
                    value: _progress,
                    minHeight: 3,
                    color: const Color(0xFFA06CF0),
                    backgroundColor: Colors.transparent,
                  ),
                ),
              // Lenny: what each coloured button does, at the top of every
              // page until something plays.
              Positioned(
                top: 16,
                left: 24,
                right: 24,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _watching || _liveBarGone ? 0 : 1,
                    duration: const Duration(milliseconds: 250),
                    child: Row(
                      children: [
                        Flexible(
                          child: _chip(
                            Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontSize: 13),
                            ),
                          ),
                        ),
                        if (defaultTargetPlatform != TargetPlatform.iOS) ...[
                          const SizedBox(width: 12),
                          _chip(
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _key(const Color(0xFFE5383B), 'Remove'),
                                _key(const Color(0xFF2BB673), 'Save to Lenny'),
                                _key(
                                  const Color(0xFFF4C430),
                                  _appMode ? 'Cursor' : 'Remote control',
                                ),
                                _key(
                                  const Color(0xFF2F7BFF),
                                  PlusSplitScreen.instance.active ? 'Split screen on' : 'Split screen',
                                  last: true,
                                ),
                              ],
                            ),
                          ),
                        ],
                        const Spacer(),
                        if (widget.showVpnChip) const PlusVpnChip(),
                      ],
                    ),
                  ),
                ),
              ),
              // Lenny: scan to type from your phone, while a text box on the
              // page has focus.
              Positioned(
                right: 24,
                bottom: 24,
                child: ValueListenableBuilder<PlusWebField?>(
                  valueListenable: PlusPhoneKeyboard.instance.webField,
                  builder: (context, field, _) => field == null
                      ? const SizedBox.shrink()
                      : const IgnorePointer(child: PlusPhoneKeyboardCard()),
                ),
              ),
              // Lenny: Up next, over the page near the end of an episode.
              if (_upNextShown) _upNextCard(),
              if (_startCard && !_upNextShown) _startCardView(),
            ],
          ),
        ),
      ),
    );
  }
}
