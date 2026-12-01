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

  /// The channels as an M3U playlist, with Pluto's channel ids as `tvg-id`
  /// so its guide lines up.
  Future<String> m3u() async {
    final boot = await _dio.get<Map<String, dynamic>>(
      'https://boot.pluto.tv/v4/start',
      queryParameters: {
        'appName': 'web',
        'appVersion': '9.6.0',
        'deviceVersion': '122.0.0',
        'deviceModel': 'web',
        'deviceMake': 'chrome',
        'deviceType': 'web',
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
    final stitcher =
        (data['servers'] as Map?)?['stitcher'] as String? ??
        'https://cfd-v4-service-channel-stitcher-use1-1.prd.pluto.tv';
    final params = data['stitcherParams'] as String? ?? '';
    if (token == null || token.isEmpty) {
      throw StateError('Pluto TV gave no session');
    }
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
    final categories = await _categories(token);
    final out = StringBuffer('#EXTM3U\n');
    for (final c in list.data?['data'] as List? ?? const []) {
      if (c is! Map) continue;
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
      final url =
          '$stitcher/v2/stream/hls/stitch/channel/$id/master.m3u8'
          '?${params.isEmpty ? '' : '$params&'}jwt=$token&masterJWTPassthrough=true';
      out
        ..write('#EXTINF:-1 tvg-id="$id" tvg-chno="${c['number'] ?? ''}"')
        ..write(logo == null ? '' : ' tvg-logo="$logo"')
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
