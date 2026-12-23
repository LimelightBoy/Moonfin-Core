import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/services/plus_saved.dart';
import '../../../data/services/plus_web_guide.dart';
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
  String? logo,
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
      title: kind == PlusSavedKind.channel
          ? _streamName(title, otherTitles)
          : (match?.title ?? title),
      kind: kind,
      // A live channel keeps its own logo from the page when there is one.
      poster: kind == PlusSavedKind.channel
          ? (logo ?? poster)
          : (match?.poster ?? poster),
      service: service,
      savedAt: DateTime.now(),
      year: kind == PlusSavedKind.channel ? null : match?.year,
    ),
  );
  // Lenny: a live stream saved to Live TV goes in your favourites too.
  if (kind == PlusSavedKind.channel) await PlusWebFavourites.set(url, true);
  // Lenny: its listings, logo and tidy name straight away, not the next day.
  if (kind == PlusSavedKind.channel) unawaited(PlusWebGuide.refresh(force: true));
  _notice(
    'Added "${kind == PlusSavedKind.channel ? _streamName(title, otherTitles) : shownTitle}" '
    'to ${kind == PlusSavedKind.channel ? 'your Live TV favourites' : _where(kind)}',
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

/// Lenny: one-button saving from any tile. Green adds a title to Films or
/// TV shows by itself (no questions), red removes it after a Yes/No, and a
/// held OK on a remote without coloured buttons offers both.
class PlusQuickSave {
  PlusQuickSave._();

  /// The key a title is saved under.
  static String keyFor({
    required String name,
    required String type,
    String? service,
  }) => service != null ? 'service:$service:$name' : 'title:$type:$name';

  /// Whether a title is saved, from what's loaded already (for ticks).
  static bool isSaved(String key) => PlusSaved.isSavedNow(key);

  static Future<void> add(
    BuildContext context, {
    required String name,
    required String type,
    String? poster,
    int? year,
    String? service,
  }) async {
    final key = keyFor(name: name, type: type, service: service);
    if (await PlusSaved.find(key) != null) {
      _notice('"$name" is already in ${type == 'Series' ? 'TV shows' : 'Films'}');
      return;
    }
    var title = name;
    var shown = year;
    var cover = poster;
    var kind = type == 'Series'
        ? PlusSavedKind.show
        : type == 'Movie'
        ? PlusSavedKind.film
        : null;
    if (cover == null || kind == null) {
      final match = await PlusTitleMatcher.find(year == null ? name : '$name ($year)');
      if (match != null) {
        title = match.title;
        shown ??= match.year;
        cover ??= match.poster;
        kind ??= match.isShow ? PlusSavedKind.show : PlusSavedKind.film;
      }
    }
    kind ??= PlusSavedKind.film;
    await PlusSaved.save(
      PlusSavedTitle(
        url: key,
        title: title,
        kind: kind,
        poster: cover,
        service: service,
        savedAt: DateTime.now(),
        year: shown,
      ),
    );
    _notice('Added "$title" to ${_where(kind)}');
  }

  static Future<void> remove(
    BuildContext context, {
    required String name,
    required String type,
    String? service,
  }) => plusAskToRemove(
    context,
    url: keyFor(name: name, type: type, service: service),
  );

  /// The held-OK menu: Add, Remove or Cancel.
  static Future<void> menu(
    BuildContext context, {
    required String name,
    required String type,
    String? poster,
    int? year,
    String? service,
  }) async {
    final key = keyFor(name: name, type: type, service: service);
    final saved = await PlusSaved.find(key) != null;
    if (!context.mounted) return;
    final pick = await _choose<String>(
      context,
      title: name,
      message: saved
          ? 'This is in your ${type == 'Series' ? 'TV shows' : 'Films'}.'
          : 'Add it to your ${type == 'Series' ? 'TV shows' : 'Films'}?',
      choices: [
        const _Choice('Cancel', 'cancel', icon: Icons.close_rounded),
        if (!saved) const _Choice('Add', 'add', icon: Icons.add_rounded),
        if (saved)
          const _Choice('Remove', 'remove', icon: Icons.delete_outline_rounded),
      ],
    );
    if (!context.mounted) return;
    switch (pick) {
      case 'add':
        await add(
          context,
          name: name,
          type: type,
          poster: poster,
          year: year,
          service: service,
        );
      case 'remove':
        await PlusSaved.remove(key);
        _notice('Removed "$name"');
      default:
        _notice('Cancelled');
    }
  }

  /// Handles green, red and (for [heldOk]) the menu on a tile. Returns
  /// whether the key was used.
  static bool handleKey(
    BuildContext context,
    KeyEvent event, {
    required String name,
    required String type,
    String? poster,
    int? year,
    String? service,
  }) {
    if (plusIsGreenKey(event)) {
      unawaited(add(
        context,
        name: name,
        type: type,
        poster: poster,
        year: year,
        service: service,
      ));
      return true;
    }
    if (plusIsRedKey(event)) {
      unawaited(remove(context, name: name, type: type, service: service));
      return true;
    }
    return false;
  }
}

/// A small tick in a tile's corner once its title is saved.
class PlusSavedTick extends StatelessWidget {
  const PlusSavedTick({super.key, required this.savedKey});

  final String savedKey;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: PlusSaved.changed,
      builder: (context, _, _) => PlusSaved.isSavedNow(savedKey)
          ? Container(
              width: 26,
              height: 26,
              decoration: const BoxDecoration(
                color: Color(0xFFA06CF0),
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: Colors.black54, blurRadius: 4)],
              ),
              child: const Icon(Icons.check_rounded, color: Colors.white, size: 18),
            )
          : const SizedBox.shrink(),
    );
  }
}

