import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:playback_core/playback_core.dart';
import 'package:server_core/server_core.dart';
import 'package:server_plex/server_plex.dart';

import '../../ui/navigation/app_router.dart';
import '../../ui/navigation/destinations.dart';
import '../../ui/screens/plus/plus_saved_details_screen.dart';
import '../../ui/screens/plus/plus_web_screen.dart';
import 'media_server_client_factory.dart';
import 'plus_companion_page.dart';
import 'plus_plex.dart';
import 'plus_recorder.dart';
import 'plus_saved.dart';
import 'plus_start_elsewhere.dart';
import 'plus_streaming.dart';
import 'plus_tmdb.dart';
import 'plus_tv_search.dart';
import '../models/aggregated_item.dart';
import '../viewmodels/search_view_model.dart';
import 'plus_vpn.dart';
import 'plus_web_guide.dart';

/// Lenny: the phone companion. A page the TV serves on the home network
/// (under the phone keyboard's address) for browsing the library and live
/// TV and sending things to the TV, plus a remote. Pictures come through
/// the TV, so the Plex sign-in never leaves it.
class PlusCompanion {
  PlusCompanion._();

  static const _platform = MethodChannel('org.moonfin.androidtv/platform');

  /// Set by the live TV player while it is open: the channel and programme
  /// on screen.
  static ({String id, String name, String? programme, DateTime? start, DateTime? end})?
  Function()? liveNow;

  /// Set by the live TV player while it is open: change to a channel in its
  /// list. False when the channel isn't in it.
  static Future<bool> Function(String channelId)? liveSwitch;

  /// Set by the live TV player while it is open.
  static Future<void> Function()? liveFromStart;

  static MediaServerClient? get _client => GetIt.instance.isRegistered<MediaServerClient>()
      ? GetIt.instance<MediaServerClient>()
      : null;

  /// Handles `<token>/c...`; [rest] is the part after `/c`.
  static Future<void> handle(HttpRequest request, String rest, String keyboardUrl) async {
    final r = request.response;
    if (rest.isEmpty) {
      r
        ..statusCode = HttpStatus.found
        ..headers.set(HttpHeaders.locationHeader, '${request.uri.path}/');
      return;
    }
    if (rest == '/' || rest == '/index.html') {
      r.headers.contentType = ContentType.html;
      r.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      r.write(plusCompanionPage(keyboardUrl));
      return;
    }
    if (rest == '/manifest.json') {
      r.headers.contentType = ContentType.json;
      r.write(jsonEncode({
        'name': 'Lenny',
        'short_name': 'Lenny',
        'display': 'standalone',
        'background_color': '#0E0B16',
        'theme_color': '#0E0B16',
        'start_url': '.',
      }));
      return;
    }
    if (rest == '/img') {
      await _image(request);
      return;
    }
    Object? out;
    final q = request.uri.queryParameters;
    Map<String, dynamic> body = const {};
    if (request.method == 'POST') {
      final text = await utf8.decodeStream(request).timeout(const Duration(seconds: 5));
      if (text.length > 4000) {
        r.statusCode = HttpStatus.requestEntityTooLarge;
        return;
      }
      final decoded = text.isEmpty ? null : jsonDecode(text);
      if (decoded is Map<String, dynamic>) body = decoded;
    }
    switch (rest) {
      case '/api/home':
        out = await _home();
      case '/api/library':
        out = await _library(q['type'] == 'show' ? 'Series' : 'Movie', int.tryParse(q['start'] ?? '') ?? 0);
      case '/api/search':
        out = await _search(q['q'] ?? '');
      case '/api/search/more':
        out = await _searchMore(q['q'] ?? '');
      case '/api/openservice':
        out = await _openService(body);
      case '/api/svcshow':
        out = await _serviceShow(q);
      case '/api/watchsaved':
        out = await _watchSaved(body);
      case '/api/chinfo':
        out = await _channelInfo(q['id'] ?? '', q['url']);
      case '/api/watchservice':
        out = await _watchService(body);
      case '/api/remind':
        out = await _remind(body);
      case '/api/show':
        final id = q['id'] ?? '';
        out = id.startsWith(_savedPrefix)
            ? await _savedShow(id, season: q['season'])
            : await _show(id, q['season']);
      case '/api/live':
        out = await _live(q['f'] ?? 'fav', q['q'] ?? '');
      case '/api/now':
        out = _now();
      case '/api/play':
        out = await _play('${body['id'] ?? ''}');
      case '/api/channel':
        out = await _channel('${body['id'] ?? ''}', body['url'] as String?, '${body['name'] ?? ''}');
      case '/api/record':
        out = await _record(body);
      case '/api/fromstart':
        final f = liveFromStart;
        if (f != null) unawaited(f());
        out = {'ok': f != null, 'message': f == null ? 'Live TV isn\'t playing on the TV.' : null};
      case '/api/hide':
        out = await _hide('${body['id'] ?? ''}', '${body['name'] ?? ''}');
      case '/api/vpn':
        final c = PlusVpn.instance.connection.value;
        out = {
          'on': c?.vpn == true,
          'country': c?.country ?? c?.countryCode,
          'flag': c?.countryCode == null ? '' : c!.flag,
        };
      case '/api/vpn/open':
        out = {'ok': await PlusVpn.instance.openExpressVpn()};
      case '/api/key':
        out = await _key('${body['k'] ?? ''}');
      default:
        r.statusCode = HttpStatus.notFound;
        return;
    }
    r.headers.contentType = ContentType.json;
    r.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    r.write(jsonEncode(out));
  }

