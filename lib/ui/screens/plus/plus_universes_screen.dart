import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../data/services/plus_saved.dart';
import '../../../data/services/theme_music_service.dart';
import '../../../data/services/youtube_stream_resolver.dart';
import '../../../data/services/plus_universes.dart';
import '../../navigation/app_router.dart';
import '../../navigation/destinations.dart';
import '../../widgets/plus/plus_save_dialogs.dart';
import 'plus_saved_details_screen.dart';

String? _plexImage(String? id, {bool backdrop = false, int width = 400}) {
  if (id == null || !GetIt.instance.isRegistered<MediaServerClient>()) return null;
  final c = GetIt.instance<MediaServerClient>();
  try {
    return backdrop
        ? c.imageApi.getBackdropImageUrl(id, maxWidth: width)
        : c.imageApi.getPrimaryImageUrl(id, maxWidth: width);
  } catch (_) {
    return null;
  }
}

String? _poster(PlusUniverseFilm f) => f.owned ? _plexImage(f.plexId, width: 300) : f.poster;
String? _backdrop(PlusUniverseFilm f) => f.owned ? _plexImage(f.plexId, backdrop: true, width: 1280) : f.backdrop;

void _openFilm(BuildContext context, PlusUniverseFilm f) {
  if (f.owned) {
    unawaited(appRouter.push(Destinations.item(f.plexId!)));
    return;
  }
  final key = PlusQuickSave.keyFor(name: f.title, type: 'Movie', service: null);
  unawaited(PlusSavedDetailsScreen.open(
    context,
    key,
    preview: PlusSavedTitle(url: key, title: f.title, kind: PlusSavedKind.film, poster: f.poster, year: f.year),
  ));
}

TextStyle _titleStyle(String style, double size, Color colour) => switch (style) {
  'serif' => TextStyle(fontFamily: 'serif', fontSize: size * 0.8, fontWeight: FontWeight.w700, letterSpacing: 1.5, color: colour, height: 1.05),
  'wide' => TextStyle(fontSize: size * 0.72, fontWeight: FontWeight.w800, letterSpacing: size * 0.08, color: colour, height: 1.05),
  'bold' => TextStyle(fontSize: size, fontWeight: FontWeight.w900, letterSpacing: -0.5, color: colour, height: 0.98),
  _ => TextStyle(fontSize: size * 0.85, fontWeight: FontWeight.w800, color: colour, height: 1.05),
};

/// Lenny: the colour of a film's poster, for tinting its road map.
final Map<String, Color?> _tints = {};
Future<Color?> _tintOf(String? url) async {
  if (url == null) return null;
  if (_tints.containsKey(url)) return _tints[url];
  try {
    final r = await Dio().get<List<int>>(url, options: Options(responseType: ResponseType.bytes, receiveTimeout: const Duration(seconds: 12)));
    final codec = await ui.instantiateImageCodec(Uint8List.fromList(r.data!), targetWidth: 24);
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return null;
    double rs = 0, gs = 0, bs = 0, ws = 0;
    for (var i = 0; i + 3 < data.lengthInBytes; i += 4) {
      final c = Color.fromARGB(255, data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2));
      final hsv = HSVColor.fromColor(c);
      // Bright, coloured pixels count most; greys and near-black hardly.
      final w = hsv.saturation * hsv.saturation * (hsv.value > 0.25 ? hsv.value : 0.05);
      rs += c.r * w;
      gs += c.g * w;
      bs += c.b * w;
      ws += w;
    }
    if (ws < 0.5) return _tints[url] = null;
    final avg = Color.from(alpha: 1, red: rs / ws, green: gs / ws, blue: bs / ws);
    final hsv = HSVColor.fromColor(avg);
    return _tints[url] = hsv.withSaturation((hsv.saturation * 1.3).clamp(0.45, 0.9)).withValue(hsv.value.clamp(0.75, 0.95)).toColor();
  } catch (_) {
    return _tints[url] = null;
  }
}

