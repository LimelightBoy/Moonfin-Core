import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../data/services/plus_tmdb.dart';

/// One genre's look: its lettering, colours, a symbol for when there's no
/// picture, and the famous (mostly American) titles its picture comes from.
class _GenreLook {
  const _GenreLook({
    required this.font,
    required this.ink,
    required this.tint,
    required this.icon,
    required this.titles,
    this.upper = false,
    this.glow,
    this.size = 1.0,
    this.spacing = 0.0,
  });

  final String font;
  final Color ink;
  final Color tint;
  final IconData icon;
  final List<(String, int, bool)> titles;
  final bool upper;
  final Color? glow;
  final double size;
  final double spacing;
}

/// Lenny: a genre tile's artwork. A picture from one of the genre's most
/// famous films or shows, washed in the genre's colour, with the genre's
/// name in lettering that suits it: Creepster dripping red for Horror,
/// Orbitron for Sci-Fi, Rye for Western and so on. Until the picture has
/// loaded, or when there isn't one, the genre's symbol is drawn instead.
class PlusGenreArt extends StatefulWidget {
  const PlusGenreArt({super.key, required this.genre});

  final String genre;

  static const _action = _GenreLook(
    font: 'LennyAction', ink: Color(0xFFFFD23F), tint: Color(0xFFB3261E),
    icon: Icons.local_fire_department_rounded, upper: true, size: 1.25, spacing: 2,
    titles: [('Die Hard', 1988, false), ('Mad Max: Fury Road', 2015, false), ('John Wick', 2014, false)],
  );
  static const _adventure = _GenreLook(
    font: 'LennyAdventure', ink: Color(0xFFF3C969), tint: Color(0xFF6B4A1E),
    icon: Icons.explore_rounded,
    titles: [('Raiders of the Lost Ark', 1981, false), ('Jurassic Park', 1993, false)],
  );
  static const _animation = _GenreLook(
    font: 'LennyFamily', ink: Colors.white, tint: Color(0xFF7E3FB0),
    icon: Icons.animation_rounded, glow: Color(0xFFFF8A3D),
    titles: [('Toy Story', 1995, false), ('The Lion King', 1994, false)],
  );
  static const _anime = _GenreLook(
    font: 'LennyComedy', ink: Color(0xFFFFE23D), tint: Color(0xFF1E1B4F),
    icon: Icons.auto_awesome_rounded, glow: Color(0xFFFFB800), size: 1.1, spacing: 1.5,
    titles: [('Persona 4 the Animation', 2011, true)],
  );
  static const _suspense = _GenreLook(
    font: 'LennyThriller', ink: Colors.white, tint: Color(0xFF14323F),
    icon: Icons.hourglass_bottom_rounded, upper: true, spacing: 1.5,
    titles: [('Inception', 2010, false)],
  );
  static const _martialArts = _GenreLook(
    font: 'LennyAction', ink: Colors.white, tint: Color(0xFF9E1B1B),
    icon: Icons.sports_martial_arts_rounded, upper: true, size: 1.15, spacing: 2,
    titles: [('The Karate Kid', 1984, false)],
  );
  static const _comedy = _GenreLook(
    font: 'LennyComedy', ink: Color(0xFFFFE14D), tint: Color(0xFFE0582B),
    icon: Icons.theater_comedy_rounded, size: 1.1, spacing: 1.5,
    titles: [('Ghostbusters', 1984, false), ('Anchorman: The Legend of Ron Burgundy', 2004, false)],
  );
  static const _crime = _GenreLook(
    font: 'LennyCrime', ink: Color(0xFFF2E6C9), tint: Color(0xFF1C1F26),
    icon: Icons.local_police_rounded,
    titles: [('The Godfather', 1972, false), ('Pulp Fiction', 1994, false)],
  );
  static const _documentary = _GenreLook(
    font: 'LennyDocumentary', ink: Colors.white, tint: Color(0xFF1E5A73),
    icon: Icons.videocam_rounded, upper: true, spacing: 3,
    titles: [('Free Solo', 2018, false), ('Apollo 11', 2019, false)],
  );
  static const _drama = _GenreLook(
    font: 'LennyDrama', ink: Color(0xFFF5E9DA), tint: Color(0xFF4A1F5C),
    icon: Icons.masks_rounded,
    titles: [('The Shawshank Redemption', 1994, false), ('Forrest Gump', 1994, false)],
  );
  static const _family = _GenreLook(
    font: 'LennyFamily', ink: Colors.white, tint: Color(0xFF1F7A8C),
    icon: Icons.family_restroom_rounded,
    titles: [('Home Alone', 1990, false), ('E.T. the Extra-Terrestrial', 1982, false)],
  );
  static const _fantasy = _GenreLook(
    font: 'LennyFantasy', ink: Color(0xFFE9D8FF), tint: Color(0xFF3B1F6E),
    icon: Icons.castle_rounded, glow: Color(0xFFB388FF),
    titles: [('The Lord of the Rings: The Fellowship of the Ring', 2001, false), ('The Wizard of Oz', 1939, false)],
  );
  static const _history = _GenreLook(
    font: 'LennyHistory', ink: Color(0xFFE8C887), tint: Color(0xFF4A3214),
    icon: Icons.account_balance_rounded, spacing: 2,
    titles: [('Lincoln', 2012, false), ('Gladiator', 2000, false)],
  );
  static const _horror = _GenreLook(
    font: 'LennyHorror', ink: Color(0xFFE01B1B), tint: Color(0xFF120000),
    icon: Icons.visibility_rounded, size: 1.15, spacing: 1,
    titles: [('The Shining', 1980, false), ('Halloween', 1978, false)],
  );
  static const _music = _GenreLook(
    font: 'LennyMusic', ink: Color(0xFFFF4FA3), tint: Color(0xFF26083E),
    icon: Icons.music_note_rounded, glow: Color(0xFFFF4FA3), upper: true, size: 0.9,
    titles: [('Walk the Line', 2005, false), ('A Star Is Born', 2018, false)],
  );
  static const _musical = _GenreLook(
    font: 'LennyMusical', ink: Color(0xFFFFD36E), tint: Color(0xFF2A0B4E),
    icon: Icons.queue_music_rounded, glow: Color(0xFFFF6FB5),
    titles: [('La La Land', 2016, false), ('Grease', 1978, false)],
  );
  static const _mystery = _GenreLook(
    font: 'LennyCrime', ink: Color(0xFFDCE3FF), tint: Color(0xFF151C3E),
    icon: Icons.search_rounded,
    titles: [('Knives Out', 2019, false), ('Se7en', 1995, false)],
  );
  static const _romance = _GenreLook(
    font: 'LennyRomance', ink: Color(0xFFFFE3EC), tint: Color(0xFF8C1D45),
    icon: Icons.favorite_rounded, glow: Color(0xFFFF6F91), size: 1.3,
    titles: [('Titanic', 1997, false), ('The Notebook', 2004, false)],
  );
  static const _scifi = _GenreLook(
    font: 'LennySciFi', ink: Color(0xFF7FE7FF), tint: Color(0xFF061A3A),
    icon: Icons.rocket_launch_rounded, glow: Color(0xFF2FB6FF), upper: true, size: 0.85, spacing: 2,
    titles: [('Star Wars', 1977, false), ('The Matrix', 1999, false)],
  );
  static const _thriller = _GenreLook(
    font: 'LennyThriller', ink: Colors.white, tint: Color(0xFF2A2F12),
    icon: Icons.bolt_rounded, upper: true, spacing: 1.5,
    titles: [('The Silence of the Lambs', 1991, false), ('Jaws', 1975, false)],
  );
  static const _war = _GenreLook(
    font: 'LennyWar', ink: Color(0xFFD9D4A6), tint: Color(0xFF2F3318),
    icon: Icons.military_tech_rounded, upper: true, spacing: 1,
    titles: [('Saving Private Ryan', 1998, false), ('Apocalypse Now', 1979, false)],
  );
  static const _western = _GenreLook(
    font: 'LennyWestern', ink: Color(0xFFF6C177), tint: Color(0xFF5A2A0C),
    icon: Icons.landscape_rounded, upper: true,
    titles: [('Unforgiven', 1992, false), ('True Grit', 2010, false)],
  );
  static const _sport = _GenreLook(
    font: 'LennyAction', ink: Colors.white, tint: Color(0xFF145A2A),
    icon: Icons.sports_football_rounded, upper: true, size: 1.2, spacing: 2,
    titles: [('Rocky', 1976, false), ('Remember the Titans', 2000, false)],
  );
  static const _biography = _GenreLook(
    font: 'LennyDrama', ink: Color(0xFFF2E3C6), tint: Color(0xFF3A2A18),
    icon: Icons.person_search_rounded,
    titles: [('The Social Network', 2010, false), ('Catch Me If You Can', 2002, false)],
  );
  static const _kids = _GenreLook(
    font: 'LennyComedy', ink: Colors.white, tint: Color(0xFF2F6FE0),
    icon: Icons.child_care_rounded, glow: Color(0xFFFFC93C), spacing: 1,
    titles: [('SpongeBob SquarePants', 1999, true), ('Toy Story', 1995, false)],
  );
  static const _reality = _GenreLook(
    font: 'LennyThriller', ink: Color(0xFFFFB14D), tint: Color(0xFF3A1406),
    icon: Icons.live_tv_rounded, upper: true, spacing: 1,
    titles: [('Survivor', 2000, true), ('The Amazing Race', 2001, true)],
  );
  static const _talk = _GenreLook(
    font: 'LennyDocumentary', ink: Colors.white, tint: Color(0xFF3B2A6E),
    icon: Icons.mic_rounded, upper: true, spacing: 2,
    titles: [('The Tonight Show Starring Jimmy Fallon', 2014, true), ('Late Night with Seth Meyers', 2014, true)],
  );
  static const _news = _GenreLook(
    font: 'LennyDocumentary', ink: Colors.white, tint: Color(0xFF0E2A47),
    icon: Icons.newspaper_rounded, upper: true, spacing: 3,
    titles: [('60 Minutes', 1968, true), ('The Newsroom', 2012, true)],
  );
  static const _soap = _GenreLook(
    font: 'LennyRomance', ink: Color(0xFFFFE6F2), tint: Color(0xFF5A1640),
    icon: Icons.local_florist_rounded, size: 1.2,
    titles: [('Dallas', 1978, true), ('Days of Our Lives', 1965, true)],
  );
  static const _gameShow = _GenreLook(
    font: 'LennyComedy', ink: Color(0xFFFFD23F), tint: Color(0xFF1A237E),
    icon: Icons.emoji_events_rounded, spacing: 1,
    titles: [('Jeopardy!', 1984, true), ('Wheel of Fortune', 1983, true)],
  );
  static const _actionAdventureTv = _GenreLook(
    font: 'LennyAction', ink: Color(0xFFFFD23F), tint: Color(0xFF8C1F14),
    icon: Icons.local_fire_department_rounded, upper: true, size: 1.1, spacing: 2,
    titles: [('24', 2001, true), ('Lost', 2004, true)],
  );
  static const _scifiFantasyTv = _GenreLook(
    font: 'LennySciFi', ink: Color(0xFFFF4D4D), tint: Color(0xFF14061F),
    icon: Icons.rocket_launch_rounded, glow: Color(0xFFFF2A2A), upper: true, size: 0.75, spacing: 2,
    titles: [('Stranger Things', 2016, true), ('The X-Files', 1993, true)],
  );
  static const _warPolitics = _GenreLook(
    font: 'LennyHistory', ink: Color(0xFFE6E2C8), tint: Color(0xFF1E2A44),
    icon: Icons.account_balance_rounded, spacing: 1,
    titles: [('The West Wing', 1999, true), ('Band of Brothers', 2001, true)],
  );
  static const _tvMovie = _GenreLook(
    font: 'LennyDocumentary', ink: Colors.white, tint: Color(0xFF2A2F6E),
    icon: Icons.tv_rounded, upper: true, spacing: 2,
    titles: [('High School Musical', 2006, false)],
  );

