import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';

import '../../../data/services/plus_episode_order.dart';
import '../../../data/services/plus_saved.dart';
import '../../../data/services/plus_streaming.dart';
import '../../../data/services/plus_tmdb.dart';
import '../../../data/services/theme_music_service.dart';
import '../../widgets/plus/plus_save_dialogs.dart';
import 'plus_web_screen.dart';
import '../../../data/services/youtube_stream_resolver.dart';
import '../playback/trailer_player_screen.dart';
import '../../../data/services/plus_watching.dart';
import 'plus_person_screen.dart';

/// Lenny: opens a saved title where it plays: its streaming app, or the
/// website in Lenny's browser.
///
/// Titles saved without a website or an app (from Similar, collections or
/// the library) are looked up on TMDB to find a UK service; failing that,
/// Lenny searches the web for them. It always says what it's doing.
Future<void> plusPlaySaved(
  BuildContext context,
  PlusSavedTitle saved, {
  String? episode,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  void tell(String text) => messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 5)),
    );
  final website = saved.url.startsWith('http');
  // Lenny: counts as watching, for Continue watching. Only saved titles;
  // a Trending title that isn't saved stays off the row.
  if (await PlusSaved.find(saved.url) != null) {
    unawaited(PlusWatching.opened(saved, episode: episode));
  }
  var service = plusStreamingServiceNamed(saved.service);
  if (service == null && !website) {
    tell('Finding where ${saved.title} plays…');
    try {
      service = plusStreamingServiceNamed(
        await PlusTmdb.instance.ukServiceFor(
          saved.title,
          show: saved.kind == PlusSavedKind.show,
          year: saved.year,
        ),
      );
    } catch (_) {}
  }
  // Lenny: in browser mode, a title saved from a website opens on the
  // page it was saved from rather than a search.
  if (service != null && website && await plusStreamingInBrowser() && context.mounted) {
    await PlusWebScreen.open(
      context,
      url: saved.url,
      title: saved.title,
      watchKey: saved.url,
      watchEpisode: episode,
    );
    return;
  }
  if (service != null) {
    final how = await openPlusStreamingApp(service, saved.title);
    if (how == 'missing' && website && context.mounted) {
      // No app for it on this TV, so the website it came from instead.
      await PlusWebScreen.open(
        context,
        url: saved.url,
        title: saved.title,
        watchKey: saved.url,
        watchEpisode: episode,
      );
      return;
    }
    if (how == 'missing') {
      tell("${service.name} isn't installed on this TV, or Lenny couldn't open it.");
    } else if (episode != null) {
      tell('Opening ${service.name}. Pick $episode there.');
    }
    return;
  }
  if (!context.mounted) return;
  if (website) {
    await PlusWebScreen.open(
        context,
        url: saved.url,
        title: saved.title,
        watchKey: saved.url,
        watchEpisode: episode,
      );
    return;
  }
  final query = Uri.encodeQueryComponent(
    '${saved.title}${episode == null ? '' : ' $episode'} watch online',
  );
  tell("Lenny doesn't know where ${saved.title} plays, so it's searching the web.");
  await PlusWebScreen.open(
    context,
    url: 'https://duckduckgo.com/?q=$query',
    title: saved.title,
  );
}

/// Lenny: a details page for a film or show saved from a streaming app or a
/// website, filled in from TMDB, or TVmaze for shows TMDB doesn't have.
class PlusSavedDetailsScreen extends StatefulWidget {
  const PlusSavedDetailsScreen({super.key, required this.url, this.preview});

  final String url;

  /// Lenny: a title that isn't saved yet, such as one from the Trending tab.
  /// The page shows it with a Save to Lenny button instead of Remove.
  final PlusSavedTitle? preview;

  static Future<void> open(
    BuildContext context,
    String url, {
    PlusSavedTitle? preview,
  }) => Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      builder: (_) => PlusSavedDetailsScreen(url: url, preview: preview),
    ),
  );

  /// Lenny: a film or show from a streaming service opens Lenny's own
  /// details page first; playing it is what goes to the service.
  static Future<void> openStreaming(
    BuildContext context, {
    required String name,
    required bool isShow,
    required String service,
    String? poster,
    int? year,
  }) {
    final key = PlusQuickSave.keyFor(
      name: name,
      type: isShow ? 'Series' : 'Movie',
      service: service,
    );
    return open(
      context,
      key,
      preview: PlusSavedTitle(
        url: key,
        title: name,
        kind: isShow ? PlusSavedKind.show : PlusSavedKind.film,
        poster: poster != null && poster.startsWith('http') ? poster : null,
        year: year,
        service: service,
      ),
    );
  }

  @override
  State<PlusSavedDetailsScreen> createState() => _PlusSavedDetailsScreenState();
}