/// Lenny: the franchises you own a film of, from the Films tab.
class PlusUniversesScreen extends StatefulWidget {
  const PlusUniversesScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context, rootNavigator: true)
      .push(MaterialPageRoute<void>(builder: (_) => const PlusUniversesScreen()));

  @override
  State<PlusUniversesScreen> createState() => _PlusUniversesScreenState();
}

class _PlusUniversesScreenState extends State<PlusUniversesScreen> {
  List<PlusUniverse>? _all;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load({bool force = false}) async {
    final all = await PlusUniverses.load(force: force);
    if (mounted) setState(() => _all = all);
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    return Scaffold(
      backgroundColor: const Color(0xFF120E1A),
      body: SafeArea(
        child: Padding(
          // Kept well inside the TV's edges.
          padding: const EdgeInsets.fromLTRB(72, 32, 72, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('Universes', style: TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w800)),
                  ),
                  if (all != null)
                    TextButton.icon(
                      onPressed: () {
                        setState(() => _all = null);
                        unawaited(_load(force: true));
                      },
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Check again'),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Franchises you own at least one film from, with the orders to watch them in.',
                style: TextStyle(color: Color(0xFFB8AFCB), fontSize: 16),
              ),
              const SizedBox(height: 20),
              Expanded(
                child: all == null
                    ? Center(
                        child: ValueListenableBuilder<String?>(
                          valueListenable: PlusUniverses.progress,
                          builder: (_, text, _) => Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CircularProgressIndicator(),
                              const SizedBox(height: 16),
                              Text(text ?? 'Loading…', style: const TextStyle(color: Color(0xFFCFC7DE), fontSize: 16)),
                              const SizedBox(height: 6),
                              const Text(
                                'The first time takes a while; after that it opens straight away.',
                                style: TextStyle(color: Color(0xFF8F87A3), fontSize: 14),
                              ),
                            ],
                          ),
                        ),
                      )
                    : all.isEmpty
                    ? const Center(
                        child: Text(
                          'No franchises found in your films yet.',
                          style: TextStyle(color: Color(0xFFCFC7DE), fontSize: 18),
                        ),
                      )
                    : GridView.builder(
                        // Room for a focused card's grow on every side.
                        padding: const EdgeInsets.fromLTRB(10, 10, 10, 40),
                        clipBehavior: Clip.none,
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          mainAxisSpacing: 18,
                          crossAxisSpacing: 18,
                          childAspectRatio: 1.25,
                        ),
                        itemCount: all.length,
                        itemBuilder: (context, i) => _UniverseCard(universe: all[i], autofocus: i == 0),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UniverseCard extends StatefulWidget {
  const _UniverseCard({required this.universe, this.autofocus = false});
  final PlusUniverse universe;
  final bool autofocus;

  @override
  State<_UniverseCard> createState() => _UniverseCardState();
}

class _UniverseCardState extends State<_UniverseCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final u = widget.universe;
    final accent = Color(u.accent);
    final next = u.nextIn(u.orders.keys.first);
    final backdrop = next == null ? null : _backdrop(next) ?? _backdrop(u.films.firstWhere((f) => f.owned, orElse: () => u.films.first));
    final pct = u.films.isEmpty ? 0.0 : u.watched / u.films.length;
    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (_, e) {
        if (e is KeyDownEvent &&
            (e.logicalKey == LogicalKeyboardKey.select || e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.gameButtonA)) {
          unawaited(PlusUniverseScreen.open(context, u));
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: () => unawaited(PlusUniverseScreen.open(context, u)),
        child: AnimatedScale(
          scale: _focused ? 1.04 : 1,
          duration: const Duration(milliseconds: 140),
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: const Color(0xFF1C1726),
            ),
            // The highlight sits over the picture, on the same corners.
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _focused ? Colors.white : Colors.transparent, width: 3),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (backdrop != null)
                  _lennyImage(backdrop, width: 1280),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.black.withValues(alpha: 0.15), Colors.black.withValues(alpha: 0.85)],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(u.kind.toUpperCase(), style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.4)),
                      const Spacer(),
                      Text(u.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: _titleStyle(u.style, 22, Colors.white)),
                      const SizedBox(height: 6),
                      Text(
                        '${u.owned} of ${u.films.length} in your library · ${u.watched} watched',
                        style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 13),
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(value: pct, minHeight: 5, backgroundColor: Colors.white24, valueColor: AlwaysStoppedAnimation(accent)),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        next == null ? 'All watched' : 'Next: ${next.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lenny: one universe's road map. The page takes the backdrop and colours
/// of the film you're on; OK opens it, Play plays the next one in order.
class PlusUniverseScreen extends StatefulWidget {
  const PlusUniverseScreen({super.key, required this.universe, this.startAt});

  final PlusUniverse universe;
  final String? startAt;

  static Future<void> open(BuildContext context, PlusUniverse u, {String? startAt}) =>
      Navigator.of(context, rootNavigator: true)
          .push(MaterialPageRoute<void>(builder: (_) => PlusUniverseScreen(universe: u, startAt: startAt)));

  /// From a film's page: finds the universe and opens it at that film.
  static Future<void> openById(BuildContext context, String id, {String? startAt}) async {
    final ready = PlusUniverses.last.where((u) => u.id == id).firstOrNull;
    if (ready != null) return open(context, ready, startAt: startAt);
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(builder: (_) => _UniverseLoader(id: id, startAt: startAt)),
    );
  }

  @override
  State<PlusUniverseScreen> createState() => _PlusUniverseScreenState();
}

class _PlusUniverseScreenState extends State<PlusUniverseScreen> {
  late String _order = widget.universe.orders.keys.first;
  int _sel = 0;
  Color? _tint;
  final _scroll = ScrollController();
  final List<FocusNode> _nodes = [];
  final _playFocus = FocusNode();
  final _detailsFocus = FocusNode();
  ThemeMusicService? get _theme =>
      GetIt.instance.isRegistered<ThemeMusicService>() ? GetIt.instance<ThemeMusicService>() : null;