  static const _looks = <String, _GenreLook>{
    'action': _action,
    'adventure': _adventure,
    'action & adventure': _actionAdventureTv,
    'animation': _animation,
    'anime': _anime,
    'biography': _biography,
    'comedy': _comedy,
    'crime': _crime,
    'documentary': _documentary,
    'drama': _drama,
    'family': _family,
    'fantasy': _fantasy,
    'history': _history,
    'horror': _horror,
    'music': _music,
    'musical': _musical,
    'mystery': _mystery,
    'romance': _romance,
    'science fiction': _scifi,
    'sci-fi': _scifi,
    'sci-fi & fantasy': _scifiFantasyTv,
    'thriller': _thriller,
    'suspense': _suspense,
    'martial arts': _martialArts,
    'war': _war,
    'war & politics': _warPolitics,
    'western': _western,
    'sport': _sport,
    'sports': _sport,
    'kids': _kids,
    'children': _kids,
    'reality': _reality,
    'reality-tv': _reality,
    'talk': _talk,
    'talk show': _talk,
    'news': _news,
    'soap': _soap,
    'game show': _gameShow,
    'game-show': _gameShow,
    'tv movie': _tvMovie,
    'film-noir': _crime,
  };

  // Lenny: ready-made poster artwork for these genres (portrait, with the
  // name already on it). It's loaded from the web and kept on the device.
  // Genres not listed keep the drawn artwork below.
  static const _p = 'https://i.postimg.cc/';
  static const _posters = <String, String>{
    'action': '${_p}23HDzhgW/Action.png',
    'adventure': '${_p}23HDzhgh/Adventure.png',
    'anime': '${_p}hhCBSTNv/Anime.jpg',
    'bollywood': '${_p}G9MCcG6J/Bollywood.jpg',
    'comedy': '${_p}bssjddj3/Comedy.png',
    'cooking': '${_p}jLLrCCrk/Cooking.png',
    'food': '${_p}jLLrCCrk/Cooking.png',
    'crime': '${_p}PPPkNNkS/Crime.png',
    'drama': '${_p}bssjddj4/Drama.png',
    'fantasy': '${_p}xqpwrYb8/Fantasy.png',
    'horror': '${_p}YhZBFkpZ/Horror.png',
    'martial arts': '${_p}RNyxt9Sz/Martial-Arts.png',
    'mystery': '${_p}fJpQdZzZ/Mystery.png',
    'pandemic': '${_p}RNyxt9Sv/Pandemic.png',
    'romance': '${_p}pp4MjxWT/Romance.png',
    'romantic drama': '${_p}8j9gvDp6/Romantic-Drama.png',
    'science fiction': '${_p}k2S3FZG5/SCI-FI.png',
    'sci-fi': '${_p}k2S3FZG5/SCI-FI.png',
    'stand-up comedy': '${_p}v4nFLjTD/Stand-up-Comedy.png',
    'stand-up': '${_p}v4nFLjTD/Stand-up-Comedy.png',
    'standup comedy': '${_p}v4nFLjTD/Stand-up-Comedy.png',
    'thriller': '${_p}9D95tS09/Thriller.png',
    'travel': '${_p}RWt5Q8hn/Travel.jpg',
    'war': '${_p}YvFKfV0D/War.png',
  };

