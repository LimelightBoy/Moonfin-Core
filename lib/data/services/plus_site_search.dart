import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'plus_websites.dart';

/// Lenny: searches the websites you added (Settings > Lenny > Websites) for a
/// programme, quietly in a hidden browser, and hands back the page of each
/// site that has it. Used for Watch from the start.
class PlusSiteSearch {
  PlusSiteSearch._();

  // A per-device cache ('plus_outside_' is never backed up or shared): each
  // site's search address, worked out once from its own search box.
  static const _templateKey = 'plus_outside_site_search';

  static Future<void> _queue = Future<void>.value();
  static int _asked = 0;

  /// The sites that have [title], each with the page to open. Null when
  /// the search was skipped because newer ones were waiting (try again
  /// later); empty when no site has it.
  static Future<List<(PlusWebsite, String)>?> find(String title) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return Future.value(const []);
    }
    final mine = ++_asked;
    final done = Completer<List<(PlusWebsite, String)>?>();
    _queue = _queue.then((_) async {
      // Scrolling the guide asks about many programmes: only the latest
      // couple are searched.
      if (mine < _asked - 1) {
        done.complete(null);
        return;
      }
      try {
        done.complete(await _find(title));
      } catch (_) {
        done.complete(const []);
      }
    });
    return done.future;
  }

  static Future<List<(PlusWebsite, String)>> _find(String title) async {
    final sites = await PlusWebsites.load();
    if (sites.isEmpty || title.trim().isEmpty) return const [];
    final out = <(PlusWebsite, String)>[];
    for (final site in sites.take(6)) {
      final template = await _template(site);
      if (template == null || template.isEmpty) continue;
      final url = template.replaceAll('{q}', Uri.encodeQueryComponent(title));
      final link = await _run(url, _matchJs(title), polls: 6);
      if (link != null && link.startsWith('http')) out.add((site, link));
    }
    return out;
  }

  /// The site's search address with {q} for the words, found from a search
  /// box on its home page. Kept a week; a site with none is tried again in
  /// two days.
  static Future<String?> _template(PlusWebsite site) async {
    final p = await SharedPreferences.getInstance();
    Map<String, dynamic> all;
    try {
      all = (jsonDecode(p.getString(_templateKey) ?? '{}') as Map).cast<String, dynamic>();
    } catch (_) {
      all = {};
    }
    final had = all[site.url];
    if (had is Map) {
      final t = '${had['t'] ?? ''}';
      final at = DateTime.fromMillisecondsSinceEpoch((had['at'] as num?)?.toInt() ?? 0);
      final keep = t.isEmpty ? const Duration(days: 2) : const Duration(days: 7);
      if (DateTime.now().difference(at) < keep) return t;
    }
    final found = await _run(site.url, _searchBoxJs, polls: 4) ?? '';
    all[site.url] = {'t': found, 'at': DateTime.now().millisecondsSinceEpoch};
    await p.setString(_templateKey, jsonEncode(all));
    return found;
  }

  static const _searchBoxJs = r'''
(function(){
  var names = ['q','s','query','search','keyword','keywords','term','searchterm','k','search_query'];
  var ins = [].slice.call(document.querySelectorAll('input'));
  for (var i = 0; i < ins.length; i++) {
    var el = ins[i], t = (el.type || '').toLowerCase(), n = el.name || '';
    if (!n || !(t === 'search' || names.indexOf(n.toLowerCase()) >= 0)) continue;
    var f = el.form;
    if (f && (f.getAttribute('method') || 'get').toLowerCase() !== 'get') continue;
    var a = f && f.getAttribute('action') ? new URL(f.getAttribute('action'), location.href).href
                                         : location.origin + '/';
    return a + (a.indexOf('?') >= 0 ? '&' : '?') + encodeURIComponent(n) + '={q}';
  }
  return '';
})()
''';

  /// A link on the results page named after the programme (not the search
  /// itself), or '' while there's none yet.
  static String _matchJs(String title) {
    final want = title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final q = Uri.encodeQueryComponent(title);
    return '''
(function(){
  function n(t){ return (t || '').toLowerCase().replace(/[^a-z0-9]/g, ''); }
  var want = ${jsonEncode(want)}, q = ${jsonEncode(q)};
  if (!want) return '';
  var as = document.querySelectorAll('a[href]');
  for (var i = 0; i < as.length; i++) {
    var a = as[i], img = a.querySelector('img');
    var tx = n(a.innerText || a.getAttribute('title') || a.getAttribute('aria-label') || (img && img.alt));
    if (!tx || tx.indexOf(want) < 0 || tx.length > want.length * 3 + 20) continue;
    var h = a.href || '';
    if (!h || h.indexOf(q) >= 0 || /[?&](q|s|query|search)=/i.test(h)) continue;
    return h;
  }
  return '';
})()
''';
  }

  /// Opens [url] in a hidden browser and asks [js] a few times as the page
  /// fills in; the first answer that isn't blank, or null.
  static Future<String?> _run(String url, String js, {required int polls}) async {
    final done = Completer<String?>();
    final view = HeadlessInAppWebView(
      initialUrlRequest: URLRequest(url: WebUri(url)),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        mediaPlaybackRequiresUserGesture: true,
        blockNetworkImage: true,
      ),
      onLoadStop: (c, _) async {
        for (var i = 0; i < polls && !done.isCompleted; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 900));
          try {
            final r = await c.evaluateJavascript(source: js);
            if (r is String && r.isNotEmpty) {
              if (!done.isCompleted) done.complete(r);
              return;
            }
          } catch (_) {}
        }
        if (!done.isCompleted) done.complete(null);
      },
    );
    try {
      await view.run();
      return await done.future.timeout(const Duration(seconds: 15), onTimeout: () => null);
    } catch (_) {
      return null;
    } finally {
      try {
        await view.dispose();
      } catch (_) {}
    }
  }
}
