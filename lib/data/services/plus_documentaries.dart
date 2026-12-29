import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'plus_tmdb.dart';

/// Lenny: one documentary in the Documentaries section.
class PlusDoc {
  PlusDoc({
    required this.title,
    required this.categories,
    required this.source,
    this.year,
    this.poster,
    this.url,
    this.tmdbId,
    this.isShow = false,
  });

  final String title;
  final Set<String> categories;

  /// 'tubi' (opens its details page) or 'tdf' (Top Documentary Films, opens
  /// the film's page in Lenny's browser).
  String source;
  final int? year;
  String? poster;
  String? url;
  int? tmdbId;
  bool isShow;

  Map<String, dynamic> toJson() => {
    't': title,
    'c': categories.toList(),
    's': source,
    'y': ?year,
    'p': ?poster,
    'u': ?url,
    'id': ?tmdbId,
    if (isShow) 'tv': true,
  };

  static PlusDoc fromJson(Map<String, dynamic> j) => PlusDoc(
    title: '${j['t']}',
    categories: {for (final c in j['c'] as List? ?? const []) '$c'},
    source: '${j['s']}',
    year: (j['y'] as num?)?.toInt(),
    poster: j['p'] as String?,
    url: j['u'] as String?,
    tmdbId: (j['id'] as num?)?.toInt(),
    isShow: j['tv'] == true,
  );
}

/// Lenny: free documentaries from Top Documentary Films and Tubi, sorted into
/// the same categories, with each title once. The list is kept on the device
/// and only refreshed in the background once a week, so the section opens
/// straight away.
class PlusDocumentaries {
  PlusDocumentaries._();

  static const _site = 'https://topdocumentaryfilms.com/wp-json/wp/v2';
  static const _fileName = 'lenny_documentaries.json';
  static const _refreshAfter = Duration(days: 7);

  /// Top Documentary Films' sections that aren't films.
  static const _skip = {'documentary-news', 'guides', '11', 'uncategorized'};

  static const _names = {
    '911': '9/11',
    'art-artists': 'Art and Artists',
    'biography': 'Biography',
    'crime-conspiracy': 'Conspiracy',
    'crime': 'Crime',
    'cryptocurrency': 'Cryptocurrency',
    'drugs': 'Drugs',
    'economics': 'Economics',
    'environment': 'Environment',
    'health': 'Health',
    'history': 'History',
    'media': 'Media',
    'military-war': 'Military and War',
    'mystery': 'Mystery',
    'nature-wildlife': 'Nature',
    'music-performing-arts': 'Performing Arts',
    'philosophy': 'Philosophy',
    'politics': 'Politics',
    'psychology': 'Psychology',
    'religion': 'Religion',
    'science-technology': 'Science',
    'sex': 'Sexuality',
    'society': 'Society',
    'sports': 'Sports',
    'technology': 'Technology',
  };

  /// Words that put a Tubi documentary in a category, checked against its
  /// title and summary.
  static final _rules = <String, RegExp>{
    'crime': RegExp(r'\b(murder|killer|crime|criminal|prison|mafia|heist|fraud|cartel|serial|gang|police)'),
    'military-war': RegExp(r'\b(war|wwii|soldier|military|battle|army|navy|nazi|veteran)'),
    'music-performing-arts': RegExp(r'\b(music|band|concert|singer|rapper|album|dance|rock|hip.hop|jazz|comed)'),
    'sports': RegExp(r'\b(sport|football|soccer|boxing|boxer|basketball|baseball|olympic|racing|nba|nfl|surf|skate|wrestl|athlete)'),
    'nature-wildlife': RegExp(r'\b(nature|wildlife|animal|ocean|shark|forest|bird|wild )'),
    'science-technology': RegExp(r'\b(science|space|nasa|universe|physics|scientist|astronaut|dinosaur|planet)'),
    'technology': RegExp(r'\b(technology|internet|computer|robot|hacker|silicon valley)'),
    'history': RegExp(r'\b(history|historic|ancient|century|empire|egypt|medieval|titanic)'),
    'politics': RegExp(r'\b(politic|president|election|government|democracy|congress)'),
    'health': RegExp(r'\b(health|medical|doctor|disease|food|diet|cancer|hospital)'),
    'drugs': RegExp(r'\b(drug|cocaine|heroin|cannabis|marijuana|opioid)'),
    'religion': RegExp(r'\b(religio|church|faith|cult|islam|christian|bible|jesus)'),
    'art-artists': RegExp(r'\b(artist|painter|painting|filmmaker|photograph|architect|fashion)'),
    'mystery': RegExp(r'\b(mystery|mysteries|paranormal|ufo|alien|ghost|unexplained|haunted|bigfoot)'),
    'economics': RegExp(r'\b(econom|money|finance|wall street|business|billion|bank)'),
    'environment': RegExp(r'\b(climate|environment|pollution|plastic|global warming)'),
    'psychology': RegExp(r'\b(psycholog|mind|brain|mental)'),
    'biography': RegExp(r'\b(life of|biography|the story of|legend)'),
  };