  /// Back to the top of the page and its buttons.
  void _toTop() {
    unawaited(_scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut));
    final hasNext = _films.any((f) => !f.played && f.owned);
    (hasNext ? _playFocus : _detailsFocus).requestFocus();
  }

  /// Lenny: the franchise's theme, from YouTube, while you're on its page.
  void _playTheme() {
    unawaited(() async {
      final u = widget.universe;
      final p = await SharedPreferences.getInstance();
      final key = 'lenny_universe_theme_${u.id}';
      var video = p.getString(key);
      if (video == null) {
        video = await YouTubeStreamResolver.searchFilmTheme(u.name);
        if (video == null) return;
        await p.setString(key, video);
      }
      if (!mounted) return;
      final stream = await YouTubeStreamResolver.resolve(video);
      if (stream == null || !mounted) return;
      await _theme?.playForUrl('lennyuniverse:${u.id}', stream.url);
    }());
  }

  List<PlusUniverseFilm> get _films => widget.universe.orders[_order] ?? widget.universe.films;

  FocusNode _node(int i) {
    while (_nodes.length <= i) {
      _nodes.add(FocusNode());
    }
    return _nodes[i];
  }

  @override
  void initState() {
    super.initState();
    final start = widget.startAt == null ? -1 : _films.indexWhere((f) => f.plexId == widget.startAt);
    final next = _films.indexWhere((f) => !f.played);
    _sel = start >= 0 ? start : (next >= 0 ? next : 0);
    unawaited(_pick(_sel));
    for (final f in widget.universe.films) {
      if (!f.owned && f.poster == null) {
        unawaited(PlusUniverses.fillPictures(f).then((_) {
          if (mounted) setState(() {});
        }));
      }
    }
    if (start >= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _node(start).requestFocus());
    }
    _theme?.registerDetailScreen(this);
    _playTheme();
  }

  @override
  void dispose() {
    _theme?.fadeOutAndStop();
    _theme?.unregisterDetailScreen(this);
    _scroll.dispose();
    _playFocus.dispose();
    _detailsFocus.dispose();
    for (final n in _nodes) {
      n.dispose();
    }
    super.dispose();
  }

  Future<void> _pick(int i) async {
    if (i < 0 || i >= _films.length) return;
    setState(() => _sel = i);
    final t = await _tintOf(_poster(_films[i]));
    if (mounted && _sel == i) setState(() => _tint = t);
  }

  void _playNext() {
    final next = _films.where((f) => !f.played && f.owned).firstOrNull;
    if (next == null) return;
    unawaited(appRouter.push(Destinations.item(next.plexId!, autoPlay: true)));
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.universe;
    final films = _films;
    final accent = _tint ?? Color(u.accent);
    final sel = films.isEmpty ? null : films[_sel.clamp(0, films.length - 1)];
    final backdrop = sel == null ? null : _backdrop(sel);
    final next = films.where((f) => !f.played && f.owned).firstOrNull;
    final size = MediaQuery.sizeOf(context);
    final heroH = size.height * 0.92;
    final tag = sel == null
        ? ''
        : sel.played
        ? 'WATCHED'
        : sel == next
        ? 'CONTINUE THE STORY'
        : sel.owned
        ? 'IN YOUR LIBRARY'
        : 'NOT IN YOUR LIBRARY';
    final onAccent = accent.computeLuminance() > 0.45 ? Colors.black : Colors.white;

    // A smaller copy of the picture covers the whole page behind the road.
    final page = sel == null ? null : (sel.owned ? _plexImage(sel.plexId, backdrop: true, width: 780) : sel.backdrop);
    return Scaffold(
      backgroundColor: const Color(0xFF0B0A0D),
      body: Stack(
        children: [
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 500),
              child: page == null
                  ? const SizedBox.expand(key: ValueKey('nopage'))
                  : SizedBox.expand(
                      key: ValueKey('page$page'),
                      child: _lennyImage(page, width: 1280),
                    ),
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    const Color(0xD90B0A0D),
                    Color.lerp(accent, const Color(0xFF0B0A0D), 0.82)!.withValues(alpha: 0.88),
                  ],
                ),
              ),
            ),
          ),
          SingleChildScrollView(
        controller: _scroll,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: heroH,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 400),
                    child: backdrop == null
                        ? DecoratedBox(
                            key: const ValueKey('none'),
                            decoration: BoxDecoration(
                              gradient: RadialGradient(
                                center: const Alignment(0.5, -0.3),
                                radius: 1.1,
                                colors: [Color.lerp(accent, Colors.black, 0.6)!, const Color(0xFF0B0A0D)],
                              ),
                            ),
                          )
                        : Align(
                            key: ValueKey(backdrop),
                            alignment: Alignment.topRight,
                            child: FractionallySizedBox(
                              widthFactor: 0.72,
                              heightFactor: 1,
                              child: _lennyImage(backdrop, width: 1280),
                            ),
                          ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [const Color(0xF20B0A0D), const Color(0xB30B0A0D), Color.lerp(accent, Colors.black, 0.85)!.withValues(alpha: 0.2)],
                        stops: const [0.25, 0.55, 1],
                      ),
                    ),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        // Fades into the page's own picture below.
                        colors: [Colors.transparent, Color(0xDD0B0A0D)],
                        stops: [0.6, 1],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(56, 36, 56, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${u.name.toUpperCase()}${u.subtitle == null ? '' : '  ·  ${u.subtitle!.toUpperCase()}'}',
                          style: const TextStyle(color: Color(0xFFCFC7DE), fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 2),
                        ),
                        const SizedBox(height: 12),
                        if (u.orders.length > 1)
                          Wrap(
                            spacing: 10,
                            children: [
                              for (final o in u.orders.keys)
                                _Chip(
                                  label: o.toUpperCase(),
                                  on: o == _order,
                                  accent: accent,
                                  onTap: () {
                                    setState(() => _order = o);
                                    final n = _films.indexWhere((f) => !f.played);
                                    unawaited(_pick(n < 0 ? 0 : n));
                                  },
                                ),
                            ],
                          ),
                        const Spacer(),
                        if (tag.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            color: accent,
                            child: Text(tag, style: TextStyle(color: onAccent, fontSize: 14, fontWeight: FontWeight.w800, letterSpacing: 2)),
                          ),
                        const SizedBox(height: 12),
                        if (sel != null)
                          SizedBox(
                            width: size.width * 0.62,
                            child: Text(
                              sel.title.toUpperCase(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: _titleStyle(u.style, 76, Colors.white),
                            ),
                          ),
                        const SizedBox(height: 10),
                        if (sel != null)
                          Text(
                            [if (sel.year != null) '${sel.year}', '#${_sel + 1} of ${films.length} in ${_order.toLowerCase()}'].join('  ·  '),
                            style: const TextStyle(color: Color(0xFFDCD5EA), fontSize: 17, letterSpacing: 1),
                          ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            if (next != null)
                              _Big(
                                focusNode: _playFocus,
                                autofocus: widget.startAt == null,
                                label: 'PLAY ${next.title.toUpperCase()}',
                                icon: Icons.play_arrow_rounded,
                                bg: accent,
                                fg: onAccent,
                                onTap: _playNext,
                              ),
                            if (next != null) const SizedBox(width: 12),
                            if (sel != null)
                              _Big(
                                focusNode: _detailsFocus,
                                label: 'DETAILS',
                                bg: Colors.black.withValues(alpha: 0.4),
                                fg: Colors.white,
                                border: true,
                                autofocus: next == null && widget.startAt == null,
                                onTap: () => _openFilm(context, sel),
                              ),
                          ],
                        ),
                        const SizedBox(height: 22),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '${films.isEmpty ? 0 : (u.watched * 100 / films.length).round()}%',
                              style: const TextStyle(color: Colors.white, fontSize: 38, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(width: 12),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                '${u.watched} of ${films.length} watched · ${u.owned} in your library',
                                style: const TextStyle(color: Color(0xFFCFC7DE), fontSize: 15),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            for (var i = 0; i < films.length; i++) ...[
                              Expanded(
                                child: Container(
                                  height: 12,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(2),
                                    color: films[i].played
                                        ? Colors.white
                                        : films[i] == next
                                        ? accent
                                        : Colors.white.withValues(alpha: 0.16),
                                    border: i == _sel ? Border.all(color: accent, width: 2) : null,
                                  ),
                                ),
                              ),
                              if (i < films.length - 1) const SizedBox(width: 5),
                            ],
                          ],
                        ),
                        const SizedBox(height: 20),
                        Center(
                          child: Text(
                            '▼  THE ROAD',
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 14, letterSpacing: 4),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            _Road(
              films: films,
              accent: accent,
              style: u.style,
              selected: _sel,
              next: next,
              nodeFor: _node,
              onFocus: (i) {
                unawaited(_pick(i));
              },
              onOpen: (f) => _openFilm(context, f),
              onUpFromFirst: _toTop,
            ),
            const SizedBox(height: 80),
          ],
        ),
      ),
        ],
      ),
    );
  }
}

