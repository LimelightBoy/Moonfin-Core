import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/services/plus_saved.dart';
import '../../../data/services/plus_startup.dart';
import '../../../data/services/plus_title_match.dart';

/// Lenny: the remote's coloured buttons. Green saves, red removes.
bool plusIsGreenKey(KeyEvent event) =>
    event is KeyDownEvent &&
    (event.logicalKey == LogicalKeyboardKey.colorF1Green ||
        event.physicalKey == PhysicalKeyboardKey.f2 ||
        event.logicalKey == LogicalKeyboardKey.f2);

bool plusIsRedKey(KeyEvent event) =>
    event is KeyDownEvent &&
    (event.logicalKey == LogicalKeyboardKey.colorF0Red ||
        event.physicalKey == PhysicalKeyboardKey.f1 ||
        event.logicalKey == LogicalKeyboardKey.f1);

class _Choice<T> {
  const _Choice(this.label, this.value, {this.icon});
  final String label;
  final T value;
  final IconData? icon;
}

/// A dialog of big buttons for the remote. The first choice starts
/// highlighted; OK picks, Back cancels and says so.
Future<T?> _choose<T>(
  BuildContext context, {
  required String title,
  String? message,
  required List<_Choice<T>> choices,
}) async {
  final picked = await showDialog<T>(
    context: context,
    useRootNavigator: true,
    barrierColor: Colors.black87,
    builder: (context) => Dialog(
      backgroundColor: const Color(0xFF15121C),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Color(0x33FFFFFF)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 28, 32, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Text(
                  message,
                  style: const TextStyle(color: Colors.white70, fontSize: 16),
                ),
              ),
            ],
            const SizedBox(height: 22),
            FocusTraversalGroup(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, c) in choices.indexed) ...[
                    if (i > 0) const SizedBox(width: 14),
                    _BigButton(
                      label: c.label,
                      icon: c.icon,
                      autofocus: i == 0,
                      onPressed: () => Navigator.of(context).pop(c.value),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'OK to choose  ·  Back to cancel',
              style: TextStyle(color: Colors.white38, fontSize: 13),
            ),
          ],
        ),
      ),
    ),
  );
  return picked;
}

class _BigButton extends StatefulWidget {
  const _BigButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.autofocus = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback onPressed;
  final bool autofocus;

  @override
  State<_BigButton> createState() => _BigButtonState();
}

class _BigButtonState extends State<_BigButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final fg = _focused ? const Color(0xFF15121C) : Colors.white;
    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (f) => setState(() => _focused = f),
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
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
          decoration: BoxDecoration(
            color: _focused ? Colors.white : const Color(0x1FFFFFFF),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: _focused ? const Color(0xFFA06CF0) : Colors.white24,
              width: _focused ? 3 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, color: fg, size: 22),
                const SizedBox(width: 10),
              ],
              Text(
                widget.label,
                style: TextStyle(
                  color: fg,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void _notice(String text) =>
    PlusStartup.showNotice(text, hideAfter: const Duration(seconds: 3));

/// Asks where to save [title] and saves it there. [allowChannel] adds Live TV
/// for a live stream.
Future<bool> plusAskToSave(
  BuildContext context, {
  required String url,
  required String title,
  String? poster,
  String? service,
  bool allowChannel = false,
  PlusSavedKind? onlyKind,
  List<String> otherTitles = const [],
}) async {
  final existing = await PlusSaved.find(url);
  if (!context.mounted) return false;
  if (existing != null) {
    _notice('Already saved to ${_where(existing.kind)}');
    return false;
  }
  // Lenny: the proper cover, title and year, so the tile matches the rest
  // of the library. Live streams keep the page's own details.
  PlusTitleMatch? match;
  if (onlyKind != PlusSavedKind.channel) {
    _notice('Looking up "$title"…');
    for (final candidate in [title, ...otherTitles]) {
      match = await PlusTitleMatcher.find(candidate);
      if (match != null) break;
    }
    if (!context.mounted) return false;
  }
  final shownTitle = match?.label ?? title;
  final kind = await _choose<PlusSavedKind?>(
    context,
    title: 'Save "$shownTitle"?',
    message: match != null
        ? 'Found it with its cover and year. Choose where it goes in Lenny.'
        : 'Choose where it goes in Lenny.',
    choices: [
      const _Choice('No', null, icon: Icons.close_rounded),
      if (onlyKind == null || onlyKind == PlusSavedKind.film)
        const _Choice('Films', PlusSavedKind.film, icon: Icons.movie_outlined),
      if (onlyKind == null || onlyKind == PlusSavedKind.show)
        const _Choice('TV shows', PlusSavedKind.show, icon: Icons.tv_rounded),
      if (allowChannel || onlyKind == PlusSavedKind.channel)
        const _Choice(
          'Live TV',
          PlusSavedKind.channel,
          icon: Icons.live_tv_rounded,
        ),
    ],
  );
  if (kind == null) {
    _notice('Cancelled');
    return false;
  }
  await PlusSaved.save(
    PlusSavedTitle(
      url: url,
      title: kind == PlusSavedKind.channel ? title : (match?.title ?? title),
      kind: kind,
      poster: kind == PlusSavedKind.channel
          ? poster
          : (match?.poster ?? poster),
      service: service,
      savedAt: DateTime.now(),
      year: kind == PlusSavedKind.channel ? null : match?.year,
    ),
  );
  _notice(
    'Added "${kind == PlusSavedKind.channel ? title : shownTitle}" '
    'to ${_where(kind)}',
  );
  return true;
}

/// Asks before removing a saved title.
Future<bool> plusAskToRemove(
  BuildContext context, {
  required String url,
}) async {
  final existing = await PlusSaved.find(url);
  if (!context.mounted) return false;
  if (existing == null) {
    _notice("This isn't saved in Lenny");
    return false;
  }
  final yes = await _choose<bool>(
    context,
    title: 'Remove "${existing.title}"?',
    message: 'It comes out of ${_where(existing.kind)}.',
    choices: const [
      _Choice('No', false, icon: Icons.close_rounded),
      _Choice('Yes, remove', true, icon: Icons.delete_outline_rounded),
    ],
  );
  if (yes != true) {
    _notice('Cancelled');
    return false;
  }
  await PlusSaved.remove(url);
  _notice('Removed "${existing.title}" from ${_where(existing.kind)}');
  return true;
}

String _where(PlusSavedKind kind) => switch (kind) {
  PlusSavedKind.film => 'Films',
  PlusSavedKind.show => 'TV shows',
  PlusSavedKind.channel => 'Live TV (Web channels)',
};

/// Opens a saved title: a website in Lenny's browser, a service's app.
typedef PlusOpenSaved = Future<void> Function(PlusSavedTitle title);

/// Keeps an unawaited future's errors out of the zone.
void plusFire(Future<Object?> f) => unawaited(f.catchError((_) => null));