  static const _tmdbGenres = {
    80: 'crime',
    36: 'history',
    10752: 'military-war',
    10402: 'music-performing-arts',
    10768: 'politics',
    10764: 'society',
  };

  static List<PlusDoc>? _mem;
  static Future<List<PlusDoc>>? _building;

  /// What's ready without waiting: the list in memory, or null.
  static List<PlusDoc>? get ready => _mem;

  /// The documentaries: from memory, else from the device, else built for
  /// the first time. A list over a week old is refreshed in the background.
  static Future<List<PlusDoc>> load() async {
    if (_mem != null) return _mem!;
    final file = await _file();
    if (await file.exists()) {
      try {
        final j = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        _mem = [
          for (final d in j['docs'] as List? ?? const [])
            PlusDoc.fromJson((d as Map).cast<String, dynamic>()),
        ];
        final at = DateTime.tryParse('${j['at']}') ?? DateTime(2000);
        if (DateTime.now().difference(at) > _refreshAfter) unawaited(refresh());
        if (_mem!.isNotEmpty) return _mem!;
      } catch (_) {}
    }
    return refresh();
  }

  /// Builds the list again from both sources and keeps it.
  static Future<List<PlusDoc>> refresh() => _building ??= _build().whenComplete(() => _building = null);

  static Future<File> _file() async =>
      File('${(await getApplicationSupportDirectory()).path}/$_fileName');