/// Lenny: opens a universe from a film's page, showing its progress while
/// the franchises are worked out the first time.
class _UniverseLoader extends StatefulWidget {
  const _UniverseLoader({required this.id, this.startAt});
  final String id;
  final String? startAt;

  @override
  State<_UniverseLoader> createState() => _UniverseLoaderState();
}

class _UniverseLoaderState extends State<_UniverseLoader> {
  bool _missing = false;

  @override
  void initState() {
    super.initState();
    unawaited(PlusUniverses.load().then((all) {
      if (!mounted) return;
      final u = all.where((u) => u.id == widget.id).firstOrNull;
      if (u == null) {
        setState(() => _missing = true);
        return;
      }
      unawaited(Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => PlusUniverseScreen(universe: u, startAt: widget.startAt)),
      ));
    }));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF0B0A0D),
    body: Center(
      child: _missing
          ? const Text("That universe isn't there any more.", style: TextStyle(color: Colors.white, fontSize: 18))
          : ValueListenableBuilder<String?>(
              valueListenable: PlusUniverses.progress,
              builder: (_, text, _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(text ?? 'Opening…', style: const TextStyle(color: Color(0xFFCFC7DE), fontSize: 16)),
                ],
              ),
            ),
    ),
  );
}

/// Lenny: adds a film of yours to a universe, or to a new one, or takes it
/// out of one you added it to.
Future<void> showPlusUniversePicker(
  BuildContext context, {
  required String plexId,
  required String title,
  int? year,
}) async {
  final picked = await showDialog<Object>(
    context: context,
    builder: (_) => _UniversePicker(plexId: plexId, title: title),
  );
  if (picked == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (picked is (String, bool)) {
    final (id, remove) = picked;
    final name = PlusUniverses.last.where((u) => u.id == id).firstOrNull?.name ?? 'the universe';
    if (remove) {
      await PlusUniverses.removeFilm(id, plexId);
      messenger?.showSnackBar(SnackBar(content: Text('Taken out of $name.')));
    } else {
      await PlusUniverses.addFilm(universeId: id, plexId: plexId, title: title, year: year);
      messenger?.showSnackBar(SnackBar(content: Text('Added to $name.')));
    }
    return;
  }
  if (picked == 'new' && context.mounted) {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New universe'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Its name'),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(controller.text), child: const Text('Make it')),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    await PlusUniverses.addFilm(newName: name, plexId: plexId, title: title, year: year);
    messenger?.showSnackBar(SnackBar(content: Text('Made ${name.trim()} with $title in it.')));
  }
}