class _Episode {
  const _Episode(
    this.label,
    this.name,
    this.about,
    this.date, {
    this.season,
    this.number,
    this.aired,
  });
  final String label;
  final String name;
  final String about;
  final String date;
  final int? season;
  final int? number;
  final DateTime? aired;
}

class _Person {
  const _Person(this.name, this.role, this.photo, [this.tmdbId]);
  final String name;
  final String role;
  final String? photo;
  final int? tmdbId;
}

class _Similar {
  const _Similar(this.title, this.poster, this.isShow, [this.tmdbId, this.year]);
  final String title;
  final String? poster;
  final bool isShow;
  final int? tmdbId;
  final int? year;
}

class _PlusSavedDetailsScreenState extends State<PlusSavedDetailsScreen> {
  static const _bg = Color(0xFF0B1C24);
  static final _tvmaze = Dio(
    BaseOptions(
      baseUrl: 'https://api.tvmaze.com',
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 10),
      validateStatus: (s) => s != null && s < 500,
    ),
  );

  PlusSavedTitle? _saved;
  bool _isSaved = false;
  // Lenny: the episodes opened from here, for ticks, and the last one.
  PlusWatchingEntry? _watching;
  bool _loading = true;
  final _scroll = ScrollController();

  String? _backdrop;
  String? _poster;
  String _title = '';
  int? _year;
  String? _age;
  String? _runtime;
  double? _stars;
  String _about = '';
  List<String> _genres = const [];
  List<_Person> _cast = const [];
  List<_Similar> _similar = const [];
  // Lenny: the cast member picked, and the titles they've been in.
  _Person? _person;
  List<_Similar>? _personTitles;
  String? _next;

  // Seasons: number to name, and the episodes of the one picked.
  int? _tmdbId;
  String? _trailer;
  String? _logo;
  int? _tvmazeId;
  List<(int, String)> _seasons = const [];
  int? _season;
  List<_Episode> _episodes = const [];
  bool _episodesLoading = false;

  ThemeMusicService? get _theme => GetIt.instance.isRegistered<ThemeMusicService>()
      ? GetIt.instance<ThemeMusicService>()
      : null;

  bool get _isShow => _saved?.kind == PlusSavedKind.show;

  @override
  void initState() {
    super.initState();
    _theme?.registerDetailScreen(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    _theme?.fadeOutAndStop();
    _theme?.unregisterDetailScreen(this);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final found0 = await PlusSaved.find(widget.url);
    final saved = found0 ?? widget.preview;
    if (!mounted) return;
    _isSaved = found0 != null;
    if (saved == null) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() {
      _saved = saved;
      _title = saved.title;
      _year = saved.year;
      _poster = saved.poster;
      _loading = true;
    });
    var found = false;
    try {
      found = await _fromTmdb(saved);
    } catch (e) {
      debugPrint('[PlusSavedDetails] TMDB: $e');
    }
    if (!found && saved.kind == PlusSavedKind.show) {
      try {
        await _fromTvmaze(saved);
      } catch (e) {
        debugPrint('[PlusSavedDetails] TVmaze: $e');
      }
    }
    _watching = await PlusWatching.entryFor(widget.url);
    if (mounted) setState(() => _loading = false);
    if (_seasons.isNotEmpty) {
      // The season of the episode last opened, else the newest.
      final last = RegExp(r'^S(\d+) ').firstMatch(_watching?.episode ?? '');
      final wanted = int.tryParse(last?.group(1) ?? '');
      final has = wanted != null && _seasons.any((x) => x.$1 == wanted);
      unawaited(_pickSeason(has ? wanted! : _seasons.last.$1));
    }
  }

  static String? _img(Object? path, String size) =>
      path is String && path.isNotEmpty ? '${PlusTmdb.imageBase}$size$path' : null;

  Future<bool> _fromTmdb(PlusSavedTitle saved) async {
    if (!PlusTmdb.instance.hasKey) return false;
    final show = saved.kind == PlusSavedKind.show;
    final hit = await PlusTmdb.instance.searchOne(
      saved.title,
      show: show,
      year: saved.year,
    );
    final id = (hit?['id'] as num?)?.toInt();
    if (id == null) return false;
    final d = await PlusTmdb.instance.fullDetails(id, show: show);
    if (d == null || !mounted) return false;
    final date = '${d['release_date'] ?? d['first_air_date'] ?? ''}';
    final minutes = show
        ? ((d['episode_run_time'] as List?)?.firstOrNull as num?)?.toInt()
        : (d['runtime'] as num?)?.toInt();
    String? age;
    if (show) {
      for (final r in (d['content_ratings'] as Map?)?['results'] as List? ?? const []) {
        if (r is Map && r['iso_3166_1'] == 'GB' && '${r['rating']}'.isNotEmpty) {
          age = '${r['rating']}';
        }
      }
    } else {
      for (final r in (d['release_dates'] as Map?)?['results'] as List? ?? const []) {
        if (r is Map && r['iso_3166_1'] == 'GB') {
          for (final x in r['release_dates'] as List? ?? const []) {
            if (x is Map && '${x['certification'] ?? ''}'.isNotEmpty) {
              age = '${x['certification']}';
              break;
            }
          }
        }
      }
    }
    final nextEp = d['next_episode_to_air'];
    final tvdb = ((d['external_ids'] as Map?)?['tvdb_id'] as num?)?.toInt();
    final trailer = PlusTmdb.trailerKey(d);
    setState(() {
      _tmdbId = id;
      _trailer = trailer;
      _logo = _img(PlusTmdb.logoPath(d), 'w500');
      _title = '${d['title'] ?? d['name'] ?? saved.title}';
      _year = date.length >= 4 ? int.tryParse(date.substring(0, 4)) : saved.year;
      _backdrop = _img(d['backdrop_path'], 'w1280');
      _poster = _img(d['poster_path'], 'w500') ?? saved.poster;
      _about = '${d['overview'] ?? ''}';
      _stars = (d['vote_average'] as num?)?.toDouble();
      _age = age;
      _runtime = minutes == null || minutes == 0 ? null : _duration(minutes);
      _genres = [
        for (final g in d['genres'] as List? ?? const [])
          if (g is Map && g['name'] is String) g['name'] as String,
      ];
      _cast = [
        for (final c in ((d['credits'] as Map?)?['cast'] as List? ?? const []).take(15))
          if (c is Map)
            _Person(
              '${c['name'] ?? ''}',
              '${c['character'] ?? ''}',
              _img(c['profile_path'], 'w185'),
              (c['id'] as num?)?.toInt(),
            ),
      ];
      // Lenny: Similar keeps to this title's genres.
      final genreIds = {
        for (final g in d['genres'] as List? ?? const [])
          if (g is Map && g['id'] is num) (g['id'] as num).toInt(),
      };
      final recs = [
        for (final r in ((d['recommendations'] as Map?)?['results'] as List? ?? const []))
          if (r is Map) r,
      ];
      bool sameGenre(Map r) =>
          genreIds.isEmpty ||
          (r['genre_ids'] as List? ?? const []).any((g) => genreIds.contains(g));
      final matching = recs.where(sameGenre).toList();
      _similar = [
        for (final r in (matching.isEmpty ? recs : matching).take(15))
          _Similar(
            '${r['title'] ?? r['name'] ?? ''}',
            _img(r['poster_path'], 'w342'),
            show,
            (r['id'] as num?)?.toInt(),
            int.tryParse('${r['release_date'] ?? r['first_air_date'] ?? ''}'.split('-').first),
          ),
      ];
      if (show) {
        _seasons = [
          for (final s in d['seasons'] as List? ?? const [])
            if (s is Map && (s['season_number'] as num? ?? 0) > 0)
              ((s['season_number'] as num).toInt(), '${s['name'] ?? 'Season ${s['season_number']}'}'),
        ];
        if (nextEp is Map) {
          _next = _nextLabel(
            DateTime.tryParse('${nextEp['air_date'] ?? ''}'),
            (nextEp['season_number'] as num?)?.toInt(),
            (nextEp['episode_number'] as num?)?.toInt(),
          );
        }
      }
    });
    if (show) {
      String? opening;
      for (final v in (d['videos'] as Map?)?['results'] as List? ?? const []) {
        if (v is Map &&
            v['site'] == 'YouTube' &&
            (v['type'] == 'Opening Credits' ||
                '${v['name'] ?? ''}'.toLowerCase().contains('theme'))) {
          opening = '${v['key']}';
          break;
        }
      }
      _playTheme(tvdb, opening: opening);
    }
    return true;
  }

  Future<void> _fromTvmaze(PlusSavedTitle saved) async {
    final res = await _tvmaze.get<dynamic>(
      '/singlesearch/shows?q=${Uri.encodeQueryComponent(saved.title)}'
      '&embed[]=cast&embed[]=seasons&embed[]=nextepisode',
    );
    final d = res.data;
    if (d is! Map || !mounted) return;
    final premiered = '${d['premiered'] ?? ''}';
    final embedded = d['_embedded'] is Map ? d['_embedded'] as Map : const {};
    final image = d['image'];
    final ep = embedded['nextepisode'];
    final tvdb = ((d['externals'] as Map?)?['thetvdb'] as num?)?.toInt();
    setState(() {
      _tvmazeId = (d['id'] as num?)?.toInt();
      _title = '${d['name'] ?? saved.title}';
      _year = premiered.length >= 4
          ? int.tryParse(premiered.substring(0, 4))
          : saved.year;
      _poster = image is Map
          ? (image['original'] ?? image['medium']) as String?
          : saved.poster;
      _about = '${d['summary'] ?? ''}'.replaceAll(RegExp('<[^>]*>'), '');
      _stars = ((d['rating'] as Map?)?['average'] as num?)?.toDouble();
      final minutes = (d['averageRuntime'] as num? ?? d['runtime'] as num?)?.toInt();
      _runtime = minutes == null || minutes == 0 ? null : _duration(minutes);
      _genres = [
        for (final g in d['genres'] as List? ?? const [])
          if (g is String) g,
      ];
      _cast = [
        for (final c in (embedded['cast'] as List? ?? const []).take(15))
          if (c is Map && c['person'] is Map)
            _Person(
              '${(c['person'] as Map)['name'] ?? ''}',
              '${(c['character'] as Map?)?['name'] ?? ''}',
              ((c['person'] as Map)['image'] as Map?)?['medium'] as String?,
            ),
      ];
      _seasons = [
        for (final s in embedded['seasons'] as List? ?? const [])
          if (s is Map && s['number'] is num)
            ((s['number'] as num).toInt(), 'Season ${s['number']}'),
      ];
      if (ep is Map) {
        _next = _nextLabel(
          DateTime.tryParse('${ep['airdate'] ?? ''}'),
          (ep['season'] as num?)?.toInt(),
          (ep['number'] as num?)?.toInt(),
        );
      }
    });
    _playTheme(tvdb);
  }

  /// Plex's theme tune collection, by the show's TheTVDB number. Shows it
  /// doesn't have, which is most streaming originals, play their opening
  /// titles from YouTube instead: TMDB's own link first, else a search.
  void _playTheme(int? tvdb, {String? opening}) {
    unawaited(() async {
      final key = 'lennysaved:${widget.url}';
      if (tvdb != null && tvdb > 0) {
        final url = 'https://tvthemes.plexapp.com/$tvdb.mp3';
        try {
          final r = await Dio().head<void>(
            url,
            options: Options(
              sendTimeout: const Duration(seconds: 6),
              receiveTimeout: const Duration(seconds: 6),
              validateStatus: (_) => true,
            ),
          );
          if ((r.statusCode ?? 0) < 400) {
            if (mounted) await _theme?.playForUrl(key, url);
            return;
          }
        } catch (_) {}
      }
      final videoId = opening ??
          await YouTubeStreamResolver.searchThemeSong(_title, year: _year);
      if (videoId == null || !mounted) return;
      final stream = await YouTubeStreamResolver.resolve(videoId);
      if (stream == null || !mounted) return;
      await _theme?.playForUrl(key, stream.url);
    }());
  }

  Future<void> _pickSeason(int number) async {
    setState(() {
      _season = number;
      _episodesLoading = true;
    });
    final episodes = <_Episode>[];
    try {
      if (_tmdbId != null) {
        final d = await PlusTmdb.instance.tvSeason(_tmdbId!, number);
        for (final e in d?['episodes'] as List? ?? const []) {
          if (e is! Map) continue;
          final aired = DateTime.tryParse('${e['air_date'] ?? ''}');
          episodes.add(
            _Episode(
              'S$number E${e['episode_number'] ?? ''}',
              '${e['name'] ?? ''}',
              '${e['overview'] ?? ''}',
              _date(aired),
              season: number,
              number: (e['episode_number'] as num?)?.toInt(),
              aired: aired,
            ),
          );
        }
      } else if (_tvmazeId != null) {
        final res = await _tvmaze.get<dynamic>('/shows/$_tvmazeId/episodes');
        for (final e in res.data is List ? res.data as List : const []) {
          if (e is! Map || e['season'] != number) continue;
          final aired = DateTime.tryParse('${e['airdate'] ?? ''}');
          episodes.add(
            _Episode(
              'S$number E${e['number'] ?? ''}',
              '${e['name'] ?? ''}',
              '${e['summary'] ?? ''}'.replaceAll(RegExp('<[^>]*>'), ''),
              _date(aired),
              season: number,
              number: (e['number'] as num?)?.toInt(),
              aired: aired,
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('[PlusSavedDetails] season $number: $e');
    }
    if (!mounted || _season != number) return;
    setState(() {
      _episodes = episodes;
      _episodesLoading = false;
    });
  }

  static String _duration(int minutes) => minutes >= 60
      ? '${minutes ~/ 60}h ${minutes % 60}m'
      : '${minutes}m';

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static String _date(DateTime? d) =>
      d == null ? '' : '${d.day} ${_months[d.month - 1]} ${d.year}';

  static String? _nextLabel(DateTime? date, int? season, int? episode) {
    if (date == null) return null;
    final ep = season == null || episode == null ? '' : ' (S$season E$episode)';
    return 'Next episode ${_date(date)}$ep';
  }

  Future<void> _rename() async {
    await plusRenameSaved(context, url: widget.url);
    if (!mounted) return;
    _theme?.stop();
    await _load();
  }

  Future<void> _remove() async {
    final gone = await plusAskToRemove(context, url: widget.url);
    if (!gone || !mounted) return;
    // A trending title stays open, now with Save again.
    if (widget.preview != null) {
      setState(() => _isSaved = false);
    } else {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _save(PlusSavedTitle saved) async {
    await PlusQuickSave.add(
      context,
      name: saved.title,
      type: saved.kind == PlusSavedKind.show ? 'Series' : 'Movie',
      poster: saved.poster,
      year: saved.year,
      service: saved.service,
    );
    final now = await PlusSaved.find(widget.url);
    if (mounted) setState(() => _isSaved = now != null);
  }

  String get _wherePlays {
    final saved = _saved;
    if (saved == null) return '';
    if (saved.service != null) return 'Plays on ${saved.service}';
    final host = Uri.tryParse(saved.url)?.host.replaceFirst('www.', '') ?? '';
    return host.isEmpty ? 'Plays on the web' : 'Plays on $host';
  }

  @override
  Widget build(BuildContext context) {
    final saved = _saved;
    return Scaffold(
      backgroundColor: _bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_backdrop != null)
            Positioned(
              top: 0,
              right: 0,
              width: MediaQuery.sizeOf(context).width * 0.7,
              height: MediaQuery.sizeOf(context).height * 0.75,
              child: Image.network(
                _backdrop!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [_bg, Color(0xCC0B1C24), Color(0x000B1C24)],
                stops: [0.3, 0.55, 0.85],
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [_bg, Color(0x000B1C24)],
                stops: [0.3, 0.7],
              ),
            ),
          ),
          if (saved == null)
            const Center(child: CircularProgressIndicator())
          else
            FocusTraversalGroup(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(64, 48, 64, 48),
                children: [
                  _header(saved),
                  const SizedBox(height: 28),
                  _buttons(saved),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.only(top: 24),
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                  if (_isShow && _seasons.isNotEmpty) ..._seasonSection(),
                  if (_cast.isNotEmpty) ...[
                    _heading('Cast'),
                    _row([for (final p in _cast) _personCard(p)], 210),
                  ],
                  if (_person != null) ...[
                    _heading('More with ${_person!.name}'),
                    if (_personTitles == null)
                      const SizedBox(
                        height: 270,
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_personTitles!.isEmpty)
                      const SizedBox(
                        height: 60,
                        child: Text(
                          'Nothing else found for them.',
                          style: TextStyle(color: Colors.white60, fontSize: 16),
                        ),
                      )
                    else
                      _row(
                        [for (final t in _personTitles!) _personTitleCard(t)],
                        270,
                      ),
                  ],
                  if (_similar.isNotEmpty) ...[
                    _heading('Similar'),
                    _row([for (final s in _similar) _similarCard(s)], 270),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _header(PlusSavedTitle saved) {
    final facts = [
      if (_year != null) '$_year',
      ?_age,
      ?_runtime,
      if (_stars != null && _stars! > 0) '★ ${_stars!.toStringAsFixed(1)}',
      if (_genres.isNotEmpty) _genres.take(3).join(', '),
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            width: 180,
            height: 270,
            child: _poster == null
                ? const ColoredBox(
                    color: Color(0xFF1C2E38),
                    child: Icon(Icons.movie_outlined, color: Colors.white38, size: 48),
                  )
                : Image.network(
                    _poster!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF1C2E38)),
                  ),
          ),
        ),
        const SizedBox(width: 36),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Lenny: the title's own logo when TMDB has one.
              if (_logo != null)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520, maxHeight: 140),
                  child: Image.network(
                    _logo!,
                    fit: BoxFit.contain,
                    alignment: Alignment.centerLeft,
                    semanticLabel: _title,
                    errorBuilder: (_, _, _) => Text(
                _title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 44,
                  fontWeight: FontWeight.w800,
                  height: 1.05,
                ),
              ),
                  ),
                )
              else
              Text(
                _title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 44,
                  fontWeight: FontWeight.w800,
                  height: 1.05,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                facts.join('  ·  '),
                style: const TextStyle(color: Color(0xFFDFE7EC), fontSize: 17),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    saved.service == null ? Icons.public : Icons.play_circle_outline,
                    color: Colors.white70,
                    size: 18,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _wherePlays,
                    style: const TextStyle(color: Colors.white70, fontSize: 15),
                  ),
                ],
              ),
              if (_next != null) ...[
                const SizedBox(height: 6),
                Text(
                  _next!,
                  style: const TextStyle(
                    color: Color(0xFFF0B46A),
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Text(
                _about.isEmpty && !_loading
                    ? "Lenny couldn't find details for this title. Try Rename and find details."
                    : _about,
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFFEEF2F4), fontSize: 17, height: 1.45),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // The buttons sit under the title, so focusing them brings the whole top
  // of the page back into view.
  void _toTop() {
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    }
  }

  void _playTrailer() {
    final key = _trailer;
    if (key == null) return;
    _theme?.stop();
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TrailerPlayerScreen(videoId: key),
        ),
      ),
    );
  }

  Widget _buttons(PlusSavedTitle saved) => Wrap(
    spacing: 14,
    runSpacing: 12,
    children: [
      _PillButton(
        autofocus: true,
        primary: true,
        icon: Icons.play_arrow_rounded,
        label: 'Play',
        onFocus: _toTop,
        onPressed: () => unawaited(plusPlaySaved(context, saved)),
      ),
      if (_trailer != null)
        _PillButton(
          icon: Icons.movie_outlined,
          label: 'Trailer',
          onFocus: _toTop,
          onPressed: _playTrailer,
        ),
      if (!_isSaved)
        _PillButton(
          icon: Icons.add_rounded,
          label: 'Save to Lenny',
          onFocus: _toTop,
          onPressed: () => unawaited(_save(saved)),
        ),
      if (_isSaved) ...[
        _PillButton(
          icon: Icons.edit_outlined,
          label: 'Rename and find details',
          onFocus: _toTop,
          onPressed: () => unawaited(_rename()),
        ),
        _PillButton(
          icon: Icons.delete_outline,
          label: 'Remove from Lenny',
          onFocus: _toTop,
          onPressed: () => unawaited(_remove()),
        ),
      ],
    ],
  );

  List<Widget> _seasonSection() => [
    _heading('Episodes'),
    Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final (number, name) in _seasons)
          _PillButton(
            label: name,
            selected: number == _season,
            onPressed: () => unawaited(_pickSeason(number)),
          ),
        // Lenny: oldest or newest first, remembered for every show.
        _PillButton(
          label: PlusEpisodeOrder.newestFirst.value ? '↓ Newest first' : '↑ Oldest first',
          selected: false,
          onPressed: () async {
            await PlusEpisodeOrder.set(!PlusEpisodeOrder.newestFirst.value);
            if (mounted) setState(() {});
          },
        ),
      ],
    ),
    const SizedBox(height: 14),
    if (_episodesLoading)
      const Padding(
        padding: EdgeInsets.all(12),
        child: LinearProgressIndicator(minHeight: 2),
      )
    else
      for (final e in PlusEpisodeOrder.sorted(_episodes)) _episodeTile(e),
  ];

  /// Lenny: a show saved from a website opens the episode on the site, when
  /// the page links to it; one from an app opens the app.
  void _playEpisode(_Episode e) {
    final saved = _saved;
    if (saved == null) return;
    // Saved from a website: the site, even when it's also a service's site.
    if (saved.url.startsWith('http')) {
      if (_isSaved) {
        unawaited(
          PlusWatching.opened(saved, episode: e.label, episodeName: e.name)
              .then((_) async {
                final w = await PlusWatching.entryFor(widget.url);
                if (mounted) setState(() => _watching = w);
              }),
        );
      }
      // Lenny: the episode after this one, for the Up next card near the
      // end, when it has aired.
      final at = _episodes.indexOf(e);
      final next = at >= 0 && at + 1 < _episodes.length ? _episodes[at + 1] : null;
      final nextReady = next != null &&
          (next.aired == null || !next.aired!.isAfter(DateTime.now()));
      unawaited(
        PlusWebScreen.open(
          context,
          url: saved.url,
          title: '${saved.title} ${e.label}',
          findEpisode: PlusEpisodeHint(
            season: e.season,
            number: e.number,
            name: e.name,
            aired: e.aired,
          ),
          watchKey: _isSaved ? saved.url : null,
          watchEpisode: e.label,
          nextLabel: nextReady
              ? '${next.label}${next.name.isEmpty ? '' : ' · ${next.name}'}'
              : null,
          onPlayNext: nextReady
              ? () {
                  if (mounted) _playEpisode(next);
                }
              : null,
        ),
      );
    } else {
      unawaited(
        plusPlaySaved(context, saved, episode: e.label).then((_) async {
          final w = await PlusWatching.entryFor(widget.url);
          if (mounted) setState(() => _watching = w);
        }),
      );
    }
  }

  Widget _episodeTile(_Episode e) => _Focusable(
    radius: 14,
    onPressed: () => _playEpisode(e),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(
              e.label,
              style: const TextStyle(color: Colors.white70, fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.name,
                  style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
                ),
                if (e.about.isNotEmpty)
                  Text(
                    e.about,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xFFB8C4CA), fontSize: 14),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (_watching?.episode == e.label)
            const Padding(
              padding: EdgeInsets.only(right: 10),
              child: Text(
                'Last opened',
                style: TextStyle(
                  color: Color(0xFFF0B46A),
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            )
          else if (_watching?.opened.contains(e.label) ?? false)
            const Padding(
              padding: EdgeInsets.only(right: 10),
              child: Icon(Icons.check_circle, color: Color(0xFF7ED98F), size: 20),
            ),
          Text(e.date, style: const TextStyle(color: Colors.white54, fontSize: 14)),
        ],
      ),
    ),
  );

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 34, bottom: 14),
    child: Text(
      text,
      style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w700),
    ),
  );

  Widget _row(List<Widget> children, double height) => SizedBox(
    height: height,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      itemCount: children.length,
      separatorBuilder: (_, _) => const SizedBox(width: 16),
      itemBuilder: (_, i) => children[i],
    ),
  );

  /// Lenny: OK on a cast member opens their actor page.
  Future<void> _showPerson(_Person p) async {
    await PlusPersonScreen.open(context, name: p.name, tmdbId: p.tmdbId, photo: p.photo);
  }

  Widget _personTitleCard(_Similar s) => _Focusable(
    radius: 14,
    // OK opens its own details page, with Play, Trailer and Save there.
    onPressed: () {
      // Not a website, so Play looks up which UK service has it.
      final url = 'tmdb:${s.isShow ? 'tv' : 'movie'}:${s.tmdbId}';
      unawaited(
        PlusSavedDetailsScreen.open(
          context,
          url,
          preview: PlusSavedTitle(
            url: url,
            title: s.title,
            kind: s.isShow ? PlusSavedKind.show : PlusSavedKind.film,
            poster: s.poster,
            year: s.year,
          ),
        ),
      );
    },
    child: _posterTile(s),
  );

  Widget _posterTile(_Similar s) => SizedBox(
    width: 160,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 160,
            height: 225,
            child: s.poster == null
                ? const ColoredBox(color: Color(0xFF1C2E38))
                : Image.network(s.poster!, fit: BoxFit.cover),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          s.year == null ? s.title : '${s.title} (${s.year})',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 14),
        ),
      ],
    ),
  );

  Widget _personCard(_Person p) => _Focusable(
    radius: 14,
    onPressed: () => unawaited(_showPerson(p)),
    child: SizedBox(
      width: 130,
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 130,
              height: 140,
              child: p.photo == null
                  ? const ColoredBox(
                      color: Color(0xFF1C2E38),
                      child: Icon(Icons.person, color: Colors.white38, size: 48),
                    )
                  : Image.network(p.photo!, fit: BoxFit.cover),
            ),
          ),
          const SizedBox(height: 6),
          Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
          Text(p.role, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white60, fontSize: 12)),
        ],
      ),
    ),
  );

  Widget _similarCard(_Similar s) => s.tmdbId != null
      // Lenny: OK opens the title's own details page, with Play, Trailer and
      // Save to Lenny there.
      ? _personTitleCard(s)
      : _Focusable(
    radius: 14,
    onPressed: () => unawaited(
      plusAskToSave(
        context,
        url: 'https://www.themoviedb.org/search?query=${Uri.encodeQueryComponent(s.title)}',
        title: s.title,
        poster: s.poster,
        onlyKind: s.isShow ? PlusSavedKind.show : PlusSavedKind.film,
      ),
    ),
    child: SizedBox(
      width: 160,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 160,
              height: 225,
              child: s.poster == null
                  ? const ColoredBox(color: Color(0xFF1C2E38))
                  : Image.network(s.poster!, fit: BoxFit.cover),
            ),
          ),
          const SizedBox(height: 6),
          Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 14)),
        ],
      ),
    ),
  );
}

