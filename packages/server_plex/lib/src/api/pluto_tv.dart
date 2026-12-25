import 'dart:math';

import 'package:dio/dio.dart';

/// Lenny: Pluto TV's channels, fetched the way Pluto's own web player does.
/// The session comes from the TV's own connection, so the line-up is the one
/// Pluto offers where the TV is. Each stream address carries the session
/// token, which lasts a few hours, so the list is rebuilt often.
class PlutoTv {
  PlutoTv([Dio? dio])
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 30),
              headers: {
                'Origin': 'https://pluto.tv',
                'Referer': 'https://pluto.tv/',
              },
            ),
          );

  final Dio _dio;

  /// One id per app run, as Pluto expects a device id.
  static final String _clientId = _uuid();

  static String _uuid() {
    final r = Random.secure();
    String hex(int n) =>
        List.generate(n, (_) => r.nextInt(16).toRadixString(16)).join();
    return '${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}';
  }

  /// One Pluto session: its token, stream server and stream parameters.
  Future<({String token, String stitcher, String params})> _session({
    required String appName,
    required String deviceType,
    required String deviceMake,
    required String deviceModel,
  }) async {
    final boot = await _dio.get<Map<String, dynamic>>(
      'https://boot.pluto.tv/v4/start',
      queryParameters: {
        'appName': appName,
        'appVersion': '9.6.0',
        'deviceVersion': '122.0.0',
        'deviceModel': deviceModel,
        'deviceMake': deviceMake,
        'deviceType': deviceType,
        'clientID': _clientId,
        'clientModelNumber': '1.0.0',
        'serverSideAds': 'false',
        'drmCapabilities': '',
        'channelID': '',
        'blockingMode': '',
      },
    );
    final data = boot.data ?? const {};
    final token = data['sessionToken'] as String?;
    if (token == null || token.isEmpty) {
      throw StateError('Pluto TV gave no session');
    }
    return (
      token: token,
      stitcher:
          (data['servers'] as Map?)?['stitcher'] as String? ??
          'https://cfd-v4-service-channel-stitcher-use1-1.prd.pluto.tv',
      params: data['stitcherParams'] as String? ?? '',
    );
  }

  Future<List<Map>> _channelList(String token) async {
    final list = await _dio.get<Map<String, dynamic>>(
      'https://service-channels.clusters.pluto.tv/v2/guide/channels',
      queryParameters: {
        'channelIds': '',
        'offset': 0,
        'limit': 1000,
        'sort': 'number:asc',
      },
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
    return [for (final c in list.data?['data'] as List? ?? const []) if (c is Map) c];
  }

  /// The channels as an M3U playlist, with Pluto's channel ids as `tvg-id`
  /// so its guide lines up.
  ///
  /// Lenny: Pluto gives its web player a smaller line-up than its TV app,
  /// so the TV app's line-up is asked for as well and the two are merged.
  /// Each channel plays with the session that listed it.
  Future<String> m3u() async {
    final web = await _session(
      appName: 'web',
      deviceType: 'web',
      deviceMake: 'chrome',
      deviceModel: 'web',
    );
    final found = <String, (Map, ({String token, String stitcher, String params}))>{};
    for (final c in await _channelList(web.token)) {
      final id = c['id'] as String?;
      if (id != null) found[id] = (c, web);
    }
    try {
      final tv = await _session(
        appName: 'androidtv',
        deviceType: 'android-tv',
        deviceMake: 'TCL',
        deviceModel: 'AndroidTV',
      );
      for (final c in await _channelList(tv.token)) {
        final id = c['id'] as String?;
        if (id != null) found.putIfAbsent(id, () => (c, tv));
      }
    } catch (_) {
      // The web line-up alone, then.
    }
    final categories = await _categories(web.token);
    final ordered = found.values.toList()
      ..sort((a, b) => ((a.$1['number'] as num?) ?? 99999).compareTo((b.$1['number'] as num?) ?? 99999));
    final out = StringBuffer('#EXTM3U\n');
    for (final (c, session) in ordered) {
      final id = c['id'] as String?;
      final name = (c['name'] as String?)?.replaceAll(',', ' ');
      if (id == null || name == null) continue;
      String? logo;
      for (final image in c['images'] as List? ?? const []) {
        if (image is Map &&
            (image['type'] == 'colorLogoPNG' || image['type'] == 'logo')) {
          logo = image['url'] as String?;
          if (image['type'] == 'colorLogoPNG') break;
        }
      }
      final group = categories[id] ?? 'Pluto TV';
      // Lenny: its page on Pluto's website, for when the stream won't play.
      final slug = c['slug'] as String?;
      final web = 'https://pluto.tv/live-tv/${slug == null || slug.isEmpty ? id : slug}';
      final params = session.params;
      final url =
          '${session.stitcher}/v2/stream/hls/stitch/channel/$id/master.m3u8'
          '?${params.isEmpty ? '' : '$params&'}jwt=${session.token}&masterJWTPassthrough=true';
      out
        ..write('#EXTINF:-1 tvg-id="$id" tvg-chno="${c['number'] ?? ''}"')
        ..write(logo == null ? '' : ' tvg-logo="$logo"')
        ..write(' lenny-web="$web"')
        ..write(' group-title="$group",$name\n')
        ..write('$url\n');
    }
    return out.toString();
  }

  /// Pluto's genre for each channel, by channel id.
  Future<Map<String, String>> _categories(String token) async {
    try {
      final r = await _dio.get<Map<String, dynamic>>(
        'https://service-channels.clusters.pluto.tv/v2/guide/categories',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      return {
        for (final cat in r.data?['data'] as List? ?? const [])
          if (cat is Map)
            for (final id in cat['channelIDs'] as List? ?? const [])
              '$id': '${cat['name'] ?? 'Pluto TV'}',
      };
    } catch (_) {
      return const {};
    }
  }
}