class _UniversePicker extends StatefulWidget {
  const _UniversePicker({required this.plexId, required this.title});
  final String plexId;
  final String title;

  @override
  State<_UniversePicker> createState() => _UniversePickerState();
}

class _UniversePickerState extends State<_UniversePicker> {
  List<PlusUniverse>? _all;
  final _byHand = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(() async {
      final all = [...await PlusUniverses.load()]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      for (final u in all) {
        if (await PlusUniverses.addedByHand(u.id, widget.plexId)) _byHand.add(u.id);
      }
      if (mounted) setState(() => _all = all);
    }());
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    return AlertDialog(
      title: Text('Add ${widget.title} to a universe'),
      content: SizedBox(
        width: 520,
        height: 440,
        child: all == null
            ? Center(
                child: ValueListenableBuilder<String?>(
                  valueListenable: PlusUniverses.progress,
                  builder: (_, text, _) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [const CircularProgressIndicator(), const SizedBox(height: 12), Text(text ?? 'Loading universes…')],
                  ),
                ),
              )
            : ListView(
                children: [
                  ListTile(
                    autofocus: true,
                    leading: const Icon(Icons.add_rounded),
                    title: const Text('New universe…'),
                    onTap: () => Navigator.of(context).pop('new'),
                  ),
                  for (final u in all)
                    () {
                      final inIt = u.films.any((f) => f.plexId == widget.plexId);
                      final mine = _byHand.contains(u.id);
                      return ListTile(
                        leading: Icon(inIt ? Icons.check_rounded : Icons.route_rounded),
                        title: Text(u.name),
                        subtitle: Text(
                          mine
                              ? 'Added by you · choose to take it out'
                              : inIt
                              ? 'Already in it'
                              : '${u.films.length} films',
                        ),
                        enabled: mine || !inIt,
                        onTap: () => Navigator.of(context).pop((u.id, mine)),
                      );
                    }(),
                ],
              ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
    );
  }
}