  // ---- Library ------------------------------------------------------------

  static List<Map<String, dynamic>> _items(Object? res) {
    final list = res is Map ? res['Items'] : res;
    if (list is! List) return const [];
    return [for (final i in list) if (i is Map<String, dynamic>) i];
  }

  static int? _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

  static Map<String, dynamic> _card(Map<String, dynamic> m) {
    final id = '${m['Id']}';
    final type = '${m['Type'] ?? ''}';
    final ud = m['UserData'] is Map ? m['UserData'] as Map : const {};
    final runtime = _int(m['RunTimeTicks']) ?? 0;
    final pos = _int(ud['PlaybackPositionTicks']) ?? 0;
    final pct = (ud['PlayedPercentage'] as num?)?.toDouble() ??
        (runtime > 0 ? pos * 100 / runtime : 0);
    final played = ud['Played'] == true;
    final s = _int(m['ParentIndexNumber']);
    final e = _int(m['IndexNumber']);
    final seriesId = m['SeriesId']?.toString();
    final mins = runtime > 0 ? (runtime / 600000000).round() : null;
    final left = runtime > 0 && pos > 0 ? ((runtime - pos) / 600000000).round() : null;
    final isEp = type == 'Episode';
    return {
      'id': id,
      'type': type,
      'name': '${m['Name'] ?? ''}',
      'series': m['SeriesName'],
      'seriesId': seriesId,
      'se': isEp && s != null && e != null ? 'S$s · E$e' : null,
      'ep': e,
      'year': _int(m['ProductionYear']),
      'overview': m['Overview'],
      'mins': mins,
      'left': left,
      'pct': played ? 100 : pct.clamp(0, 100).round(),
      'played': played,
      'rating': m['OfficialRating'],
      'genres': m['Genres'] is List ? (m['Genres'] as List).take(2).join(', ') : null,
      'poster': 'img?id=${Uri.encodeQueryComponent(isEp && seriesId != null ? seriesId : id)}&k=p&w=240',
      'wide': isEp
          ? 'img?id=${Uri.encodeQueryComponent(id)}&k=p&w=480'
          : 'img?id=${Uri.encodeQueryComponent(id)}&k=b&w=480',
      'backdrop': 'img?id=${Uri.encodeQueryComponent(isEp && seriesId != null ? seriesId : id)}&k=b&w=800',
    };
  }

  // ---- Lenny: films and shows saved from streaming services and websites ----

  static const _savedPrefix = 'saved:';

  static Map<String, dynamic> _savedCard(PlusSavedTitle t) {
    String? web(String? u) => u != null && u.startsWith('https://') ? u : null;
    final poster = web(t.poster);
    final wide = web(t.art) ?? poster;
    return {
      'id': '$_savedPrefix${t.url}',
      'type': 'Saved',
      'show': t.kind == PlusSavedKind.show,
      'name': t.title,
      'year': t.year,
      'service': t.service ?? 'Website',
      'pct': 0,
      'poster': poster,
      'wide': wide,
      'backdrop': wide,
    };
  }

  /// Saved films or shows ([kind]), newest first, matching [query] if given.
  static Future<List<Map<String, dynamic>>> _saved(
    List<PlusSavedKind> kinds, {
    String query = '',
  }) async {
    try {
      final q = query.trim().toLowerCase();
      final list = [
        for (final k in kinds) ...await PlusSaved.ofKind(k),
      ]
        ..removeWhere((t) => q.isNotEmpty && !t.title.toLowerCase().contains(q))
        ..sort((a, b) => (b.savedAt ?? DateTime(2000)).compareTo(a.savedAt ?? DateTime(2000)));
      return [for (final t in list) _savedCard(t)];
    } catch (_) {
      return const [];
    }
  }

