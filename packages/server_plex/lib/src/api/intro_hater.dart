import 'package:dio/dio.dart';

/// Lenny: community intro, recap and credits times from IntroHater
/// (introhater.com), looked up by IMDb id: `tt1234567` for a film, the
/// show's id plus season and episode (`tt1234567:1:5`) for an episode.
/// Asked only when Plex and TheIntroDB have nothing for the episode.
/// Its read API is public and needs no key.
class IntroHater {
  IntroHater([Dio? dio])
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: 'https://introhater.com/api/v1',
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 5),
              responseType: ResponseType.json,
              validateStatus: (status) => status != null && status < 500,
            ),
          );

  final Dio _dio;
  final Map<String, List<Map<String, dynamic>>> _cache = {};

  static String? _type(Object? label) {
    final l = '${label ?? 'intro'}'.trim().toLowerCase();
    return switch (l) {
      'intro' || 'op' || 'opening' || '' => 'Intro',
      'outro' || 'credits' || 'credit' || 'ed' || 'ending' || 'closing' => 'Outro',
      'recap' => 'Recap',
      'preview' => 'Preview',
      _ => null,
    };
  }

  /// The segments, in the same shape as the server's own media segments.
  /// Never throws; any failure is just an empty list.
  Future<List<Map<String, dynamic>>> segments({
    required String itemId,
    required String? imdbId,
    int? season,
    int? episode,
  }) async {
    final imdb = imdbId?.trim();
    if (imdb == null || !RegExp(r'^tt\d+$').hasMatch(imdb)) return const [];
    final videoId = season != null && episode != null ? '$imdb:$season:$episode' : imdb;
    final cached = _cache[videoId];
    if (cached != null) return cached;
    try {
      final r = await _dio.get<dynamic>('/segments/${Uri.encodeComponent(videoId)}');
      final data = r.data;
      if (r.statusCode != 200 || data is! List) return const [];
      final out = <Map<String, dynamic>>[];
      for (final s in data) {
        if (s is! Map) continue;
        final type = _type(s['label']);
        final start = (s['start'] as num?)?.toDouble();
        final end = (s['end'] as num?)?.toDouble();
        if (type == null || start == null || end == null || end <= start) continue;
        out.add({
          'Id': '$itemId-ih-$type-${(start * 1000).round()}',
          'ItemId': itemId,
          'Type': type,
          'StartTicks': (start * 10000000).round(),
          'EndTicks': (end * 10000000).round(),
        });
      }
      _cache[videoId] = out;
      return out;
    } catch (_) {
      return const [];
    }
  }
}