class _Road extends StatelessWidget {
  const _Road({
    required this.films,
    required this.accent,
    required this.style,
    required this.selected,
    required this.next,
    required this.nodeFor,
    required this.onFocus,
    required this.onOpen,
    required this.onUpFromFirst,
  });

  final List<PlusUniverseFilm> films;
  final Color accent;
  final String style;
  final int selected;
  final PlusUniverseFilm? next;
  final FocusNode Function(int) nodeFor;
  final void Function(int) onFocus;
  final void Function(PlusUniverseFilm) onOpen;
  final VoidCallback onUpFromFirst;

  static const _step = 190.0;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return SizedBox(
      height: films.length * _step + 40,
      child: Stack(
        children: [
          Positioned.fill(child: CustomPaint(painter: _RoadPainter(count: films.length, step: _step, accent: accent))),
          for (var i = 0; i < films.length; i++)
            Positioned(
              top: i * _step + 10,
              left: i.isEven ? 0 : w / 2 - 50,
              width: w / 2 + 50,
              child: _Stop(
                film: films[i],
                index: i,
                left: i.isEven,
                accent: accent,
                style: style,
                selected: i == selected,
                isNext: films[i] == next,
                chapter: films[i].chapter,
                focusNode: nodeFor(i),
                onFocus: () => onFocus(i),
                onOpen: () => onOpen(films[i]),
                onUp: i == 0 ? onUpFromFirst : () => nodeFor(i - 1).requestFocus(),
                onDown: i == films.length - 1 ? null : () => nodeFor(i + 1).requestFocus(),
              ),
            ),
        ],
      ),
    );
  }
}

