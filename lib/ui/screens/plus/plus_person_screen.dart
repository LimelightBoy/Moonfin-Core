import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../data/models/aggregated_item.dart';
import '../../../data/services/plus_notify.dart';
import '../../../data/services/plus_saved.dart';
import '../../../data/services/plus_tmdb.dart';
import '../../navigation/destinations.dart';
import '../../widgets/plus/lenny_glass.dart';
import 'plus_saved_details_screen.dart';

/// Lenny: an actor's page, like a streaming app's. Their photo, details and
/// biography down the left; Overview, Filmography, Awards, Photos and Worked
/// with on the right. Everything comes from one TMDB call (kept for six
/// hours), pictures load as they come on screen, and Awards and Worked with
/// are only fetched if you open them.
class PlusPersonScreen extends StatefulWidget {
  const PlusPersonScreen({
    super.key,
    required this.name,
    this.tmdbId,
    this.photo,
    this.library = const [],
  });

  final String name;
  final int? tmdbId;
  final String? photo;

  /// Titles of theirs on your Plex, so those tiles play from there.
  final List<AggregatedItem> library;

  static Future<void> open(
    BuildContext context, {
    required String name,
    int? tmdbId,
    String? photo,
    List<AggregatedItem> library = const [],
  }) => Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      builder: (_) => PlusPersonScreen(
        name: name,
        tmdbId: tmdbId,
        photo: photo,
        library: library,
      ),
    ),
  );

  @override
  State<PlusPersonScreen> createState() => _PlusPersonScreenState();
}

class _Credit {
  _Credit({
    required this.id,
    required this.isShow,
    required this.title,
    required this.role,
    this.poster,
    this.backdrop,
    this.date,
    this.rating,
    this.votes = 0,
    this.popularity = 0,
  });

  final int id;
  final bool isShow;
  final String title;
  final String role;
  final String? poster;
  final String? backdrop;
  final DateTime? date;
  final double? rating;
  final int votes;
  final double popularity;

  int? get year => date?.year;
}

class _Award {
  const _Award(this.name, this.year, this.forWork, this.won);
  final String name;
  final int? year;
  final String? forWork;
  final bool won;
}

class _CoStar {
  _CoStar(this.id, this.name, this.photo);
  final int id;
  final String name;
  final String? photo;
  int together = 0;
}

enum _Tab { overview, filmography, awards, photos, workedWith }

enum _Filter { all, films, shows }

enum _Sort { newest, oldest, rating, popular }

class _PlusPersonScreenState extends State<PlusPersonScreen> {
  static String? _img(Object? path, String size) =>
      path is String && path.isNotEmpty ? 'https://image.tmdb.org/t/p/$size$path' : null;

  bool _loading = true;
  int? _id;
  Map<String, dynamic>? _person;
  List<_Credit> _credits = const [];
  List<String> _photos = const [];
  _Tab _tab = _Tab.overview;
  _Filter _filter = _Filter.all;
  _Sort _sort = _Sort.newest;
  bool _bioOpen = false;
  bool _following = false;

  List<_Award>? _awards;
  bool _awardsFailed = false;
  List<_CoStar>? _coStars;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final tmdb = PlusTmdb.instance;
    var id = widget.tmdbId;
    if (id == null) {
      final found = await tmdb.fetch('/search/person', {'query': widget.name});
      final results = [
        for (final r in (found?['results'] as List?) ?? const [])
          if (r is Map) r,
      ];
      // Prefer an actor of that exact name, then anyone of that name.
      final exact = results.where(
        (r) => '${r['name']}'.toLowerCase() == widget.name.toLowerCase(),
      );
      final pick = exact.where((r) => r['known_for_department'] == 'Acting').firstOrNull ??
          exact.firstOrNull ??
          results.firstOrNull;
      id = (pick?['id'] as num?)?.toInt();
    }
    if (id == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final d = await tmdb.fetch('/person/$id', {
      'language': 'en-GB',
      'append_to_response': 'combined_credits,images,external_ids',
    });
    final following = await PlusNotify.isFollowing(id);
    if (!mounted) return;
    setState(() {
      _id = id;
      _person = d;
      _credits = _readCredits(d);
      _photos = [
        for (final p in ((d?['images'] as Map?)?['profiles'] as List?) ?? const [])
          if (p is Map && _img(p['file_path'], 'w342') != null) _img(p['file_path'], 'w342')!,
      ];
      _following = following;
      _loading = false;
    });
  }

