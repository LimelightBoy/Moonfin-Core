import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../data/models/aggregated_item.dart';

const _orderKey = 'lenny_apps_order';

/// Lenny: the saved order of Home's apps & sites row, by tile id.
Future<List<String>> plusAppsOrder() async {
  try {
    final p = await SharedPreferences.getInstance();
    return p.getStringList(_orderKey) ?? const [];
  } catch (_) {
    return const [];
  }
}

/// [items] sorted by the saved order; any not in it keep their place after.
List<AggregatedItem> plusSortApps(List<AggregatedItem> items, List<String> order) {
  if (order.isEmpty) return items;
  final rank = {for (var i = 0; i < order.length; i++) order[i]: i};
  final indexed = [for (var i = 0; i < items.length; i++) (i, items[i])];
  indexed.sort((a, b) {
    final ra = rank[a.$2.id] ?? order.length + a.$1;
    final rb = rank[b.$2.id] ?? order.length + b.$1;
    return ra.compareTo(rb);
  });
  return [for (final e in indexed) e.$2];
}

/// Lenny: hold OK on an app on Home to move it. OK picks one up, Up and
/// Down move it, OK puts it down. Returns true if the order changed.
Future<bool> showPlusReorderApps(
  BuildContext context,
  List<AggregatedItem> items, {
  String? startId,
}) async {
  final changed = await showDialog<bool>(
    context: context,
    builder: (_) => _ReorderDialog(items: items, startId: startId),
  );
  return changed == true;
}

String _label(AggregatedItem i) {
  final l = i.rawData['LennyLabel'];
  return l is String && l.isNotEmpty ? l : i.name;
}

class _ReorderDialog extends StatefulWidget {
  const _ReorderDialog({required this.items, this.startId});
  final List<AggregatedItem> items;
  final String? startId;

  @override
  State<_ReorderDialog> createState() => _ReorderDialogState();
}

class _ReorderDialogState extends State<_ReorderDialog> {
  late final List<AggregatedItem> _items = [...widget.items];
  late int _at = (() {
    final i = _items.indexWhere((e) => e.id == widget.startId);
    return i < 0 ? 0 : i;
  })();
  late bool _holding = widget.startId != null;
  bool _changed = false;
  final _focus = FocusNode();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList(_orderKey, [for (final i in _items) i.id]);
    } catch (_) {}
  }

  void _move(int by) {
    final to = _at + by;
    if (to < 0 || to >= _items.length) return;
    setState(() {
      if (_holding) {
        final it = _items.removeAt(_at);
        _items.insert(to, it);
        _changed = true;
      }
      _at = to;
    });
    if (_scroll.hasClients) {
      unawaited(_scroll.animateTo(
        (_at * 52.0 - 104).clamp(0, _scroll.position.maxScrollExtent),
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      ));
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowLeft) {
      _move(-1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.arrowRight) {
      _move(1);
      return KeyEventResult.handled;
    }
    if (e is KeyDownEvent &&
        (k == LogicalKeyboardKey.select ||
            k == LogicalKeyboardKey.enter ||
            k == LogicalKeyboardKey.numpadEnter ||
            k == LogicalKeyboardKey.gameButtonA)) {
      setState(() => _holding = !_holding);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && _changed) unawaited(_save());
      },
      child: AlertDialog(
        title: const Text('Arrange your apps'),
        content: SizedBox(
          width: 420,
          height: 380,
          child: Focus(
            focusNode: _focus,
            autofocus: true,
            onKeyEvent: _onKey,
            child: Column(
              children: [
                Text(
                  _holding
                      ? 'Up and down move ${_label(_items[_at])}. OK puts it down.'
                      : 'Pick an app with up and down, then press OK to move it.',
                  style: const TextStyle(fontSize: 13, color: Colors.white70),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: ListView.builder(
                    controller: _scroll,
                    itemCount: _items.length,
                    itemExtent: 52,
                    itemBuilder: (_, i) {
                      final on = i == _at;
                      return GestureDetector(
                        onTap: () => setState(() {
                          if (_at == i) {
                            _holding = !_holding;
                          } else {
                            _at = i;
                          }
                        }),
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: on
                                ? (_holding ? const Color(0xFFA06CF0) : Colors.white24)
                                : Colors.white10,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Text('${i + 1}', style: const TextStyle(color: Colors.white54)),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  _label(_items[i]),
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white, fontSize: 16),
                                ),
                              ),
                              if (on && _holding) const Icon(Icons.unfold_more, color: Colors.white),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(_changed),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}
