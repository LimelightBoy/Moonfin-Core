import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/services/plus_genre_streaming.dart';
import '../../../data/services/plus_saved.dart';
import '../../widgets/plus/plus_save_dialogs.dart';
import 'plus_saved_details_screen.dart';

/// Lenny: a genre page's "On your streaming services" row, above your own
/// titles. OK opens a title's details (with where to watch it); green saves
/// it to Lenny. Up leaves it for whatever sits above; Down goes to the grid.
class PlusGenreStreamingRow extends StatefulWidget {
  const PlusGenreStreamingRow({
    super.key,
    required this.titles,
    required this.focusNode,
    required this.onUp,
    required this.onDown,
    required this.padding,
    this.onFocused,
  });

  static const height = 360.0;

  final List<PlusGenreTitle> titles;
  final FocusNode focusNode;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final double padding;
  final void Function(PlusGenreTitle title)? onFocused;

  @override
  State<PlusGenreStreamingRow> createState() => _PlusGenreStreamingRowState();
}

class _PlusGenreStreamingRowState extends State<PlusGenreStreamingRow> {
  int _last = 0;

  // One node per tile, moved between by hand: the page around the row
  // takes left and right for itself otherwise.
  final List<FocusNode> _nodes = [];

  FocusNode _node(int i) {
    while (_nodes.length <= i) {
      _nodes.add(FocusNode(debugLabel: 'LennyGenreTile${_nodes.length}'));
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
    if (widget.focusNode.hasPrimaryFocus && widget.titles.isNotEmpty) {
      _node(_last.clamp(0, widget.titles.length - 1)).requestFocus();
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

  static String keyFor(PlusGenreTitle t) => PlusQuickSave.keyFor(
    name: t.name,
    type: t.isShow ? 'Series' : 'Movie',
    service: t.service,
  );

  void _open(PlusGenreTitle t) {
    final key = keyFor(t);
    unawaited(
      PlusSavedDetailsScreen.open(
        context,
        key,
        preview: PlusSavedTitle(
          url: key,
          title: t.name,
          kind: t.isShow ? PlusSavedKind.show : PlusSavedKind.film,
          poster: t.poster,
          year: t.year,
          service: t.service,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.titles;
    if (_last >= list.length) _last = 0;
    return Focus(
      focusNode: widget.focusNode,
      child: SizedBox(
      height: PlusGenreStreamingRow.height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(widget.padding, 18, widget.padding, 12),
            child: const Text(
              'On your streaming services',
              style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700),
            ),
          ),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              padding: EdgeInsets.symmetric(horizontal: widget.padding),
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(width: 16),
              itemBuilder: (context, i) => _Tile(
                title: list[i],
                savedKey: keyFor(list[i]),
                focusNode: _node(i),
                onFocus: () {
                  _last = i;
                  widget.onFocused?.call(list[i]);
                },
                onLeft: i > 0 ? () => _node(i - 1).requestFocus() : null,
                onRight: i < list.length - 1 ? () => _node(i + 1).requestFocus() : null,
                onUp: widget.onUp,
                onDown: widget.onDown,
                onOpen: () => _open(list[i]),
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

class _Tile extends StatefulWidget {
  const _Tile({
    required this.title,
    required this.savedKey,
    required this.onFocus,
    required this.onUp,
    required this.onDown,
    required this.onOpen,
    this.focusNode,
    this.onLeft,
    this.onRight,
  });

  final PlusGenreTitle title;
  final String savedKey;
  final FocusNode? focusNode;
  final VoidCallback onFocus;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final VoidCallback onOpen;
  final VoidCallback? onLeft;
  final VoidCallback? onRight;

  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.title;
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
        if (PlusQuickSave.handleKey(
          context,
          e,
          name: t.name,
          type: t.isShow ? 'Series' : 'Movie',
          poster: t.poster,
          year: t.year,
          service: t.service,
        )) {
          return KeyEventResult.handled;
        }
        if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
        if (e.logicalKey == LogicalKeyboardKey.arrowUp) {
          widget.onUp();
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
        if (e.logicalKey == LogicalKeyboardKey.arrowDown) {
          widget.onDown();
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
                    if (t.poster != null)
                      Image.network(
                        t.poster!,
                        fit: BoxFit.cover,
                        cacheWidth: 340,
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
                t.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
              ),
              Text(
                [if (t.year != null) '${t.year}', t.service].join(' · '),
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
