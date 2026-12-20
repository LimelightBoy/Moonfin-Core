import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/services/plus_collections.dart';
import '../../../data/services/plus_saved.dart';
import '../../widgets/plus/plus_save_dialogs.dart';
import 'plus_saved_details_screen.dart';

/// Lenny: the "Suggested collections" row at the top of Films. Up leaves it
/// for whatever sits above the grid; Down goes to the first film.
class PlusCollectionsRow extends StatefulWidget {
  const PlusCollectionsRow({
    super.key,
    required this.collections,
    required this.focusNode,
    required this.onUp,
    required this.onDown,
    required this.padding,
    this.onFocused,
  });

  static const height = 300.0;

  final List<PlusCollection> collections;

  /// Given to the tile that was focused last, so coming back lands there.
  final FocusNode focusNode;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final double padding;

  /// Lenny: tells the screen which collection is highlighted, so its name
  /// shows at the top like a film's.
  final void Function(PlusCollection collection)? onFocused;

  @override
  State<PlusCollectionsRow> createState() => _PlusCollectionsRowState();
}

class _PlusCollectionsRowState extends State<PlusCollectionsRow> {
  int _last = 0;

  // One node per tile, moved between by hand: the page's grid otherwise
  // takes left and right and drops the cursor into the row below.
  final List<FocusNode> _nodes = [];