  static Future<List<PlusDoc>> _build() async {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
        headers: {'User-Agent': 'Mozilla/5.0 (Linux; Android 12) Lenny'},
      ),
    );
    final byKey = <String, PlusDoc>{};
    void add(PlusDoc d) {
      if (d.title.trim().isEmpty) return;
      final key = _norm(d.title);
      final had = byKey[key];
      if (had == null) {
        byKey[key] = d;
        return;
      }
      // The same documentary from both: one entry, in all its categories,
      // opening on Tubi where it has one.
      had.categories.addAll(d.categories);
      if (had.source != 'tubi' && d.source == 'tubi') {
        had
          ..source = 'tubi'
          ..tmdbId = d.tmdbId
          ..isShow = d.isShow;
      }
      had.poster ??= d.poster;
      had.url ??= d.url;
    }

    var tdf = 0, tubi = 0;
    try {
      for (final d in await _topDocumentaryFilms(dio)) {
        add(d);
        tdf++;
      }
    } catch (e) {
      debugPrint('[PlusDocumentaries] Top Documentary Films: $e');
    }
    try {
      for (final d in await _tubi()) {
        add(d);
        tubi++;
      }
    } catch (e) {
      debugPrint('[PlusDocumentaries] Tubi: $e');
    }
    // Newest on Top Documentary Films first, then Tubi's most popular.
    final docs = byKey.values.toList();
    if (docs.isEmpty) {
      if (_mem != null) return _mem!;
      throw StateError("Couldn't reach Top Documentary Films or Tubi.");
    }
    // Keep the old list if one source failed this time.
    if ((tdf == 0 || tubi == 0) && (_mem?.length ?? 0) > docs.length) return _mem!;
    _mem = docs;
    try {
      await (await _file()).writeAsString(
        jsonEncode({
          'at': DateTime.now().toIso8601String(),
          'docs': [for (final d in docs) d.toJson()],
        }),
      );
    } catch (_) {}
    return docs;
  }

  static Future<List<PlusDoc>> _topDocumentaryFilms(Dio dio) async {
    final names = <int, String>{};
    final cats = await dio.get<List<dynamic>>(
      '$_site/categories',
      queryParameters: {'per_page': 100, '_fields': 'id,slug,name'},
    );
    for (final c in cats.data ?? const []) {
      final slug = '${c['slug']}';
      if (_skip.contains(slug)) continue;
      names[(c['id'] as num).toInt()] = _names[slug] ?? _text('${c['name']}');
    }
    final posts = <Map<String, dynamic>>[];
    for (var page = 1; page <= 60; page++) {
      try {
        final r = await dio.get<List<dynamic>>(
          '$_site/posts',
          queryParameters: {
            'per_page': 100,
            'page': page,
            '_fields': 'id,title,link,categories,featured_media,date',
          },
        );
        final list = r.data ?? const [];
        if (list.isEmpty) break;
        posts.addAll(list.map((e) => (e as Map).cast<String, dynamic>()));
        if (list.length < 100) break;
      } on DioException catch (e) {
        // Past the last page the site answers 400.
        if (e.response?.statusCode == 400) break;
        rethrow;
      }
    }
    // The posters, 100 at a time.
    final images = <int, String>{};
    final ids = [
      for (final p in posts)
        if ((p['featured_media'] as num?) != null && p['featured_media'] != 0)
          (p['featured_media'] as num).toInt(),
    ];
    for (var i = 0; i < ids.length; i += 100) {
      try {
        final r = await dio.get<List<dynamic>>(
          '$_site/media',
          queryParameters: {
            'include': ids.skip(i).take(100).join(','),
            'per_page': 100,
            '_fields': 'id,source_url,media_details',
          },
        );
        for (final m in r.data ?? const []) {
          final sizes = (m['media_details'] as Map?)?['sizes'] as Map?;
          final medium = (sizes?['medium_large'] ?? sizes?['medium']) as Map?;
          images[(m['id'] as num).toInt()] = '${medium?['source_url'] ?? m['source_url']}';
        }
      } catch (_) {}
    }
    return [
      for (final p in posts)
        if ([for (final c in p['categories'] as List? ?? const []) names[c]].nonNulls.isNotEmpty)
          PlusDoc(
            title: _text('${(p['title'] as Map?)?['rendered'] ?? ''}'),
            categories: {
              for (final c in p['categories'] as List? ?? const [])
                if (names[c] != null) names[c]!,
            },
            source: 'tdf',
            poster: images[(p['featured_media'] as num?)?.toInt()],
            url: '${p['link']}',
          ),
    ];
  }

  static Future<List<PlusDoc>> _tubi() async {
    final tmdb = PlusTmdb.instance;
    if (!tmdb.hasKey) return const [];
    final out = <PlusDoc>[];
    for (final type in const ['movie', 'tv']) {
      for (var page = 1; page <= 25; page++) {
        final r = await tmdb.discover(type, {
          'with_genres': '99',
          'with_watch_providers': '73',
          'watch_region': 'GB',
          'sort_by': 'popularity.desc',
          'language': 'en-GB',
          'page': '$page',
        });
        final results = r?['results'] as List? ?? const [];
        for (final m in results) {
          final title = '${m['title'] ?? m['name'] ?? ''}';
          final text = '$title ${m['overview'] ?? ''}'.toLowerCase();
          final cats = <String>{
            for (final g in m['genre_ids'] as List? ?? const [])
              if (_tmdbGenres[g] != null) _names[_tmdbGenres[g]]!,
            for (final MapEntry(:key, :value) in _rules.entries)
              if (value.hasMatch(text)) _names[key]!,
          };
          if (cats.isEmpty) cats.add('Society');
          out.add(
            PlusDoc(
              title: title,
              categories: cats,
              source: 'tubi',
              year: int.tryParse('${m['release_date'] ?? m['first_air_date'] ?? ''}'.split('-').first),
              poster: m['poster_path'] is String ? '${PlusTmdb.imageBase}w342${m['poster_path']}' : null,
              tmdbId: (m['id'] as num?)?.toInt(),
              isShow: type == 'tv',
            ),
          );
        }
        final pages = (r?['total_pages'] as num?)?.toInt() ?? 0;
        if (page >= pages) break;
      }
    }
    return out;
  }

  static String _norm(String t) => t
      .toLowerCase()
      .replaceAll(RegExp(r'\(\d{4}\)'), '')
      .replaceAll('&', 'and')
      .replaceAll(RegExp(r'[^a-z0-9]'), '');

  /// Plain text from the site's titles (&#8217; and the like).
  static String _text(String s) => s
      .replaceAllMapped(RegExp(r'&#(\d+);'), (m) => String.fromCharCode(int.parse(m[1]!)))
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#039;', "'")
      .replaceAll('&nbsp;', ' ')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .trim();
}