/// A rounded button that lights up white when focused, in the Glass style.
class _PillButton extends StatelessWidget {
  const _PillButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.autofocus = false,
    this.primary = false,
    this.selected = false,
    this.onFocus,
  });

  final VoidCallback? onFocus;
  final String label;
  final IconData? icon;
  final VoidCallback onPressed;
  final bool autofocus;
  final bool primary;
  final bool selected;

  @override
  Widget build(BuildContext context) => _Focusable(
    autofocus: autofocus,
    radius: 999,
    onPressed: onPressed,
    onFocus: onFocus,
    builder: (focused) {
      final light = focused || primary || selected;
      final ink = light ? const Color(0xFF0B1C24) : Colors.white;
      return AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 13),
        decoration: BoxDecoration(
          color: focused
              ? Colors.white
              : light
                  ? const Color(0xFFE6E2E6)
                  : const Color(0xB8141E26),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, color: ink, size: 22),
              const SizedBox(width: 8),
            ],
            Text(
              label,
              style: TextStyle(color: ink, fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      );
    },
  );
}

/// Something the remote can land on: OK presses it, and it shows a white
/// outline while focused.
class _Focusable extends StatefulWidget {
  const _Focusable({
    required this.onPressed,
    this.child,
    this.builder,
    this.radius = 12,
    this.autofocus = false,
    this.onFocus,
  });

  final VoidCallback? onFocus;
  final VoidCallback onPressed;
  final Widget? child;
  final Widget Function(bool focused)? builder;
  final double radius;
  final bool autofocus;

  @override
  State<_Focusable> createState() => _FocusableState();
}

class _FocusableState extends State<_Focusable> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: widget.autofocus,
    onFocusChange: (f) {
      setState(() => _focused = f);
      if (f && widget.onFocus != null) {
        widget.onFocus!();
      } else if (f) {
        Scrollable.ensureVisible(
          context,
          alignment: 0.3,
          duration: const Duration(milliseconds: 160),
        );
      }
    },
    onKeyEvent: (node, event) {
      if (event is KeyDownEvent &&
          (event.logicalKey == LogicalKeyboardKey.select ||
              event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.numpadEnter ||
              event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
        widget.onPressed();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: GestureDetector(
      onTap: widget.onPressed,
      child: widget.builder != null
          ? widget.builder!(_focused)
          : AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(widget.radius),
                border: Border.all(
                  color: _focused ? Colors.white : Colors.transparent,
                  width: 2,
                ),
                color: _focused ? Colors.white.withValues(alpha: 0.08) : null,
              ),
              child: widget.child,
            ),
    ),
  );
}