  FocusNode _node(int i) {
    while (_nodes.length <= i) {
      _nodes.add(FocusNode(debugLabel: 'LennyCollectionTile${_nodes.length}'));
    }
    return _nodes[i];
  }

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_forward);
  }

  /// The row's own node passes focus on to the tile last used.
  void _forward() {
    if (widget.focusNode.hasPrimaryFocus && widget.collections.isNotEmpty) {
      _node(_last.clamp(0, widget.collections.length - 1)).requestFocus();
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_forward);
    for (final n in _nodes) {
      n.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.collections;
    if (_last >= list.length) _last = 0;
    return Focus(
      focusNode: widget.focusNode,
      child: SizedBox(
      height: PlusCollectionsRow.height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(widget.padding, 18, widget.padding, 12),
            child: const Text(
              'Suggested collections',
              style: TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              padding: EdgeInsets.symmetric(horizontal: widget.padding),
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(width: 16),
              itemBuilder: (context, i) => _CollectionTile(
                collection: list[i],
                focusNode: _node(i),
                onLeft: i > 0 ? () => _node(i - 1).requestFocus() : null,
                onRight: i < list.length - 1 ? () => _node(i + 1).requestFocus() : null,
                onFocus: () {
                  _last = i;
                  widget.onFocused?.call(list[i]);
                },
                onUp: widget.onUp,
                onDown: widget.onDown,
                onOpen: () => unawaited(
                  Navigator.of(context, rootNavigator: true).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PlusCollectionScreen(collection: list[i]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    );
  }
}

bool _isOk(KeyEvent e) =>
    e.logicalKey == LogicalKeyboardKey.select ||
    e.logicalKey == LogicalKeyboardKey.enter ||
    e.logicalKey == LogicalKeyboardKey.numpadEnter ||
    e.logicalKey == LogicalKeyboardKey.gameButtonA;

class _CollectionTile extends StatefulWidget {
  const _CollectionTile({
    required this.collection,
    required this.onFocus,
    required this.onUp,
    required this.onDown,
    required this.onOpen,
    this.focusNode,
    this.onLeft,
    this.onRight,
  });

  final VoidCallback? onLeft;
  final VoidCallback? onRight;
  final PlusCollection collection;
  final FocusNode? focusNode;
  final VoidCallback onFocus;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final VoidCallback onOpen;

  @override
  State<_CollectionTile> createState() => _CollectionTileState();
}

class _CollectionTileState extends State<_CollectionTile> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.collection;
    final art = c.backdrop ?? c.poster ?? c.films.firstOrNull?.poster;
    final sub = [
      '${c.films.length} films',
      ?c.service,
    ].join(' · ');
    return Focus(
      focusNode: widget.focusNode,
      onFocusChange: (f) {
        setState(() => _focused = f);
        if (f) {
          widget.onFocus();
          Scrollable.ensureVisible(
            context,
            alignment: 0.5,
            duration: const Duration(milliseconds: 150),
          );
        }
      },
      onKeyEvent: (_, e) {
        if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        if (e.logicalKey == LogicalKeyboardKey.arrowUp) {
          widget.onUp();
          return KeyEventResult.handled;
        }
        if (e.logicalKey == LogicalKeyboardKey.arrowDown) {
          widget.onDown();
          return KeyEventResult.handled;
        }
        if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
          widget.onLeft?.call();
          return KeyEventResult.handled;
        }
        if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
          widget.onRight?.call();
          return KeyEventResult.handled;
        }
        if (e is KeyDownEvent && _isOk(e)) {
          widget.onOpen();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onOpen,
        child: AnimatedScale(
          scale: _focused ? 1.05 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 340,
            decoration: BoxDecoration(
              color: const Color(0xFF1C2E38),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _focused ? Colors.white : const Color(0x1FFFFFFF),
                width: _focused ? 3 : 1,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (art != null)
                  Image.network(
                    art,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0xE6000000)],
                      stops: [0.35, 1],
                    ),
                  ),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 14,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        sub,
                        style: const TextStyle(color: Colors.white70, fontSize: 14),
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

/// Lenny: a suggested collection's films, in order, with where each plays.
/// OK opens a film's details; green saves it to Lenny.
class PlusCollectionScreen extends StatefulWidget {
  const PlusCollectionScreen({super.key, required this.collection});

  final PlusCollection collection;

  @override
  State<PlusCollectionScreen> createState() => _PlusCollectionScreenState();
}

class _PlusCollectionScreenState extends State<PlusCollectionScreen> {
  static const _bg = Color(0xFF0B1C24);
  final _services = <int, String?>{};

  @override
  void initState() {
    super.initState();
    unawaited(_loadServices());
  }

  Future<void> _loadServices() async {
    await Future.wait([
      for (final f in widget.collection.films)
        PlusCollections.serviceFor(f.tmdbId).then((s) {
          if (mounted) setState(() => _services[f.tmdbId] = s);
        }).catchError((Object _) {}),
    ]);
  }

  String _keyFor(PlusCollectionFilm f) => PlusQuickSave.keyFor(
    name: f.title,
    type: 'Movie',
    service: _services[f.tmdbId],
  );

  void _open(PlusCollectionFilm f) {
    final key = _keyFor(f);
    unawaited(
      PlusSavedDetailsScreen.open(
        context,
        key,
        preview: PlusSavedTitle(
          url: key,
          title: f.title,
          kind: PlusSavedKind.film,
          poster: f.poster,
          year: f.year,
          service: _services[f.tmdbId],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.collection;
    return Scaffold(
      backgroundColor: _bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (c.backdrop != null)
            Positioned(
              top: 0,
              right: 0,
              width: MediaQuery.sizeOf(context).width * 0.7,
              height: MediaQuery.sizeOf(context).height * 0.7,
              child: Image.network(
                c.backdrop!,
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
                stops: [0.35, 0.75],
              ),
            ),
          ),
          ListView(
            padding: const EdgeInsets.fromLTRB(64, 56, 64, 48),
            children: [
              Text(
                c.name,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 44,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${c.films.length} films'
                '${c.films.isEmpty ? '' : ' · ${c.films.first.year ?? ''}–${c.films.last.year ?? ''}'}',
                style: const TextStyle(color: Color(0xFFDFE7EC), fontSize: 17),
              ),
              if ((c.overview ?? '').isNotEmpty) ...[
                const SizedBox(height: 14),
                SizedBox(
                  width: 760,
                  child: Text(
                    c.overview!,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFEEF2F4),
                      fontSize: 17,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 32),
              const Text(
                'OK for details  ·  Green to save to Lenny',
                style: TextStyle(color: Colors.white54, fontSize: 14),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 330,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  itemCount: c.films.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 18),
                  itemBuilder: (context, i) {
                    final f = c.films[i];
                    return _FilmCard(
                      autofocus: i == 0,
                      film: f,
                      service: _services[f.tmdbId],
                      savedKey: _keyFor(f),
                      onOpen: () => _open(f),
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FilmCard extends StatefulWidget {
  const _FilmCard({
    required this.film,
    required this.service,
    required this.savedKey,
    required this.onOpen,
    this.autofocus = false,
  });

  final PlusCollectionFilm film;
  final String? service;
  final String savedKey;
  final VoidCallback onOpen;
  final bool autofocus;

  @override
  State<_FilmCard> createState() => _FilmCardState();
}

class _FilmCardState extends State<_FilmCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final f = widget.film;
    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (v) {
        setState(() => _focused = v);
        if (v) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.5,
            duration: const Duration(milliseconds: 150),
          );
        }
      },
      onKeyEvent: (_, e) {
        if (PlusQuickSave.handleKey(
          context,
          e,
          name: f.title,
          type: 'Movie',
          poster: f.poster,
          year: f.year,
          service: widget.service,
        )) {
          return KeyEventResult.handled;
        }
        if (e is KeyDownEvent && _isOk(e)) {
          widget.onOpen();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onOpen,
        child: SizedBox(
          width: 170,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: 170,
                height: 255,
                decoration: BoxDecoration(
                  color: const Color(0xFF1C2E38),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _focused ? Colors.white : Colors.transparent,
                    width: 3,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (f.poster != null)
                      Image.network(
                        f.poster!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: PlusSavedTick(savedKey: widget.savedKey),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                f.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                [if (f.year != null) '${f.year}', widget.service ?? 'Not on your services'].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white60, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