  /// The poster for [genre], if it has one. Exact names only, so
  /// "Romantic Comedy" doesn't get the Comedy poster.
  static String? posterFor(String genre) =>
      _posters[genre.trim().toLowerCase().replaceAll('_', ' ')];

  static _GenreLook lookFor(String genre) {
    final key = genre.trim().toLowerCase();
    final found = _looks[key];
    if (found != null) return found;
    for (final e in _looks.entries) {
      if (key.contains(e.key)) return e.value;
    }
    // Anything else gets steady colours of its own from its name.
    final hue = (key.codeUnits.fold<int>(7, (a, c) => a * 31 + c) % 360).toDouble();
    return _GenreLook(
      font: 'LennyDocumentary',
      ink: Colors.white,
      tint: HSLColor.fromAHSL(1, hue, 0.5, 0.25).toColor(),
      icon: Icons.movie_filter_rounded,
      upper: true,
      spacing: 2,
      titles: const [],
    );
  }

  // Pictures found so far, kept between visits so tiles fill at once.
  static Map<String, String>? _pictures;
  static final _finding = <String, Future<String?>>{};
  static const _picturesKey = 'lenny_genre_pictures_v2';

  static Future<Map<String, String>> _loadPictures() async {
    if (_pictures != null) return _pictures!;
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_picturesKey);
      _pictures = raw == null ? {} : (jsonDecode(raw) as Map).cast<String, String>();
    } catch (_) {
      _pictures = {};
    }
    return _pictures!;
  }

  /// A wide picture for [genre] with no words on it, from its first famous
  /// title TMDB has one for.
  static Future<String?> pictureFor(String genre) {
    final key = genre.trim().toLowerCase();
    return _finding.putIfAbsent(key, () async {
      final pictures = await _loadPictures();
      final titles = lookFor(genre).titles;
      final keepKey = titles.isEmpty ? key : '$key|${titles.first.$1}';
      final kept = pictures[keepKey];
      if (kept != null) return kept;
      final tmdb = PlusTmdb.instance;
      for (final (title, year, show) in lookFor(genre).titles) {
        try {
          final hit = await tmdb.searchOne(title, show: show, year: year);
          final id = (hit?['id'] as num?)?.toInt();
          if (id == null) continue;
          final images = await tmdb.fetch(
            '/${show ? 'tv' : 'movie'}/$id/images',
            {'include_image_language': 'null'},
          );
          List<Map> best(String kind) => [
                for (final b in images?[kind] as List? ?? const [])
                  if (b is Map && b['file_path'] is String) b,
              ]..sort((a, b) => ((b['vote_average'] as num?) ?? 0)
                  .compareTo((a['vote_average'] as num?) ?? 0));
          // A tall poster with no words on it fits the tile best, like the
          // ready-made genre posters. Failing that, a wide still.
          final posters = best('posters');
          final backdrops = best('backdrops');
          final path = posters.isNotEmpty
              ? posters.first['file_path']
              : backdrops.isNotEmpty
                  ? backdrops.first['file_path']
                  : hit?['backdrop_path'];
          if (path is! String || path.isEmpty) continue;
          final url = '${PlusTmdb.imageBase}w780$path';
          pictures[keepKey] = url;
          try {
            final p = await SharedPreferences.getInstance();
            await p.setString(_picturesKey, jsonEncode(pictures));
          } catch (_) {}
          return url;
        } catch (_) {}
      }
      // Nothing found; ask again next time the screen opens.
      unawaited(Future<void>.delayed(const Duration(minutes: 5), () => _finding.remove(key)));
      return null;
    });
  }

  @override
  State<PlusGenreArt> createState() => _PlusGenreArtState();
}

