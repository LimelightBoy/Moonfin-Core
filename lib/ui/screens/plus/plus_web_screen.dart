import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../../util/system_ui.dart';
import '../../widgets/plus_vpn_chip.dart';
import '../../widgets/plus/plus_save_dialogs.dart';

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
  });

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

class _PlusWebScreenState extends State<PlusWebScreen> {
  bool _lennyEpisodeTried = false;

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
  final _focus = FocusNode(debugLabel: 'lenny-web');
  Offset _pointer = const Offset(400, 300);
  double _step = 18;
  DateTime _lastMove = DateTime.now();
  double _progress = 0;
  bool _showBar = true;
  Timer? _barTimer;

  @override
  void initState() {
    super.initState();
    _hideBarSoon();
    SystemUi.hold(this);
  }

  @override
  void dispose() {
    SystemUi.release(this);
    _barTimer?.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _hideBarSoon() {
    _barTimer?.cancel();
    _barTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _showBar = false);
    });
  }

  Future<void> _scroll(double dx, double dy) async {
    await _web?.evaluateJavascript(source: 'window.scrollBy($dx,$dy);');
  }

  Future<void> _click() async {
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

  Future<(String, String, String?)> _pageInfo() async {
    final web = _web;
    final url = (await web?.getUrl())?.toString() ?? widget.url;
    String title = widget.title;
    String? poster;
    try {
      final r = await web?.evaluateJavascript(
        source: '''
(function(){
  function m(n){var e=document.querySelector('meta[property="'+n+'"],meta[name="'+n+'"]');return e?e.content:'';}
  var t=m('og:title')||document.title||'';
  var i=m('og:image')||m('twitter:image')||'';
  var h=document.querySelector('h1');
  return JSON.stringify({t:t,i:i,d:document.title||'',h:h?h.innerText:''});
})();
''',
      );
      final data = r is String ? jsonDecode(r) : r;
      if (data is Map) {
        final t = '${data['t'] ?? ''}'.trim();
        final i = '${data['i'] ?? ''}'.trim();
        if (t.isNotEmpty) title = t;
        if (i.isNotEmpty) poster = i;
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

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (plusIsGreenKey(event)) {
      unawaited(_saveThis());
      return KeyEventResult.handled;
    }
    if (plusIsRedKey(event)) {
      unawaited(_removeThis());
      return KeyEventResult.handled;
    }
    final key = event.logicalKey;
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
      unawaited(_scroll(0, -size.height * 0.8));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.channelDown ||
        key == LogicalKeyboardKey.pageDown) {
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
          child: Stack(
            children: [
              Positioned.fill(
                child: InAppWebView(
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
                  onWebViewCreated: (c) => _web = c,
                  onLoadStop: (_, _) => unawaited(_lennyFindEpisode()),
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
              // The pointer.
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
              Positioned(
                top: 16,
                left: 24,
                right: 24,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _showBar ? 1 : 0,
                    duration: const Duration(milliseconds: 250),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${widget.title}  ·  Arrows move, OK clicks, '
                            'Channel up/down scrolls, Back goes back  ·  '
                            'Green saves to Lenny, Red removes',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (widget.showVpnChip) const PlusVpnChip(),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