  static Future<Map<String, dynamic>> _savedShow(String id, {String? season}) async {
    final t = await PlusSaved.find(id.substring(_savedPrefix.length)).catchError((_) => null);
    if (t == null) return {'error': 'Not found'};
    // Lenny: the same details as anything else, found on TMDB by its name.
    final isShow = t.kind == PlusSavedKind.show;
    try {
      final found = await PlusTmdb.instance.searchMulti(t.title);
      final want = isShow ? 'tv' : 'movie';
      int? tmdbId;
      for (final r in (found?['results'] as List? ?? const [])) {
        if (r is! Map || r['media_type'] != want) continue;
        final date = '${r[isShow ? 'first_air_date' : 'release_date'] ?? ''}';
        if (t.year != null && date.length >= 4 && date.substring(0, 4) != '${t.year}') continue;
        tmdbId = _int(r['id']);
        break;
      }
      if (tmdbId != null) {
        final d = await _tmdbDetails(
          tmdbId,
          isShow: isShow,
          service: t.service,
          label: t.service,
          season: season,
          savedUrl: t.url,
        );
        if (d['show'] is Map) {
          (d['show'] as Map)['id'] = id;
          return d;
        }
      }
    } catch (_) {}
    return {'show': _savedCard(t)};
  }

  /// Opens a saved title's Lenny page on the TV, where it plays from.
  static Future<Map<String, dynamic>> _openSaved(String id) async {
    final url = id.substring(_savedPrefix.length);
    appRouter.go(Destinations.home);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final context = appRouter.routerDelegate.navigatorKey.currentContext;
    if (context == null || !context.mounted) return {'ok': false};
    unawaited(PlusSavedDetailsScreen.open(context, url));
    return {'ok': true};
  }

  static Future<Map<String, dynamic>> _home() async {
    final c = _client;
    if (c == null) return {'error': 'Lenny isn\'t signed in to your server.'};
    final api = c.itemsApi;
    Future<List<Map<String, dynamic>>> safe(Future<Object?> f) async {
      try {
        return _items(await f.timeout(const Duration(seconds: 15)));
      } catch (_) {
        return const [];
      }
    }

    final results = await Future.wait([
      safe(api.getResumeItems(limit: 12, includeItemTypes: const ['Movie', 'Episode'])),
      safe(api.getNextUp(limit: 12)),
      safe(api.getLatestItems(limit: 16, includeItemTypes: const ['Movie'])),
      safe(api.getLatestItems(limit: 16, includeItemTypes: const ['Series'])),
    ]);
    final seen = <String>{};
    final cont = [
      for (final m in [...results[0], ...results[1]])
        if (seen.add('${m['SeriesId'] ?? m['Id']}')) _card(m),
    ];
    return {
      'continue': cont.take(14).toList(),
      'films': [for (final m in results[2]) _card(m)],
      'shows': [for (final m in results[3]) _card(m)],
      'live': (await _live('fav', '', limit: 4))['channels'],
      'saved': (await _saved(const [PlusSavedKind.show, PlusSavedKind.film])).take(20).toList(),
    };
  }

  static Future<Map<String, dynamic>> _library(String type, int start) async {
    final c = _client;
    if (c == null) return {'items': []};
    try {
      final res = await c.itemsApi
          .getItems(
            includeItemTypes: [type],
            recursive: true,
            sortBy: 'SortName',
            sortOrder: 'Ascending',
            startIndex: start,
            limit: 60,
            enableUserData: true,
          )
          .timeout(const Duration(seconds: 20));
      final items = _items(res);
      final saved = start == 0
          ? await _saved([type == 'Series' ? PlusSavedKind.show : PlusSavedKind.film])
          : const <Map<String, dynamic>>[];
      return {
        'items': [...saved, for (final m in items) _card(m)],
        'more': items.length >= 60,
      };
    } catch (_) {
      return {'items': [], 'error': 'Your server didn\'t answer.'};
    }
  }

  static Future<Map<String, dynamic>> _search(String query) async {
    final q = query.trim();
    if (q.length < 2) return {'items': [], 'channels': []};
    final c = _client;
    var items = <Map<String, dynamic>>[];
    if (c != null) {
      try {
        items = [
          for (final m in _items(await c.itemsApi
              .getItems(
                searchTerm: q,
                includeItemTypes: const ['Movie', 'Series'],
                recursive: true,
                limit: 30,
                enableUserData: true,
              )
              .timeout(const Duration(seconds: 15))))
            _card(m),
        ];
      } catch (_) {}
    }
    var episodes = <Map<String, dynamic>>[];
    if (c != null) {
      try {
        episodes = [
          for (final m in _items(await c.itemsApi
              .getItems(
                searchTerm: q,
                includeItemTypes: const ['Episode'],
                recursive: true,
                limit: 20,
                enableUserData: true,
              )
              .timeout(const Duration(seconds: 15))))
            _card(m),
        ];
      } catch (_) {}
    }
    final saved = await _saved(const [PlusSavedKind.show, PlusSavedKind.film], query: q);
    final live = await _live('all', q, limit: 20);
    return {
      'items': [...saved, ...items],
      'episodes': episodes,
      'channels': live['channels'],
    };
  }