class _PlusGenreArtState extends State<PlusGenreArt> {
  String? _picture;
  bool _posterFailed = false;

  @override
  void initState() {
    super.initState();
    _find();
  }

  @override
  void didUpdateWidget(PlusGenreArt old) {
    super.didUpdateWidget(old);
    if (old.genre != widget.genre) {
      _picture = null;
      _posterFailed = false;
      _find();
    }
  }

  void _find() {
    final genre = widget.genre;
    if (!_posterFailed && PlusGenreArt.posterFor(genre) != null) return;
    unawaited(PlusGenreArt.pictureFor(genre).then((url) {
      if (mounted && widget.genre == genre && url != null) {
        setState(() => _picture = url);
      }
    }));
  }

  @override
  Widget build(BuildContext context) {
    final poster = _posterFailed ? null : PlusGenreArt.posterFor(widget.genre);
    if (poster != null) {
      final look = PlusGenreArt.lookFor(widget.genre);
      return Stack(
        fit: StackFit.expand,
        children: [
          // The genre's colour while the poster loads.
          ColoredBox(color: Color.lerp(look.tint, Colors.black, 0.4)!),
          Image(
            // Decoded at tile size, not the poster's full size.
            image: ResizeImage(CachedNetworkImageProvider(poster), width: 480),
            fit: BoxFit.cover,
            // The genre's name is printed along the poster's bottom, so if
            // the picture is a touch taller than the tile, the top is
            // trimmed instead of the name.
            alignment: Alignment.bottomCenter,
            gaplessPlayback: true,
            frameBuilder: (context, child, frame, sync) => AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: const Duration(milliseconds: 300),
              child: child,
            ),
            errorBuilder: (_, _, _) {
              // Couldn't load it: draw the usual artwork instead.
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && !_posterFailed) {
                  setState(() => _posterFailed = true);
                  _find();
                }
              });
              return const SizedBox.shrink();
            },
          ),
        ],
      );
    }
    final look = PlusGenreArt.lookFor(widget.genre);
    final name = widget.genre.toUpperCase();
    return LayoutBuilder(
      builder: (context, box) {
        final h = box.maxHeight.isFinite ? box.maxHeight : 240.0;
        final w = box.maxWidth.isFinite ? box.maxWidth : h * 2 / 3;
        final dark = Color.lerp(look.tint, Colors.black, 0.6)!;
        return Stack(
          fit: StackFit.expand,
          children: [
            // The genre's colours and symbol, until the picture arrives or
            // when there isn't one.
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color.lerp(look.tint, Colors.white, 0.15)!, look.tint, dark],
                  stops: const [0, 0.5, 1],
                ),
              ),
            ),
            ClipRect(
              child: CustomPaint(
                painter: _Pattern(look.icon, Colors.white.withValues(alpha: 0.06), w * 0.3),
                size: Size(w, h),
              ),
            ),
            Align(
              alignment: const Alignment(0, -0.25),
              child: Icon(look.icon, size: w * 0.6, color: Colors.white.withValues(alpha: 0.4)),
            ),
            if (_picture != null)
              Image(
                image: ResizeImage(CachedNetworkImageProvider(_picture!), width: 480),
                fit: BoxFit.cover,
                alignment: Alignment.center,
                gaplessPlayback: true,
                frameBuilder: (context, child, frame, sync) => AnimatedOpacity(
                  opacity: frame == null ? 0 : 1,
                  duration: const Duration(milliseconds: 350),
                  child: child,
                ),
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            // Dark fade at the bottom for the name, like the posters.
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.9),
                    Colors.black.withValues(alpha: 0.45),
                    Colors.transparent,
                  ],
                  stops: const [0, 0.25, 0.5],
                ),
              ),
            ),
            Positioned(
              left: w * 0.06,
              right: w * 0.06,
              bottom: h * 0.05,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.bottomCenter,
                child: Text(
                  name,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'LennyAction',
                    fontSize: w * 0.2,
                    letterSpacing: 0.5,
                    height: 1.0,
                    color: Colors.white,
                    shadows: [
                      Shadow(
                        color: Colors.black.withValues(alpha: 0.8),
                        blurRadius: w * 0.03,
                        offset: Offset(0, w * 0.008),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Pattern extends CustomPainter {
  _Pattern(this.icon, this.color, this.cell);

  final IconData icon;
  final Color color;
  final double cell;

  @override
  void paint(Canvas canvas, Size size) {
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontSize: cell * 0.6,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final step = math.max(cell, 12.0);
    var row = 0;
    for (var y = -step / 2; y < size.height + step; y += step, row++) {
      final shift = row.isOdd ? step / 2 : 0.0;
      for (var x = -step + shift; x < size.width + step; x += step) {
        tp.paint(canvas, Offset(x, y));
      }
    }
  }

  @override
  bool shouldRepaint(_Pattern old) =>
      old.icon != icon || old.color != color || old.cell != cell;
}