/// Lenny: renames a saved title, then looks the new name up so the cover
/// and year follow it. Keeps the old details when nothing matches.
Future<void> plusRenameSaved(BuildContext context, {required String url}) async {
  final existing = await PlusSaved.find(url);
  if (existing == null || !context.mounted) return;
  final controller = TextEditingController(text: existing.title);
  final name = await showDialog<String>(
    context: context,
    useRootNavigator: true,
    builder: (context) => AlertDialog(
      backgroundColor: const Color(0xFF15121C),
      title: const Text('Rename', style: TextStyle(color: Colors.white)),
      content: SizedBox(
        width: 520,
        child: TextField(
          controller: controller,
          autofocus: true,
          style: const TextStyle(color: Colors.white, fontSize: 20),
          decoration: const InputDecoration(
            hintText: 'Title, and the year if you know it',
            hintStyle: TextStyle(color: Colors.white38),
          ),
          textInputAction: TextInputAction.done,
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(controller.text),
          child: const Text('Save and find details'),
        ),
      ],
    ),
  );
  controller.dispose();
  final typed = name?.trim() ?? '';
  if (typed.isEmpty) {
    _notice('Cancelled');
    return;
  }
  _notice('Looking up "$typed"…');
  final match = existing.kind == PlusSavedKind.channel
      ? null
      : await PlusTitleMatcher.find(typed);
  await PlusSaved.save(
    PlusSavedTitle(
      url: existing.url,
      title: match?.title ?? typed,
      kind: existing.kind,
      poster: match?.poster ?? existing.poster,
      service: existing.service,
      savedAt: existing.savedAt,
      year: match?.year ?? PlusTitleMatcher.clean(typed).$2 ?? existing.year,
    ),
  );
  _notice(
    match != null
        ? 'Renamed to "${match.label}" with its cover'
        : 'Renamed to "$typed" (no details found)',
  );
}

/// Lenny: a live stream's own name (the page's heading, say "Sky Sports
/// News"), not the website's, with the site's name trimmed off.
String _streamName(String title, List<String> otherTitles) {
  String trim(String t) => t
      .split(RegExp(r'\s[|–—]\s|\s-\s'))
      .first
      .replaceAll(
        RegExp(r'\b(watch|live stream|stream|live|online|free|hd)\b',
            caseSensitive: false),
        ' ',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final heading = otherTitles.isNotEmpty ? trim(otherTitles.first) : '';
  if (heading.length >= 2 && heading.length <= 60) return heading;
  final own = trim(title);
  return own.isEmpty ? title : own;
}