  /// Lenny: the slower half of search, like the TV's: what's on your
  /// streaming services, and programmes coming up on Live TV.
  static Future<Map<String, dynamic>> _searchMore(String query) async {
    final q = query.trim();
    if (q.length < 2) return {'services': [], 'programmes': []};
    final results = await Future.wait<Object>([
      SearchViewModel.lennyServiceSearch(q)
          .timeout(const Duration(seconds: 20), onTimeout: () => const <AggregatedItem>[])
          .catchError((Object _) => const <AggregatedItem>[]),
      PlusTvSearch.search(q)
          .then<Object>((r) => r.programmes)
          .catchError((Object _) => const <PlusTvHit>[]),
    ]);
    final services = [
      for (final it in results[0] as List<AggregatedItem>)
        {
          'id': it.id,
          'type': 'Service',
          'name': '${it.rawData['Name'] ?? ''}',
          'show': it.rawData['Type'] == 'Series',
          'service': it.rawData['PlusStreamingService'],
          'sub': it.rawData['Subtitle'],
          'poster': (it.rawData['PosterPath'] as String?)?.isEmpty ?? true
              ? null
              : it.rawData['PosterPath'],
          'pct': 0,
        },
    ];
    final programmes = [
      for (final h in (results[1] as List<PlusTvHit>).take(20))
        {
          'name': h.title,
          'id': h.channelId,
          'url': h.webUrl,
          'channel': h.channelName,
          'logo': h.logo,
          'start': h.start?.millisecondsSinceEpoch,
          'end': h.end?.millisecondsSinceEpoch,
          'onNow': h.onNow,
        },
    ];
    return {'services': services, 'programmes': programmes};
  }

  /// A streaming title's details for the phone, from TMDB: the same facts
  /// the TV's details page shows, with a show's seasons and episodes.
  static Future<Map<String, dynamic>> _serviceShow(Map<String, String> q) async {
    final id = int.tryParse((q['id'] ?? '').replaceFirst('svc:', ''));
    if (id == null) return {'error': 'Not found'};
    return _tmdbDetails(
      id,
      isShow: q['show'] == '1',
      service: q['service'],
      label: q['label'],
      season: q['season'],
    );
  }

  static Future<Map<String, dynamic>> _tmdbDetails(
    int id, {
    required bool isShow,
    String? service,
    String? label,
    String? season,
    String? savedUrl,
  }) async {
    final tmdb = PlusTmdb.instance;
    final d = await tmdb.fullDetails(id, show: isShow).catchError((Object _) => null);
    if (d == null) return {'error': "Couldn't load the details."};
    String? pic(Object? path, String size) =>
        path is String && path.isNotEmpty ? '${PlusTmdb.imageBase}$size$path' : null;
    final date = '${d[isShow ? 'first_air_date' : 'release_date'] ?? ''}';
    final runtime = isShow
        ? ((d['episode_run_time'] as List?)?.whereType<num>().firstOrNull)?.toInt()
        : _int(d['runtime']);
    final vote = d['vote_average'];
    final show = <String, dynamic>{
      'id': 'svc:$id',
      'type': 'Service',
      'show': isShow,
      'name': '${d[isShow ? 'name' : 'title'] ?? ''}',
      'year': date.length >= 4 ? date.substring(0, 4) : null,
      'overview': d['overview'],
      'backdrop': pic(d['backdrop_path'], 'w780') ?? pic(d['poster_path'], 'w500'),
      'poster': pic(d['poster_path'], 'w342'),
      'genres': ((d['genres'] as List?) ?? const [])
          .whereType<Map>()
          .take(2)
          .map((g) => g['name'])
          .join(', '),
      'rating': vote is num && vote > 0 ? '★ ${vote.toStringAsFixed(1)}' : null,
      'mins': runtime,
      'service': service,
      'saved': savedUrl,
      'sub': (service ?? '').isEmpty
          ? (savedUrl == null ? null : 'Saved to Lenny')
          : 'On ${label ?? service}',
      'cast': [
        for (final c in ((d['credits'] as Map?)?['cast'] as List? ?? const []).take(8))
          if (c is Map) '${c['name']}',
      ],
    };
    if (!isShow) return {'show': show};
    final seasons = [
      for (final s in (d['seasons'] as List? ?? const []))
        if (s is Map && (_int(s['season_number']) ?? 0) > 0)
          {'id': '${s['season_number']}', 'n': _int(s['season_number'])},
    ];
    final pick = season ?? (seasons.isEmpty ? null : seasons.first['id'] as String);
    var episodes = <Map<String, dynamic>>[];
    if (pick != null) {
      final s = await tmdb.tvSeason(id, int.parse(pick)).catchError((Object _) => null);
      episodes = [
        for (final e in (s?['episodes'] as List? ?? const []))
          if (e is Map)
            {
              'name': '${e['name'] ?? ''}',
              'ep': _int(e['episode_number']),
              'mins': _int(e['runtime']),
              'wide': pic(e['still_path'], 'w300'),
              'overview': e['overview'],
              'aired': e['air_date'],
            },
      ];
    }
    return {'show': show, 'seasons': seasons, 'season': pick, 'episodes': episodes};
  }

