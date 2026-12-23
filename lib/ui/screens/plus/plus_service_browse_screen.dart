import 'dart:async';
import 'plus_saved_details_screen.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:get_it/get_it.dart';

import '../../../data/services/plus_favourites.dart';
import '../../../preference/user_preferences.dart';
import '../../../data/services/plus_streaming.dart';
import '../../../data/services/plus_tmdb.dart';
import '../../../util/seasonal_country.dart';

/// Lenny Hub: one streaming service's UK catalogue, filtered. Films or
/// shows, a genre, Popular or A to Z, with a letter jump down the side.
/// Picking a title opens the service's app on it.
class PlusServiceBrowseScreen extends StatefulWidget {
  const PlusServiceBrowseScreen({super.key, required this.service});

  final PlusStreamingService service;

  static Future<void> open(BuildContext context, PlusStreamingService s) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlusServiceBrowseScreen(service: s),
        ),
      );

  @override
  State<PlusServiceBrowseScreen> createState() =>
      _PlusServiceBrowseScreenState();
}

class _Title {
  const _Title(this.name, this.poster, this.year);
  final String name;
  final String? poster;
  final String? year;
}

class _PlusServiceBrowseScreenState extends State<PlusServiceBrowseScreen> {
  bool _shows = true;
  bool _az = false;
  int? _genre;
  String? _letter;
  Map<int, String> _genres = {};
  final List<_Title> _titles = [];
  int _page = 0;
  bool _loading = false;
  bool _end = false;
  final _scroll = ScrollController();