  List<_Credit> _readCredits(Map<String, dynamic>? d) {
    final credits = (d?['combined_credits'] as Map?) ?? const {};
    final out = <String, _Credit>{};
    void add(Map c, String role) {
      final media = c['media_type'];
      if (media != 'movie' && media != 'tv') return;
      // Talk shows, news and awards nights aren't what they're known for.
      final genres = (c['genre_ids'] as List?) ?? const [];
      if (genres.any((g) => g == 10767 || g == 10763)) return;
      final id = (c['id'] as num?)?.toInt();
      final title = '${c['title'] ?? c['name'] ?? ''}';
      if (id == null || title.isEmpty) return;
      final key = '$media:$id';
      final had = out[key];
      if (had != null) {
        // Acted in it and directed it: both, once.
        if (role.isNotEmpty && !had.role.contains(role)) {
          out[key] = _Credit(
            id: had.id,
            isShow: had.isShow,
            title: had.title,
            role: had.role.isEmpty ? role : '${had.role} · $role',
            poster: had.poster,
            backdrop: had.backdrop,
            date: had.date,
            rating: had.rating,
            votes: had.votes,
            popularity: had.popularity,
          );
        }
        return;
      }
      final date = DateTime.tryParse('${c['release_date'] ?? c['first_air_date'] ?? ''}');
      final votes = (c['vote_count'] as num?)?.toInt() ?? 0;
      final rating = (c['vote_average'] as num?)?.toDouble();
      out[key] = _Credit(
        id: id,
        isShow: media == 'tv',
        title: title,
        role: role,
        poster: _img(c['poster_path'], 'w342'),
        backdrop: _img(c['backdrop_path'], 'w1280'),
        date: date,
        rating: votes >= 20 && (rating ?? 0) > 0 ? rating : null,
        votes: votes,
        popularity: (c['popularity'] as num?)?.toDouble() ?? 0,
      );
    }

    for (final c in (credits['cast'] as List?) ?? const []) {
      if (c is Map) add(c, '${c['character'] ?? ''}'.trim());
    }
    const jobs = {'Director', 'Producer', 'Executive Producer', 'Screenplay', 'Writer', 'Creator'};
    for (final c in (credits['crew'] as List?) ?? const []) {
      if (c is Map && jobs.contains(c['job'])) add(c, '${c['job']}');
    }
    return out.values.toList();
  }

  // ---- What's shown -------------------------------------------------------

  List<_Credit> get _knownFor {
    final list = [..._credits.where((c) => c.poster != null && c.date != null)]
      ..sort((a, b) => b.votes.compareTo(a.votes));
    return list.take(10).toList();
  }

  List<_Credit> get _filmography {
    final list = _credits.where((c) {
      if (c.poster == null) return false;
      return switch (_filter) {
        _Filter.all => true,
        _Filter.films => !c.isShow,
        _Filter.shows => c.isShow,
      };
    }).toList();
    int byDate(_Credit a, _Credit b) {
      final ad = a.date, bd = b.date;
      if (ad == null && bd == null) return 0;
      if (ad == null) return 1;
      if (bd == null) return -1;
      return bd.compareTo(ad);
    }

    switch (_sort) {
      case _Sort.newest:
        list.sort(byDate);
      case _Sort.oldest:
        list.sort((a, b) => -byDate(a, b));
      case _Sort.rating:
        list.sort((a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0));
      case _Sort.popular:
        list.sort((a, b) => b.votes.compareTo(a.votes));
    }
    return list;
  }