  /// Plays a saved title on the TV: in its service, or its own web page.
  static Future<Map<String, dynamic>> _watchSaved(Map<String, dynamic> b) async {
    final t = await PlusSaved.find('${b['url'] ?? ''}').catchError((_) => null);
    if (t == null) return {'ok': false};
    final service = plusStreamingServiceNamed(t.service);
    if (service != null) {
      final r = await openPlusStreamingApp(service, t.title);
      return {'ok': r != 'missing'};
    }
    final context = appRouter.routerDelegate.navigatorKey.currentContext;
    if (context == null || !context.mounted) return {'ok': false};
    unawaited(PlusWebScreen.open(context, url: t.url, title: t.title));
    return {'ok': true};
  }

  /// Lenny: a channel's page on the phone: what's on now with its
  /// description, and what's coming up.
  static Future<Map<String, dynamic>> _channelInfo(String id, String? url) async {
    final now = DateTime.now();
    final shows = <Map<String, dynamic>>[];
    String? name, logo;
    var web = false;
    if (id.startsWith('lennyweb:') || url != null && url.isNotEmpty) {
      web = true;
      final t = (await PlusSaved.ofKind(PlusSavedKind.channel))
          .where((t) => t.url == url || 'lennyweb:${t.url.hashCode}' == id)
          .firstOrNull;
      if (t == null) return {'error': 'Not found'};
      name = t.title;
      logo = t.poster;
      url = t.url;
      final list = [...?PlusWebGuide.all[t.url]]..sort((a, b) => a.$1.compareTo(b.$1));
      for (final l in list) {
        if (!l.$2.isAfter(now)) continue;
        shows.add({
          'name': l.$3,
          'desc': l.$4.isEmpty ? null : l.$4,
          'start': l.$1.millisecondsSinceEpoch,
          'end': l.$2.millisecondsSinceEpoch,
        });
        if (shows.length >= 12) break;
      }
    } else {
      final iptv = plusPlex()?.iptv;
      final key = plexIptvKeyFromChannelId(id);
      if (iptv == null || key == null) return {'error': 'Not found'};
      _channels ??= await iptv.channels().catchError((Object _) => <PlexIptvChannel>[]);
      final c = _channels!.where((c) => c.key == key).firstOrNull;
      name = c?.name;
      logo = c?.logo;
      try {
        final list = (await iptv
                .programmes(now.subtract(const Duration(hours: 3)), now.add(const Duration(hours: 24)), keys: {key})
                .timeout(const Duration(seconds: 20)))
            .map((e) => e.$2)
            .toList()
          ..sort((a, b) => a.start.compareTo(b.start));
        for (final p in list) {
          if (!p.stop.isAfter(now)) continue;
          shows.add({
            'name': p.title,
            'sub': p.subTitle,
            'desc': p.description,
            'pic': p.icon,
            'se': p.season != null && p.episode != null ? 'S${p.season} · E${p.episode}' : null,
            'start': p.start.millisecondsSinceEpoch,
            'end': p.stop.millisecondsSinceEpoch,
          });
          if (shows.length >= 16) break;
        }
      } catch (_) {}
    }
    return {
      'channel': {'id': id, 'name': name ?? 'Channel', 'logo': logo, 'url': url, 'web': web},
      'shows': shows,
    };
  }

  /// Plays a streaming title straight away on the TV, in its service.
  static Future<Map<String, dynamic>> _watchService(Map<String, dynamic> b) async {
    final service = plusStreamingServiceNamed('${b['service'] ?? ''}');
    if (service == null) return {'ok': false};
    final result = await openPlusStreamingApp(service, '${b['name'] ?? ''}');
    return {
      'ok': result != 'missing',
      'message': result == 'missing' ? "That service's app isn't on the TV." : null,
    };
  }