  static const _letters = '#ABCDEFGHIJKLMNOPQRSTUVWXYZ';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 600) {
        unawaited(_more());
      }
    });
    unawaited(_reload());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final g = await PlusTmdb.instance.genres(_shows ? 'tv' : 'movie');
    _genres = {
      for (final e in g?['genres'] as List? ?? const [])
        if (e is Map && e['id'] is num) (e['id'] as num).toInt(): '${e['name']}',
    };
    setState(() {
      _titles.clear();
      _page = 0;
      _end = false;
    });
    await _more();
  }

  Future<void> _more() async {
    if (_loading || _end) return;
    _loading = true;
    final type = _shows ? 'tv' : 'movie';
    final region = widget.service.regionOr(deviceCountryCode() ?? 'GB');
    final key = GetIt.instance.isRegistered<UserPreferences>()
        ? GetIt.instance<UserPreferences>().get(UserPreferences.tmdbApiKey).trim()
        : '';
    final providerId = await plusProviderId(widget.service, key);
    final data = await PlusTmdb.instance.discover(type, {
      'watch_region': region,
      'with_watch_providers': '$providerId',
      'with_watch_monetization_types': widget.service.monetization,
      'sort_by': _az
          ? (_shows ? 'name.asc' : 'title.asc')
          : 'popularity.desc',
      'include_adult': 'false',
      'language': 'en-GB',
      'page': _page + 1,
      'with_genres': ?_genre?.toString(),
    });
    final results = data?['results'] as List? ?? const [];
    final totalPages = (data?['total_pages'] as num?)?.toInt() ?? 1;
    if (!mounted) return;
    setState(() {
      _page++;
      _end = results.isEmpty || _page >= totalPages || _page >= 25;
      for (final r in results) {
        if (r is! Map) continue;
        final name = '${(_shows ? r['name'] : r['title']) ?? ''}';
        if (name.isEmpty) continue;
        final date = '${(_shows ? r['first_air_date'] : r['release_date']) ?? ''}';
        final poster = r['poster_path'] as String?;
        _titles.add(
          _Title(
            name,
            poster == null ? null : '${PlusTmdb.imageBase}w342$poster',
            date.length >= 4 ? date.substring(0, 4) : null,
          ),
        );
      }
    });
    _loading = false;
  }

  /// A to Z only: loads pages until a title starting with [letter] is in,
  /// then scrolls to it.
  Future<void> _jumpTo(String letter) async {
    setState(() => _letter = letter);
    if (!_az) {
      _az = true;
      await _reload();
    }
    bool starts(_Title t) {
      final c = t.name.isEmpty ? '' : t.name[0].toUpperCase();
      return letter == '#' ? !RegExp('[A-Z]').hasMatch(c) : c.compareTo(letter) >= 0;
    }

    while (!_end && !_titles.any(starts)) {
      await _more();
    }
    final i = _titles.indexWhere(starts);
    if (i < 0 || !_scroll.hasClients) return;
    const perRow = 6;
    final rowHeight = (MediaQuery.sizeOf(context).width - 120) / perRow * 1.5 + 14;
    await _scroll.animateTo(
      (i ~/ perRow) * rowHeight,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
    );
  }

  Future<void> _open(_Title t) async {
    // Lenny: Lenny's details page first.
    await PlusSavedDetailsScreen.openStreaming(
      context,
      name: t.name,
      isShow: _shows,
      service: widget.service.name,
      poster: t.poster,
      year: int.tryParse(t.year ?? ''),
    );
  }

  // ignore: unused_element
  Future<void> _openService(_Title t) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final result = await openPlusStreamingApp(widget.service, t.name);
    if (result == 'missing') {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            "${plusServiceLabel(widget.service)} isn't installed on this TV",
          ),
        ),
      );
    }
  }

  /// Hold OK on a title to add it to (or take it out of) Favourites.
  Future<void> _favourite(_Title t) async {
    final now = await PlusFavourites.toggle(
      name: t.name,
      service: widget.service.name,
      type: _shows ? 'Series' : 'Movie',
      poster: t.poster,
      year: int.tryParse(t.year ?? ''),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          now
              ? '${t.name} added to Favourites.'
              : '${t.name} taken out of Favourites.',
        ),
      ),
    );
  }

  Widget _chip(String label, bool on, VoidCallback onTap) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: ChoiceChip(label: Text(label), selected: on, onSelected: (_) => onTap()),
  );

  Future<void> _pickGenre() async {
    final picked = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Genre'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, -1),
            child: const Text('All genres'),
          ),
          for (final e in _genres.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, e.key),
              child: Text(e.value),
            ),
        ],
      ),
    );
    if (picked == null) return;
    _genre = picked < 0 ? null : picked;
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final label = plusServiceLabel(widget.service);
    return Scaffold(
      backgroundColor: const Color(0xFF14110F),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(48, 20, 48, 6),
              child: Text(
                '$label  ·  UK catalogue  ·  opens in the $label app',
                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(48, 8, 48, 10),
              child: Row(
                children: [
                  _chip('Shows', _shows, () {
                    _shows = true;
                    _genre = null;
                    unawaited(_reload());
                  }),
                  _chip('Films', !_shows, () {
                    _shows = false;
                    _genre = null;
                    unawaited(_reload());
                  }),
                  const SizedBox(width: 12),
                  _chip(_genre == null ? 'All genres' : (_genres[_genre] ?? 'Genre'), _genre != null, _pickGenre),
                  _chip(_az ? 'A to Z' : 'Popular', false, () {
                    _az = !_az;
                    unawaited(_reload());
                  }),
                  const Spacer(),
                  const Text(
                    'Hold OK to add to Favourites · Where-to-watch data by JustWatch',
                    style: TextStyle(color: Color(0xFFBFB8B2), fontSize: 12),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: GridView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(48, 6, 12, 40),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 6,
                        childAspectRatio: 2 / 3,
                        mainAxisSpacing: 14,
                        crossAxisSpacing: 14,
                      ),
                      itemCount: _titles.length,
                      itemBuilder: (context, i) => _PosterCard(
                        title: _titles[i],
                        autofocus: i == 0,
                        onTap: () => _open(_titles[i]),
                        onLongPress: () => _favourite(_titles[i]),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 36,
                    child: ListView(
                      padding: const EdgeInsets.only(right: 12, bottom: 40),
                      children: [
                        for (final l in _letters.split(''))
                          _LetterButton(
                            letter: l,
                            selected: _letter == l,
                            onTap: () => unawaited(_jumpTo(l)),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PosterCard extends StatefulWidget {
  const _PosterCard({
    required this.title,
    required this.onTap,
    required this.onLongPress,
    this.autofocus = false,
  });

  final _Title title;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final bool autofocus;

  @override
  State<_PosterCard> createState() => _PosterCardState();
}

class _PosterCardState extends State<_PosterCard> {
  bool _focused = false;
  bool _held = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.title;
    bool isOk(KeyEvent e) =>
        e.logicalKey == LogicalKeyboardKey.select ||
        e.logicalKey == LogicalKeyboardKey.enter;
    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (_, e) {
        // A short press opens the app; holding OK adds to Favourites.
        if (e is KeyDownEvent && isOk(e)) {
          _held = false;
          return KeyEventResult.handled;
        }
        if (e is KeyRepeatEvent && isOk(e)) {
          if (!_held) {
            _held = true;
            widget.onLongPress();
          }
          return KeyEventResult.handled;
        }
        if (e is KeyUpEvent && isOk(e)) {
          if (!_held) widget.onTap();
          _held = false;
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: AnimatedScale(
          scale: _focused ? 1.06 : 1,
          duration: const Duration(milliseconds: 120),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: const Color(0xFF28221F),
              border: Border.all(
                color: _focused ? const Color(0xFFA06CF0) : Colors.transparent,
                width: 3,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: t.poster == null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(t.name, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                    ),
                  )
                : Image.network(t.poster!, fit: BoxFit.cover),
          ),
        ),
      ),
    );
  }
}

class _LetterButton extends StatefulWidget {
  const _LetterButton({required this.letter, required this.selected, required this.onTap});

  final String letter;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_LetterButton> createState() => _LetterButtonState();
}

class _LetterButtonState extends State<_LetterButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (_, e) {
        if (e is KeyDownEvent &&
            (e.logicalKey == LogicalKeyboardKey.select ||
                e.logicalKey == LogicalKeyboardKey.enter)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _focused ? const Color(0xFFA06CF0) : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            widget.letter,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: _focused
                  ? const Color(0xFF14110F)
                  : widget.selected
                  ? const Color(0xFFA06CF0)
                  : const Color(0xFFBFB8B2),
            ),
          ),
        ),
      ),
    );
  }
}