  String? get _roles {
    final d = _person;
    if (d == null) return null;
    final out = <String>[];
    if (_credits.any((c) => !c.role.contains('Director') && !c.role.contains('Producer') && !c.role.contains('Writer'))) {
      out.add(d['gender'] == 1 ? 'Actress' : 'Actor');
    }
    int count(String job) => _credits.where((c) => c.role.contains(job)).length;
    if (count('Director') >= 2) out.add('Director');
    if (count('Producer') >= 3) out.add('Producer');
    if (count('Writer') + count('Screenplay') >= 2) out.add('Writer');
    return out.isEmpty ? null : out.join('  •  ');
  }

  AggregatedItem? _onPlex(_Credit c) {
    final title = c.title.toLowerCase();
    AggregatedItem? loose;
    for (final item in widget.library) {
      if (item.name.toLowerCase() != title) continue;
      if ((item.type == 'Series') != c.isShow) continue;
      if (item.productionYear == null || c.year == null) {
        loose ??= item;
        continue;
      }
      if ((item.productionYear! - c.year!).abs() <= 1) return item;
    }
    return loose;
  }

  void _openCredit(_Credit c) {
    final plex = _onPlex(c);
    if (plex != null) {
      // Plex's own page for it, with Play.
      context.push(Destinations.item(plex.id, serverId: plex.serverId));
      return;
    }
    final url = 'tmdb:${c.isShow ? 'tv' : 'movie'}:${c.id}';
    unawaited(
      PlusSavedDetailsScreen.open(
        context,
        url,
        preview: PlusSavedTitle(
          url: url,
          title: c.title,
          kind: c.isShow ? PlusSavedKind.show : PlusSavedKind.film,
          poster: c.poster,
          year: c.year,
        ),
      ),
    );
  }

  // ---- Awards and Worked with, only when opened -----------------------------

  Future<void> _loadAwards() async {
    if (_awards != null) return;
    final qid = (_person?['external_ids'] as Map?)?['wikidata_id'];
    if (qid is! String || !RegExp(r'^Q\d+$').hasMatch(qid)) {
      setState(() => _awards = const []);
      return;
    }
    final query = '''
SELECT ?awardLabel ?year ?forLabel ?won WHERE {
  { wd:$qid p:P166 ?st . ?st ps:P166 ?award . BIND(true AS ?won) }
  UNION
  { wd:$qid p:P1411 ?st . ?st ps:P1411 ?award . BIND(false AS ?won) }
  OPTIONAL { ?st pq:P585 ?date . BIND(YEAR(?date) AS ?year) }
  OPTIONAL { ?st pq:P1686 ?for . }
  SERVICE wikibase:label { bd:serviceParam wikibase:language "en". }
}''';
    try {
      final r = await Dio().get<dynamic>(
        'https://query.wikidata.org/sparql',
        queryParameters: {'query': query, 'format': 'json'},
        options: Options(
          headers: {
            'Accept': 'application/sparql-results+json',
            'User-Agent': 'Lenny/1.0 (TV app)',
          },
          receiveTimeout: const Duration(seconds: 20),
        ),
      );
      final rows = (((r.data as Map?)?['results'] as Map?)?['bindings'] as List?) ?? const [];
      String? v(Map row, String k) => (row[k] as Map?)?['value'] as String?;
      final seen = <String>{};
      final list = <_Award>[];
      for (final row in rows) {
        if (row is! Map) continue;
        final name = v(row, 'awardLabel');
        // Wikidata gives a bare "Q123" when an award has no English name.
        if (name == null || RegExp(r'^Q\d+$').hasMatch(name)) continue;
        final year = int.tryParse(v(row, 'year') ?? '');
        var forWork = v(row, 'forLabel');
        if (forWork != null && RegExp(r'^Q\d+$').hasMatch(forWork)) forWork = null;
        final won = v(row, 'won') == 'true';
        if (!seen.add('$name|$year|$forWork|$won')) continue;
        list.add(_Award(name, year, forWork, won));
      }
      list.sort((a, b) {
        final y = (b.year ?? 0).compareTo(a.year ?? 0);
        if (y != 0) return y;
        return a.won == b.won ? 0 : (a.won ? -1 : 1);
      });
      if (mounted) setState(() => _awards = list);
    } catch (_) {
      if (mounted) {
        setState(() {
          _awards = const [];
          _awardsFailed = true;
        });
      }
    }
  }