  /// A reminder on the TV 5 minutes before a programme starts.
  static Future<Map<String, dynamic>> _remind(Map<String, dynamic> b) async {
    final start = _int(b['start']);
    if (start == null) return {'ok': false, 'message': 'There are no listings for that.'};
    final title = '${b['title'] ?? ''}';
    await PlusRecorder.instance.addReminder(
      PlusReminder(
        id: '${b['id']}|$start',
        title: title,
        channelName: '${b['name'] ?? ''}',
        channelId: '${b['id']}',
        start: DateTime.fromMillisecondsSinceEpoch(start),
        leadMinutes: 5,
        webUrl: b['url'] as String?,
        logo: b['logo'] as String?,
      ),
    );
    return {'ok': true, 'message': 'Lenny will remind you on the TV 5 minutes before $title starts.'};
  }

  /// Opens a streaming title's Lenny page on the TV.
  static Future<Map<String, dynamic>> _openService(Map<String, dynamic> b) async {
    final service = '${b['service'] ?? ''}';
    if (service.isEmpty) return {'ok': false};
    appRouter.go(Destinations.home);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final context = appRouter.routerDelegate.navigatorKey.currentContext;
    if (context == null || !context.mounted) return {'ok': false};
    unawaited(PlusSavedDetailsScreen.openStreaming(
      context,
      name: '${b['name'] ?? ''}',
      isShow: b['show'] == true,
      service: service,
      poster: b['poster'] as String?,
    ));
    return {'ok': true};
  }

  static Future<Map<String, dynamic>> _show(String id, String? seasonId) async {
    final c = _client;
    if (c == null || id.isEmpty) return {'error': 'Not found'};
    final api = c.itemsApi;
    try {
      final show = _card(await api.getItem(id).timeout(const Duration(seconds: 15)));
      if (show['type'] != 'Series') return {'show': show};
      final seasons = _items(await api.getSeasons(id).timeout(const Duration(seconds: 15)));
      Map<String, dynamic>? nextRaw;
      try {
        final n = _items(await api.getNextUp(seriesId: id, limit: 1).timeout(const Duration(seconds: 10)));
        if (n.isNotEmpty) nextRaw = n.first;
      } catch (_) {}
      final next = nextRaw == null ? null : _card(nextRaw);
      String? pick = seasonId;
      if (pick == null && nextRaw != null) {
        final want = _int(nextRaw['ParentIndexNumber']);
        for (final se in seasons) {
          if (_int(se['IndexNumber']) == want) pick = '${se['Id']}';
        }
        pick ??= nextRaw['SeasonId']?.toString();
      }
      if (pick == null && seasons.isNotEmpty) pick = '${seasons.first['Id']}';
      final eps = pick == null
          ? const <Map<String, dynamic>>[]
          : _items(await api.getEpisodes(id, seasonId: pick).timeout(const Duration(seconds: 15)));
      return {
        'show': show,
        'next': next,
        'season': pick,
        'seasons': [
          for (final s in seasons)
            {'id': '${s['Id']}', 'n': _int(s['IndexNumber']), 'name': '${s['Name'] ?? ''}'},
        ],
        'episodes': [for (final m in eps) _card(m)],
      };
    } catch (_) {
      return {'error': 'Your server didn\'t answer.'};
    }
  }