class _RoadPainter extends CustomPainter {
  _RoadPainter({required this.count, required this.step, required this.accent});
  final int count;
  final double step;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    if (count == 0) return;
    final path = Path();
    double xFor(int i) => i.isEven ? size.width / 2 - 70 : size.width / 2 + 70;
    path.moveTo(size.width / 2, 0);
    for (var i = 0; i < count; i++) {
      final y = i * step + 94;
      final prevY = i == 0 ? 0.0 : (i - 1) * step + 94;
      final prevX = i == 0 ? size.width / 2 : xFor(i - 1);
      path.cubicTo(prevX, prevY + step * 0.5, xFor(i), y - step * 0.5, xFor(i), y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.08)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 34
        ..strokeCap = StrokeCap.round,
    );
    final dash = Paint()
      ..color = accent.withValues(alpha: 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    for (final metric in path.computeMetrics()) {
      for (double d = 0; d < metric.length; d += 26) {
        canvas.drawPath(metric.extractPath(d, d + 14), dash);
      }
    }
  }

  @override
  bool shouldRepaint(_RoadPainter old) => old.count != count || old.accent != accent;
}

class _Stop extends StatelessWidget {
  const _Stop({
    required this.film,
    required this.index,
    required this.left,
    required this.accent,
    required this.style,
    required this.selected,
    required this.isNext,
    required this.chapter,
    required this.focusNode,
    required this.onFocus,
    required this.onOpen,
    required this.onUp,
    this.onDown,
  });

  final PlusUniverseFilm film;
  final int index;
  final bool left;
  final Color accent;
  final String style;
  final bool selected;
  final bool isNext;
  final String? chapter;
  final FocusNode focusNode;
  final VoidCallback onFocus;
  final VoidCallback onOpen;
  final VoidCallback onUp;
  final VoidCallback? onDown;

