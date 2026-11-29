import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/aggregated_item.dart';

/// Lenny: free, legal films from outside the Plex server, as home rows.
/// Classics come from the Internet Archive's feature film collection, and the
/// YouTube rows from studios' own channels that put full films up for free.
class PlusFreeRows {
  PlusFreeRows._();

  static final _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 12),
      headers: {'User-Agent': 'Mozilla/5.0 (Linux; Android 12) Lenny'},
    ),
  );

  static const _platform = MethodChannel('org.moonfin.androidtv/platform');

  /// Studio and distributor channels that upload whole films themselves.
  static const youTubeChannels = {
    'ParamountMovies': 'Paramount Movies',
    'FilmRiseMovies': 'FilmRise Movies',
    'Popcornflix': 'Popcornflix',
    'MovieCentral': 'Movie Central',
  };

  static List<AggregatedItem>? _classics;
  static DateTime? _classicsAt;

  /// The most watched public-domain films on the Internet Archive.
  static Future<List<AggregatedItem>> classics() async {
    final at = _classicsAt;
    if (_classics != null &&
        at != null &&
        DateTime.now().difference(at) < const Duration(hours: 12)) {
      return _classics!;
    }
    try {
      final response = await _dio.get<dynamic>(
        'https://archive.org/advancedsearch.php',
        queryParameters: {
          'q': 'collection:feature_films AND mediatype:movies',
          'fl[]': ['identifier', 'title', 'year', 'description'],
          'sort[]': 'downloads desc',
          'rows': 40,
          'output': 'json',
        },
      );
      final data = response.data;
      final inner = data is Map ? data['response'] : null;
      final docs = (inner is Map ? inner['docs'] : null) as List? ?? const [];
      final items = [
        for (final doc in docs)
          if (doc is Map && doc['identifier'] is String)
            AggregatedItem(
              id: 'archive:${doc['identifier']}',
              serverId: 'seerr',
              rawData: {
                'Name': '${doc['title'] ?? doc['identifier']}',
                'Type': 'Movie',
                'Overview': _plain(doc['description']),
                'ProductionYear': int.tryParse('${doc['year'] ?? ''}'),
                'PosterPath':
                    'https://archive.org/services/img/${doc['identifier']}',
                'BackdropPath':
                    'https://archive.org/services/img/${doc['identifier']}',
                'PlusExternal': 'archive',
                'PlusExternalId': doc['identifier'],
              },
            ),
      ];
      _classics = items;
      _classicsAt = DateTime.now();
      return items;
    } catch (e) {
      debugPrint('[PlusFreeRows] classics: $e');
      return const [];
    }
  }

  static String _plain(Object? description) {
    final text = description is List ? description.join(' ') : '${description ?? ''}';
    return text.replaceAll(RegExp(r'<[^>]*>'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// A playable video file for an Internet Archive film, or null.
  static Future<String?> archiveVideoUrl(String identifier) async {
    try {
      final response = await _dio.get<dynamic>(
        'https://archive.org/metadata/$identifier',
      );
      final files = (response.data as Map?)?['files'] as List? ?? const [];
      String? pick(bool Function(String name, String format) test) {
        for (final f in files) {
          if (f is! Map) continue;
          final name = '${f['name'] ?? ''}';
          final format = '${f['format'] ?? ''}'.toLowerCase();
          if (test(name.toLowerCase(), format)) {
            return 'https://archive.org/download/$identifier/${Uri.encodeComponent(name)}';
          }
        }
        return null;
      }

      return pick((n, f) => n.endsWith('.mp4') && f.contains('h.264')) ??
          pick((n, f) => n.endsWith('.mp4')) ??
          pick((n, f) => n.endsWith('.mkv') || n.endsWith('.avi') || n.endsWith('.ogv'));
    } catch (e) {
      debugPrint('[PlusFreeRows] archive file: $e');
      return null;
    }
  }

  static final _rowCache = <String, (DateTime, List<AggregatedItem>)>{};

  /// The latest uploads of a YouTube channel, from its public feed.
  static Future<List<AggregatedItem>> youTube(String handle) async {
    final cached = _rowCache[handle];
    if (cached != null &&
        DateTime.now().difference(cached.$1) < const Duration(hours: 6)) {
      return cached.$2;
    }
    try {
      final channelId = await _channelId(handle);
      if (channelId == null) return const [];
      final response = await _dio.get<String>(
        'https://www.youtube.com/feeds/videos.xml',
        queryParameters: {'channel_id': channelId},
        options: Options(responseType: ResponseType.plain),
      );
      final xml = response.data ?? '';
      final items = <AggregatedItem>[];
      for (final entry in RegExp(r'<entry>(.*?)</entry>', dotAll: true)
          .allMatches(xml)) {
        final body = entry.group(1)!;
        final id = RegExp(r'<yt:videoId>([^<]+)</yt:videoId>')
            .firstMatch(body)
            ?.group(1);
        final title = RegExp(r'<title>([^<]*)</title>').firstMatch(body)?.group(1);
        if (id == null || title == null) continue;
        final name = _unescape(title);
        // Trailers and clips aren't films.
        if (RegExp(r'trailer|clip|teaser|#shorts', caseSensitive: false)
            .hasMatch(name)) {
          continue;
        }
        items.add(
          AggregatedItem(
            id: 'youtube:$id',
            serverId: 'seerr',
            rawData: {
              'Name': name,
              'Type': 'Movie',
              'Overview': '',
              'PosterPath': 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
              'BackdropPath': 'https://i.ytimg.com/vi/$id/maxresdefault.jpg',
              'PlusExternal': 'youtube',
              'PlusExternalId': id,
            },
          ),
        );
      }
      _rowCache[handle] = (DateTime.now(), items);
      return items;
    } catch (e) {
      debugPrint('[PlusFreeRows] YouTube $handle: $e');
      return const [];
    }
  }

  static String _unescape(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');

  /// A channel's id from its @handle page, kept once found.
  static Future<String?> _channelId(String handle) async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'plus_yt_channel_$handle';
    final saved = prefs.getString(key);
    if (saved != null) return saved;
    final response = await _dio.get<String>(
      'https://www.youtube.com/@$handle',
      options: Options(
        responseType: ResponseType.plain,
        headers: {'Accept-Language': 'en'},
      ),
    );
    final id = RegExp(r'"externalId":"(UC[\w-]{20,})"')
            .firstMatch(response.data ?? '')
            ?.group(1) ??
        RegExp(r'channel/(UC[\w-]{20,})').firstMatch(response.data ?? '')?.group(1);
    if (id != null) await prefs.setString(key, id);
    return id;
  }

  /// Opens a YouTube film in the TV's YouTube app.
  static Future<bool> openYouTube(String videoId) async {
    try {
      final result = await _platform.invokeMethod<String>('openStreamingApp', {
        'packages': [
          'com.google.android.youtube.tv',
          'com.amazon.firetv.youtube',
          'com.google.android.youtube',
        ],
        'uris': ['https://www.youtube.com/watch?v=$videoId'],
        'query': '',
      });
      return result != null && result != 'missing';
    } catch (_) {
      return false;
    }
  }
}