  Future<void> _loadCoStars() async {
    if (_coStars != null || _id == null) return;
    final counts = <int, _CoStar>{};
    final top = _knownFor.take(5).toList();
    await Future.wait([
      for (final c in top)
        PlusTmdb.instance
            .fetch('/${c.isShow ? 'tv' : 'movie'}/${c.id}/${c.isShow ? 'aggregate_credits' : 'credits'}')
            .then((d) {
          for (final p in ((d?['cast'] as List?) ?? const []).take(20)) {
            if (p is! Map) continue;
            final pid = (p['id'] as num?)?.toInt();
            if (pid == null || pid == _id) continue;
            final star = counts.putIfAbsent(
              pid,
              () => _CoStar(pid, '${p['name'] ?? ''}', _img(p['profile_path'], 'w185')),
            );
            star.together++;
          }
        }),
    ]);
    final list = counts.values.where((s) => s.photo != null && s.name.isNotEmpty).toList()
      ..sort((a, b) => b.together.compareTo(a.together));
    if (mounted) setState(() => _coStars = list.take(18).toList());
  }

  Future<void> _toggleFollow() async {
    final id = _id;
    if (id == null) return;
    final now = await PlusNotify.setFollowing(
      id,
      '${_person?['name'] ?? widget.name}',
      !_following,
    );
    if (!mounted) return;
    setState(() => _following = now);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          now
              ? "Following. You'll get a phone alert when they have something new out."
              : 'Unfollowed.',
        ),
      ),
    );
  }

  void _pickTab(_Tab t) {
    setState(() => _tab = t);
    if (t == _Tab.awards) unawaited(_loadAwards());
    if (t == _Tab.workedWith) unawaited(_loadCoStars());
  }

  // ---- Drawing ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final d = _person;
    final name = '${d?['name'] ?? widget.name}';
    final backdrop = _knownFor.where((c) => c.backdrop != null).firstOrNull?.backdrop;
    final photo = _img(d?['profile_path'], 'h632') ?? widget.photo;

    return Scaffold(
      backgroundColor: const Color(0xFF0B0D12),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // A big picture from their best-known film, faded into the dark.
          // No blur, so it costs nothing on the Fire Stick.
          if (backdrop != null)
            Positioned(
              top: 0,
              right: 0,
              width: MediaQuery.sizeOf(context).width * 0.72,
              height: MediaQuery.sizeOf(context).height * 0.62,
              child: ShaderMask(
                shaderCallback: (r) => const LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [Colors.transparent, Colors.black],
                  stops: [0, 0.45],
                ).createShader(r),
                blendMode: BlendMode.dstIn,
                child: ShaderMask(
                  shaderCallback: (r) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.black, Colors.transparent],
                    stops: [0.35, 1],
                  ).createShader(r),
                  blendMode: BlendMode.dstIn,
                  child: Opacity(
                    opacity: 0.55,
                    child: Image.network(backdrop, fit: BoxFit.cover),
                  ),
                ),
              ),
            ),
          if (_loading)
            const Center(child: CircularProgressIndicator(color: Colors.white))
          else if (d == null)
            Center(
              child: Text(
                "Couldn't find $name on TMDB.",
                style: const TextStyle(color: Colors.white70, fontSize: 18),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(48, 36, 48, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 380,
                    child: FocusTraversalGroup(child: _leftColumn(name, photo, d)),
                  ),
                  const SizedBox(width: 36),
                  Expanded(child: FocusTraversalGroup(child: _rightColumn())),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _leftColumn(String name, String? photo, Map<String, dynamic> d) {
    final born = DateTime.tryParse('${d['birthday'] ?? ''}');
    final died = DateTime.tryParse('${d['deathday'] ?? ''}');
    String fmt(DateTime t) {
      const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      return '${t.day} ${m[t.month - 1]} ${t.year}';
    }

    int age(DateTime from, DateTime to) =>
        to.year - from.year - ((to.month < from.month || (to.month == from.month && to.day < from.day)) ? 1 : 0);
    final years = [for (final c in _credits) ?c.year]..sort();
    final bio = '${d['biography'] ?? ''}'.trim();

    return ListView(
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: SizedBox(
                width: 130,
                height: 160,
                child: photo == null
                    ? const ColoredBox(
                        color: Color(0xFF1C2230),
                        child: Icon(Icons.person, color: Colors.white38, size: 56),
                      )
                    : Image.network(photo, fit: BoxFit.cover),
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (_roles != null) ...[
                    const SizedBox(height: 6),
                    Text(_roles!, style: const TextStyle(color: LennyGlass.softText, fontSize: 14)),
                  ],
                  const SizedBox(height: 14),
                  _Press(
                    autofocus: true,
                    onPressed: _toggleFollow,
                    builder: (focused) => _pill(
                      focused || !_following,
                      _following ? Icons.check_rounded : Icons.add_rounded,
                      _following ? 'Following' : 'Follow',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        LennyGlassBox(
          radius: 16,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: Column(
            children: [
              if (born != null)
                _fact(
                  Icons.cake_outlined,
                  'Born',
                  died == null ? '${fmt(born)} (${age(born, DateTime.now())} years)' : fmt(born),
                ),
              if (died != null) _fact(Icons.spa_outlined, 'Died', '${fmt(died)} (aged ${age(born ?? died, died)})'),
              if ('${d['place_of_birth'] ?? ''}'.isNotEmpty)
                _fact(Icons.place_outlined, 'Birthplace', '${d['place_of_birth']}'),
              _fact(
                Icons.movie_outlined,
                'Credits',
                years.isEmpty ? '${_credits.length} titles' : '${_credits.length} titles  •  since ${years.first}',
              ),
            ],
          ),
        ),
        if (bio.isNotEmpty) ...[
          const SizedBox(height: 16),
          LennyGlassBox(
            radius: 16,
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Biography',
                  style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  bio,
                  maxLines: _bioOpen ? null : 6,
                  overflow: _bioOpen ? null : TextOverflow.ellipsis,
                  style: const TextStyle(color: LennyGlass.softText, fontSize: 14, height: 1.45),
                ),
                const SizedBox(height: 10),
                _Press(
                  onPressed: () => setState(() => _bioOpen = !_bioOpen),
                  builder: (focused) => _pill(
                    focused,
                    _bioOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                    _bioOpen ? 'Read less' : 'Read more',
                    small: true,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _fact(IconData icon, String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 17, color: Colors.white60),
        const SizedBox(width: 10),
        SizedBox(
          width: 92,
          child: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 14)),
        ),
        Expanded(
          child: Text(value, style: const TextStyle(color: Colors.white, fontSize: 14)),
        ),
      ],
    ),
  );

  Widget _pill(bool chosen, IconData? icon, String text, {bool small = false}) => AnimatedContainer(
    duration: const Duration(milliseconds: 120),
    padding: EdgeInsets.symmetric(horizontal: small ? 12 : 16, vertical: small ? 6 : 8),
    decoration: BoxDecoration(
      color: chosen ? LennyGlass.chosen : LennyGlass.idle,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: LennyGlass.edge),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: small ? 16 : 18, color: chosen ? LennyGlass.onChosen : LennyGlass.text),
          const SizedBox(width: 6),
        ],
        Text(
          text,
          style: TextStyle(
            color: chosen ? LennyGlass.onChosen : LennyGlass.text,
            fontSize: small ? 13 : 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );

  Widget _rightColumn() {
    const labels = {
      _Tab.overview: 'Overview',
      _Tab.filmography: 'Filmography',
      _Tab.awards: 'Awards',
      _Tab.photos: 'Photos',
      _Tab.workedWith: 'Worked with',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 108),
        LennyGlassBox(
          radius: 999,
          blur: 8,
          padding: const EdgeInsets.all(4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final t in _Tab.values)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: _Press(
                    // Moving onto a tab opens it, like a TV app's tabs.
                    onFocus: () => _pickTab(t),
                    onPressed: () => _pickTab(t),
                    builder: (focused) => AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: _tab == t
                            ? LennyGlass.chosen
                            : (focused ? LennyGlass.idle : Colors.transparent),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        labels[t]!,
                        style: TextStyle(
                          color: _tab == t ? LennyGlass.onChosen : LennyGlass.text,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Expanded(
          child: switch (_tab) {
            _Tab.overview => _overview(),
            _Tab.filmography => _filmographyTab(),
            _Tab.awards => _awardsTab(),
            _Tab.photos => _photosTab(),
            _Tab.workedWith => _workedWithTab(),
          },
        ),
      ],
    );
  }

  Widget _heading(String text, [List<Widget> trailing = const []]) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        Text(text, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700)),
        const Spacer(),
        ...trailing,
      ],
    ),
  );

  Widget _overview() {
    final known = _knownFor;
    final latest = [..._credits.where((c) => c.poster != null && c.date != null)]
      ..sort((a, b) => b.date!.compareTo(a.date!));
    return ListView(
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        _heading('Known for'),
        SizedBox(
          height: 290,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [for (final c in known) Padding(padding: const EdgeInsets.only(right: 14), child: _tile(c))],
          ),
        ),
        const SizedBox(height: 18),
        _heading('Latest'),
        SizedBox(
          height: 290,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final c in latest.take(12)) Padding(padding: const EdgeInsets.only(right: 14), child: _tile(c)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _filmographyTab() {
    final list = _filmography;
    const filters = {_Filter.all: 'All', _Filter.films: 'Films', _Filter.shows: 'Shows'};
    const sorts = {
      _Sort.newest: 'Newest',
      _Sort.oldest: 'Oldest',
      _Sort.rating: 'Top rated',
      _Sort.popular: 'Most popular',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading('Filmography', [
          _Press(
            onPressed: () => setState(
              () => _filter = _Filter.values[(_filter.index + 1) % _Filter.values.length],
            ),
            builder: (f) => _pill(f, Icons.filter_list_rounded, filters[_filter]!, small: true),
          ),
          const SizedBox(width: 10),
          _Press(
            onPressed: () => setState(
              () => _sort = _Sort.values[(_sort.index + 1) % _Sort.values.length],
            ),
            builder: (f) => _pill(f, Icons.swap_vert_rounded, sorts[_sort]!, small: true),
          ),
        ]),
        Expanded(
          child: list.isEmpty
              ? const Center(child: Text('Nothing here.', style: TextStyle(color: Colors.white60)))
              : GridView.builder(
                  padding: const EdgeInsets.only(bottom: 40),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 190,
                    mainAxisExtent: 296,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 14,
                  ),
                  itemCount: list.length,
                  itemBuilder: (_, i) => _tile(list[i]),
                ),
        ),
      ],
    );
  }

  Widget _tile(_Credit c) {
    final onPlex = _onPlex(c) != null;
    final kind = c.isShow ? 'Show' : 'Film';
    final when = c.date == null
        ? 'Coming soon'
        : c.date!.isAfter(DateTime.now())
        ? 'Coming ${c.year}'
        : '${c.year}';
    return SizedBox(
      width: 170,
      child: _Press(
        onPressed: () => _openCredit(c),
        builder: (focused) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: focused ? Colors.white : Colors.transparent, width: 2.5),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 170,
                  height: 230,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      c.poster == null
                          ? const ColoredBox(color: Color(0xFF1C2230))
                          : Image.network(c.poster!, fit: BoxFit.cover, cacheWidth: 342),
                      if (c.rating != null)
                        Positioned(
                          top: 6,
                          right: 6,
                          child: LennyGlassTag(text: '★ ${c.rating!.toStringAsFixed(1)}', fontSize: 11),
                        ),
                      if (onPlex)
                        const Positioned(
                          top: 6,
                          left: 6,
                          child: LennyGlassTag(text: 'On Plex', fontSize: 11),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 7),
            Text(
              c.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
            ),
            Text(
              c.role.isEmpty ? '$when  •  $kind' : '$when  •  ${c.role}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white60, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _awardsTab() {
    final awards = _awards;
    if (awards == null) return const Center(child: CircularProgressIndicator(color: Colors.white));
    if (awards.isEmpty) {
      return Center(
        child: Text(
          _awardsFailed ? "Couldn't load awards right now." : 'No major awards listed.',
          style: const TextStyle(color: Colors.white60, fontSize: 16),
        ),
      );
    }
    final wins = awards.where((a) => a.won).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading('Awards', [
          LennyGlassTag(text: '$wins wins  •  ${awards.length - wins} nominations'),
        ]),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 40),
            itemCount: awards.length,
            itemBuilder: (_, i) {
              final a = awards[i];
              return _Press(
                onPressed: () {},
                builder: (focused) => AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: focused ? LennyGlass.idle : const Color(0x14FFFFFF),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: focused ? Colors.white : LennyGlass.edge),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        a.won ? Icons.emoji_events_rounded : Icons.emoji_events_outlined,
                        color: a.won ? const Color(0xFFF2C94C) : Colors.white54,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              a.name,
                              style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
                            ),
                            if (a.forWork != null)
                              Text(
                                'for ${a.forWork}',
                                style: const TextStyle(color: Colors.white60, fontSize: 13),
                              ),
                          ],
                        ),
                      ),
                      Text(
                        [a.won ? 'Won' : 'Nominated', if (a.year != null) '${a.year}'].join('  •  '),
                        style: TextStyle(color: a.won ? Colors.white : Colors.white60, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _photosTab() {
    if (_photos.isEmpty) {
      return const Center(child: Text('No photos.', style: TextStyle(color: Colors.white60)));
    }
    return GridView.builder(
      padding: const EdgeInsets.only(bottom: 40),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 190,
        childAspectRatio: 2 / 3,
        crossAxisSpacing: 14,
        mainAxisSpacing: 14,
      ),
      itemCount: _photos.length,
      itemBuilder: (_, i) => _Press(
        onPressed: () {},
        builder: (focused) => AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: focused ? Colors.white : Colors.transparent, width: 2.5),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.network(_photos[i], fit: BoxFit.cover, cacheWidth: 342),
          ),
        ),
      ),
    );
  }

  Widget _workedWithTab() {
    final stars = _coStars;
    if (stars == null) return const Center(child: CircularProgressIndicator(color: Colors.white));
    if (stars.isEmpty) {
      return const Center(child: Text('Nobody to show.', style: TextStyle(color: Colors.white60)));
    }
    return GridView.builder(
      padding: const EdgeInsets.only(bottom: 40),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 170,
        mainAxisExtent: 250,
        crossAxisSpacing: 14,
        mainAxisSpacing: 14,
      ),
      itemCount: stars.length,
      itemBuilder: (_, i) {
        final s = stars[i];
        return _Press(
          onPressed: () => PlusPersonScreen.open(context, name: s.name, tmdbId: s.id, photo: s.photo),
          builder: (focused) => Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: focused ? Colors.white : Colors.transparent, width: 2.5),
                ),
                child: ClipOval(
                  child: SizedBox(
                    width: 140,
                    height: 140,
                    child: Image.network(s.photo!, fit: BoxFit.cover, cacheWidth: 280),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                s.name,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
              ),
              Text(
                s.together == 1 ? '1 title together' : '${s.together} titles together',
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Something the remote can land on and press.
class _Press extends StatefulWidget {
  const _Press({
    required this.onPressed,
    required this.builder,
    this.onFocus,
    this.autofocus = false,
  });

  final VoidCallback onPressed;
  final VoidCallback? onFocus;
  final Widget Function(bool focused) builder;
  final bool autofocus;

  @override
  State<_Press> createState() => _PressState();
}

class _PressState extends State<_Press> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: widget.autofocus,
    onFocusChange: (f) {
      setState(() => _focused = f);
      if (!f) return;
      widget.onFocus?.call();
      Scrollable.ensureVisible(
        context,
        alignment: 0.5,
        duration: const Duration(milliseconds: 140),
      );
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
    child: GestureDetector(onTap: widget.onPressed, child: widget.builder(_focused)),
  );
}