  @override
  Widget build(BuildContext context) {
    final poster = _poster(film);
    final state = film.played
        ? 'WATCHED'
        : isNext
        ? 'NEXT UP'
        : film.owned
        ? 'IN YOUR LIBRARY'
        : 'NOT IN YOUR LIBRARY';
    final card = Opacity(
      opacity: film.owned ? 1 : 0.5,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: selected ? 128 : 116,
        height: selected ? 186 : 168,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: const Color(0xFF231C33),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? accent : (film.owned ? Colors.transparent : Colors.white38),
            width: selected ? 3 : 2,
          ),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 24, offset: Offset(0, 12))],
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (poster != null) _lennyImage(poster, width: 360),
            if (film.played || !film.owned)
              Center(
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
                  child: Icon(film.played ? Icons.check_rounded : Icons.add_rounded, color: Colors.white),
                ),
              ),
          ],
        ),
      ),
    );
    final words = SizedBox(
      width: 300,
      child: Column(
        crossAxisAlignment: left ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (chapter != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(chapter!.toUpperCase(), style: TextStyle(color: accent, fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 2)),
            ),
          Text(
            film.title.toUpperCase(),
            textAlign: left ? TextAlign.right : TextAlign.left,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: _titleStyle(style, 24, film.owned ? Colors.white : const Color(0xFF9A93A8)),
          ),
          const SizedBox(height: 4),
          Text(
            [if (film.year != null) '${film.year}', state].join(' · '),
            style: TextStyle(
              color: selected ? accent : (film.played ? const Color(0xFF9BE3B8) : const Color(0xFFB8AFCB)),
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
            ),
          ),
        ],
      ),
    );
    return Focus(
      focusNode: focusNode,
      onFocusChange: (f) {
        if (!f) return;
        onFocus();
        Scrollable.ensureVisible(context, alignment: 0.5, duration: const Duration(milliseconds: 250));
      },
      onKeyEvent: (_, e) {
        if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
        final k = e.logicalKey;
        if (k == LogicalKeyboardKey.arrowUp) {
          onUp();
          return KeyEventResult.handled;
        }
        if (k == LogicalKeyboardKey.arrowDown) {
          onDown?.call();
          return KeyEventResult.handled;
        }
        if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) {
          return KeyEventResult.handled;
        }
        if (e is KeyDownEvent &&
            (k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.gameButtonA)) {
          onOpen();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: () {
          focusNode.requestFocus();
          onOpen();
        },
        child: Row(
          mainAxisAlignment: left ? MainAxisAlignment.end : MainAxisAlignment.start,
          children: left
              ? [words, const SizedBox(width: 22), card, const SizedBox(width: 24)]
              : [const SizedBox(width: 24), card, const SizedBox(width: 22), words],
        ),
      ),
    );
  }
}

class _Chip extends StatefulWidget {
  const _Chip({required this.label, required this.on, required this.accent, required this.onTap});
  final String label;
  final bool on;
  final Color accent;
  final VoidCallback onTap;

  @override
  State<_Chip> createState() => _ChipState();
}

class _ChipState extends State<_Chip> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (_, e) {
        if (e is KeyDownEvent &&
            (e.logicalKey == LogicalKeyboardKey.select || e.logicalKey == LogicalKeyboardKey.enter)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: _focused ? Colors.white : (widget.on ? Colors.white.withValues(alpha: 0.14) : Colors.transparent),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: widget.on ? Colors.white54 : Colors.white24),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              color: _focused ? Colors.black : Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
            ),
          ),
        ),
      ),
    );
  }
}

class _Big extends StatefulWidget {
  const _Big({
    required this.label,
    required this.bg,
    required this.fg,
    required this.onTap,
    this.icon,
    this.border = false,
    this.focusNode,
    this.autofocus = false,
  });

  final String label;
  final Color bg;
  final Color fg;
  final IconData? icon;
  final bool border;
  final VoidCallback onTap;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  State<_Big> createState() => _BigState();
}

class _BigState extends State<_Big> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (_, e) {
        if (e is KeyDownEvent &&
            (e.logicalKey == LogicalKeyboardKey.select || e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.gameButtonA)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _focused ? 1.06 : 1,
          duration: const Duration(milliseconds: 120),
          child: Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 24),
            decoration: BoxDecoration(
              color: widget.bg,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: _focused ? Colors.white : (widget.border ? Colors.white38 : Colors.transparent), width: _focused ? 3 : 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.icon != null) ...[Icon(widget.icon, color: widget.fg), const SizedBox(width: 8)],
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: widget.fg, fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: 1.5),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lenny: box art kept on the device after the first look, so it doesn't
/// load again each visit, and decoded no larger than it's shown.
Widget _lennyImage(String url, {required int width}) => CachedNetworkImage(
  imageUrl: url,
  fit: BoxFit.cover,
  memCacheWidth: width,
  fadeInDuration: const Duration(milliseconds: 120),
  fadeOutDuration: Duration.zero,
  placeholder: (_, _) => const SizedBox.shrink(),
  errorWidget: (_, _, _) => const SizedBox.shrink(),
);