  static Future<void> _image(HttpRequest request) async {
    final r = request.response;
    final q = request.uri.queryParameters;
    final id = q['id'] ?? '';
    final c = _client;
    if (c == null || id.isEmpty || id.length > 200) {
      r.statusCode = HttpStatus.notFound;
      return;
    }
    final w = (int.tryParse(q['w'] ?? '') ?? 300).clamp(60, 1000);
    final url = q['k'] == 'b'
        ? c.imageApi.getBackdropImageUrl(id, maxWidth: w)
        : c.imageApi.getPrimaryImageUrl(id, maxWidth: w);
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await http.getUrl(Uri.parse(url));
      final res = await req.close().timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        r.statusCode = HttpStatus.notFound;
        await res.drain<void>();
        return;
      }
      r.headers.contentType = res.headers.contentType ?? ContentType('image', 'jpeg');
      r.headers.set(HttpHeaders.cacheControlHeader, 'private, max-age=86400');
      await r.addStream(res);
    } catch (_) {
      r.statusCode = HttpStatus.notFound;
    } finally {
      http.close();
    }
  }

  // ---- Live TV -------------------------------------------------------------

  static List<PlexIptvChannel>? _channels;
  static DateTime? _channelsAt;
  static final Map<String, (DateTime, List<PlexIptvProgramme>)> _guide = {};

  static Future<Map<String, dynamic>> _live(String filter, String query, {int limit = 120}) async {
    final iptv = plusPlex()?.iptv;
    final out = <Map<String, dynamic>>[];
    final now = DateTime.now();
    final q = query.trim().toLowerCase();

    // Website channels.
    if (filter == 'web' || filter == 'all' || filter == 'fav') {
      try {
        final web = await PlusSaved.ofKind(PlusSavedKind.channel);
        unawaited(PlusWebGuide.start());
        for (final t in web) {
          if (q.isNotEmpty && !t.title.toLowerCase().contains(q)) continue;
          if (filter == 'fav' && out.length >= limit) break;
          final listings = PlusWebGuide.all[t.url] ?? const [];
          (DateTime, DateTime, String, String)? cur, nxt;
          for (final l in listings) {
            if (!l.$1.isAfter(now) && l.$2.isAfter(now)) cur = l;
            if (l.$1.isAfter(now) && (nxt == null || l.$1.isBefore(nxt.$1))) nxt = l;
          }
          out.add({
            'id': 'lennyweb:${t.url.hashCode}',
            'url': t.url,
            'name': t.title,
            'logo': t.poster,
            'now': cur?.$3,
            'start': cur?.$1.millisecondsSinceEpoch,
            'end': cur?.$2.millisecondsSinceEpoch,
            'next': nxt?.$3,
            'web': true,
          });
        }
      } catch (_) {}
      if (filter == 'web') return {'channels': out};
    }
    if (iptv == null) return {'channels': out};

    try {
      final at = _channelsAt;
      if (_channels == null || at == null || now.difference(at) > const Duration(minutes: 30)) {
        _channels = await iptv.channels().timeout(const Duration(seconds: 20));
        _channelsAt = now;
      }
    } catch (_) {
      _channels ??= const [];
    }
    final hidden = plusIptvStore().hiddenChannels().keys.toSet();
    final favIds = iptv.store.favoriteChannels();
    final byKey = {for (final c in _channels!) c.key: c};
    final picked = <PlexIptvChannel>[];
    if (filter == 'fav') {
      for (final id in favIds) {
        final key = plexIptvKeyFromChannelId(id);
        final c = key == null ? null : byKey[key];
        if (c != null) picked.add(c);
      }
      picked.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    } else {
      final seen = <String>{};
      for (final c in _channels!) {
        if (hidden.contains('channel-$plexIptvSource-${c.key}')) continue;
        if (q.isNotEmpty && !c.name.toLowerCase().contains(q)) continue;
        if (!seen.add(c.name.toLowerCase())) continue;
        picked.add(c);
        if (picked.length >= limit) break;
      }
    }

    // Now and next for those channels, kept ten minutes.
    final need = {
      for (final c in picked)
        if (_guide[c.key] == null || now.difference(_guide[c.key]!.$1) > const Duration(minutes: 10)) c.key,
    };
    if (need.isNotEmpty) {
      try {
        final shows = await iptv
            .programmes(now.subtract(const Duration(hours: 3)), now.add(const Duration(hours: 6)), keys: need)
            .timeout(const Duration(seconds: 20));
        final grouped = <String, List<PlexIptvProgramme>>{for (final k in need) k: []};
        for (final (ch, p) in shows) {
          grouped[ch.key]?.add(p);
        }
        grouped.forEach((k, v) {
          v.sort((a, b) => a.start.compareTo(b.start));
          _guide[k] = (now, v);
        });
      } catch (_) {}
    }
    for (final c in picked) {
      final list = _guide[c.key]?.$2 ?? const <PlexIptvProgramme>[];
      PlexIptvProgramme? cur, nxt;
      for (final p in list) {
        if (!p.start.isAfter(now) && p.stop.isAfter(now)) cur = p;
        if (p.start.isAfter(now) && nxt == null) nxt = p;
      }
      out.add({
        'id': 'channel-$plexIptvSource-${c.key}',
        'name': c.name,
        'logo': c.logo,
        'now': cur?.title,
        'start': cur?.start.millisecondsSinceEpoch,
        'end': cur?.stop.millisecondsSinceEpoch,
        'next': nxt?.title,
        'pic': cur?.icon,
      });
    }
    return {'channels': out};
  }

  // ---- On the TV -----------------------------------------------------------

  static Map<String, dynamic> _now() {
    final live = liveNow?.call();
    if (live != null) {
      return {
        'kind': 'live',
        'id': live.id,
        'channel': live.name,
        'title': live.programme ?? live.name,
        'start': live.start?.millisecondsSinceEpoch,
        'end': live.end?.millisecondsSinceEpoch,
        // Lenny: Watch from the start only where it's on catch-up.
        'catchup': (PlusStartElsewhere.known(live.name, live.programme ?? '') ?? const [])
            .map((s) => s.name)
            .firstOrNull,
      };
    }
    if (!GetIt.instance.isRegistered<PlaybackManager>()) return {'kind': 'none'};
    final m = GetIt.instance<PlaybackManager>();
    final item = m.queueService.currentItem;
    if (item == null || !_playerOpen()) return {'kind': 'none'};
    Map<String, dynamic>? raw;
    try {
      final r = (item as dynamic).rawData;
      if (r is Map<String, dynamic>) raw = r;
    } catch (_) {
      if (item is Map<String, dynamic>) raw = item;
    }
    if (raw == null) return {'kind': 'none'};
    final card = _card(raw);
    return {
      'kind': 'video',
      ...card,
      'playing': m.state.isPlaying,
      'pos': m.state.position.inSeconds,
      'dur': m.state.duration.inSeconds,
    };
  }

  static bool _playerOpen() {
    try {
      final matches = appRouter.routerDelegate.currentConfiguration.matches;
      if (matches.isEmpty) return false;
      return Destinations.isPlayerRoute(matches.last.matchedLocation);
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, dynamic>> _play(String id) async {
    if (id.isEmpty) return {'ok': false};
    if (id.startsWith(_savedPrefix)) return _openSaved(id);
    final c = _client;
    var target = id;
    // A show plays its next episode.
    if (c != null) {
      try {
        final item = await c.itemsApi.getItem(id).timeout(const Duration(seconds: 10));
        if (item['Type'] == 'Series') {
          final n = _items(await c.itemsApi.getNextUp(seriesId: id, limit: 1));
          if (n.isNotEmpty) target = '${n.first['Id']}';
        }
      } catch (_) {}
    }
    appRouter.go(Destinations.home);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    unawaited(appRouter.push(Destinations.item(target, autoPlay: true)));
    return {'ok': true};
  }

  static Future<Map<String, dynamic>> _channel(String id, String? url, String name) async {
    if (id.isEmpty) return {'ok': false};
    if (id.startsWith('lennyweb:') && url != null) {
      appRouter.go(Destinations.home);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      final context = appRouter.routerDelegate.navigatorKey.currentContext;
      if (context != null && context.mounted) {
        unawaited(PlusWebScreen.open(context, url: url, title: name, liveChannel: true));
      }
      return {'ok': true};
    }
    final s = liveSwitch;
    if (s != null && await s(id)) return {'ok': true};
    appRouter.go(Destinations.home);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    unawaited(appRouter.push(Destinations.liveTvChannel(id)));
    return {'ok': true};
  }

  /// Hides a playlist channel, the same as Hide channel in the guide.
  static Future<Map<String, dynamic>> _hide(String id, String name) async {
    if (!id.startsWith('channel-')) {
      return {'ok': false, 'message': 'Website channels are removed in Lenny\'s settings on the TV.'};
    }
    final store = plusIptvStore();
    await store.saveHiddenChannels({...store.hiddenChannels(), id: name});
    return {'ok': true, 'message': '$name hidden. Show it again in Settings, Lenny, on the TV.'};
  }

  static Future<Map<String, dynamic>> _record(Map<String, dynamic> b) async {
    final start = _int(b['start']);
    final end = _int(b['end']);
    if (start == null || end == null) {
      return {'ok': false, 'message': 'There are no listings to record.'};
    }
    final error = await PlusRecorder.instance.record(
      channelId: '${b['id']}',
      title: '${b['title'] ?? 'Recording'}',
      start: DateTime.fromMillisecondsSinceEpoch(start),
      end: DateTime.fromMillisecondsSinceEpoch(end),
      channelName: b['name'] as String?,
    );
    return {'ok': error == null, 'message': error ?? 'Recording set.'};
  }

  static const _keys = {
    'up': 19,
    'down': 20,
    'left': 21,
    'right': 22,
    'ok': 23,
    'back': 4,
    'playpause': 85,
    'rew': 89,
    'ff': 90,
    'menu': 82,
    'red': 183,
    'green': 184,
    'yellow': 185,
    'blue': 186,
    'guide': 172,
    'chup': 166,
    'chdown': 167,
  };

  static Future<Map<String, dynamic>> _key(String k) async {
    if (k == 'home') {
      appRouter.go(Destinations.home);
      return {'ok': true};
    }
    final code = _keys[k];
    if (code == null || defaultTargetPlatform != TargetPlatform.android) return {'ok': false};
    try {
      final ok = await _platform.invokeMethod<bool>('lennyKey', {'code': code});
      return {'ok': ok == true};
    } catch (_) {
      return {'ok': false};
    }
  }
}
