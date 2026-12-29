import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/services/plus_documentaries.dart';
import 'plus_web_screen.dart';

/// Lenny: free documentaries from Top Documentary Films and Tubi, by
/// category. The list is kept on the device, so it opens straight away.
class PlusDocumentariesScreen extends StatefulWidget {
  const PlusDocumentariesScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context, rootNavigator: true)
      .push(MaterialPageRoute<void>(builder: (_) => const PlusDocumentariesScreen()));

  @override
  State<PlusDocumentariesScreen> createState() => _PlusDocumentariesScreenState();
}

class _PlusDocumentariesScreenState extends State<PlusDocumentariesScreen> {
  List<PlusDoc>? _docs = PlusDocumentaries.ready;
  String? _error;
  String? _category;

  @override
  void initState() {
    super.initState();
    if (_docs == null) {
      PlusDocumentaries.load().then((v) {
        if (mounted) setState(() => _docs = v);
      }, onError: (Object e) {
        if (mounted) setState(() => _error = '$e'.replaceFirst('Bad state: ', ''));
      });
    }
  }

  /// Lenny: a stock photo for each category (free Unsplash photos), like
  /// the Genres tiles.
  static const _stock = {
    '9/11': '1496588152823-86ff7695e68f',
    'Art and Artists': '1541961017774-22349e4a1262',
    'Biography': '1579618218290-24a26f63a738',
    'Conspiracy': '1618482914248-29272d021005',
    'Crime': '1532077795300-c4b487f601f6',
    'Cryptocurrency': '1518546305927-5a555bb7020d',
    'Drugs': '1631549916768-4119b2e5f926',
    'Economics': '1611974789855-9c2a0a7236a3',
    'Environment': '1615092296061-e2ccfeb2f3d6',
    'Health': '1655313719493-16ebe4906441',
    'History': '1513733582371-0adb4dac50f6',
    'Media': '1504711434969-e33886168f5c',
    'Military and War': '1575419268007-a9a5e6b1ce0b',
    'Mystery': '1448375240586-882707db888b',
    'Nature': '1474511320723-9a56873867b5',
    'Performing Arts': '1459749411175-04bf5292ceea',
    'Philosophy': '1524995997946-a1c2e315a42f',
    'Politics': '1486299267070-83823f5448dd',
    'Psychology': '1617791160536-598cf32026fb',
    'Religion': '1780384131608-1f9ae1991ffd',
    'Science': '1614935151651-0bea6508db6b',
    'Sexuality': '1506014299253-3725319c0f69',
    'Society': '1517732306149-e8f829eb588a',
    'Sports': '1522778119026-d647f0596c20',
    'Technology': '1562408590-e32931084e23',
  };

  static String? _stockUrl(String category) {
    final id = _stock[category];
    return id == null
        ? null
        : 'https://images.unsplash.com/photo-$id?w=640&h=360&fit=crop&q=70&auto=format';
  }

  /// Categories, biggest first, each with how many and a picture.
  List<(String, int, String?)> get _categories {
    final count = <String, int>{};
    final pic = <String, String>{};
    for (final d in _docs ?? const <PlusDoc>[]) {
      for (final c in d.categories) {
        count[c] = (count[c] ?? 0) + 1;
        if (d.poster != null) pic.putIfAbsent(c, () => d.poster!);
      }
    }
    final names = count.keys.toList()..sort();
    return [for (final n in names) (n, count[n]!, _stockUrl(n) ?? pic[n])];
  }

  /// Both kinds open in Lenny's browser: Tubi's on the Tubi website (not
  /// the app), Top Documentary Films' on the film's own page.
  void _open(PlusDoc d) {
    final url = d.source == 'tubi'
        ? 'https://tubitv.com/search/${Uri.encodeComponent(d.title)}'
        : d.url;
    if (url == null) return;
    unawaited(PlusWebScreen.open(context, url: url, title: d.title));
  }

  @override
  Widget build(BuildContext context) {
    final docs = _docs;
    return PopScope(
      canPop: _category == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _category = null);
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0B1418),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(48, 28, 48, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _category ?? 'Documentaries',
                  style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  _category == null
                      ? 'Free from Top Documentary Films and Tubi'
                      : '${docs?.where((d) => d.categories.contains(_category)).length ?? 0} documentaries',
                  style: const TextStyle(color: Colors.white60, fontSize: 15),
                ),
                const SizedBox(height: 20),
                Expanded(
                  child: _error != null
                      ? Center(child: Text(_error!, style: const TextStyle(color: Colors.white70, fontSize: 18)))
                      : docs == null
                      ? const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircularProgressIndicator(),
                              SizedBox(height: 16),
                              Text(
                                'Gathering documentaries. This takes a minute the first time only.',
                                style: TextStyle(color: Colors.white70, fontSize: 16),
                              ),
                            ],
                          ),
                        )
                      : _category == null
                      ? _categoryGrid()
                      : _docGrid(_category!),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _categoryGrid() {
    final cats = _categories;
    return GridView.builder(
      key: const PageStorageKey('doc-cats'),
      padding: const EdgeInsets.only(bottom: 40),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 320,
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
        childAspectRatio: 16 / 9,
      ),
      itemCount: cats.length,
      itemBuilder: (context, i) {
        final (name, count, pic) = cats[i];
        return _Card(
          autofocus: i == 0,
          onPressed: () => setState(() => _category = name),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (pic != null) _image(pic, 400),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x33000000), Color(0xDD000000)],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700)),
                    Text('$count', style: const TextStyle(color: Colors.white70, fontSize: 14)),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _docGrid(String category) {
    final docs = [for (final d in _docs!) if (d.categories.contains(category)) d];
    return GridView.builder(
      key: PageStorageKey('doc-$category'),
      padding: const EdgeInsets.only(bottom: 40),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 170,
        mainAxisSpacing: 18,
        crossAxisSpacing: 16,
        childAspectRatio: 0.52,
      ),
      itemCount: docs.length,
      itemBuilder: (context, i) {
        final d = docs[i];
        return _Card(
          autofocus: i == 0,
          onPressed: () => _open(d),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 2 / 3,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: d.poster == null
                      ? ColoredBox(
                          color: const Color(0xFF1C2E38),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Text(d.title, textAlign: TextAlign.center, maxLines: 4,
                                  style: const TextStyle(color: Colors.white70, fontSize: 13)),
                            ),
                          ),
                        )
                      : _image(d.poster!, 260),
                ),
              ),
              const SizedBox(height: 6),
              Text(d.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
              Text(
                [if (d.year != null) '${d.year}', d.source == 'tubi' ? 'Tubi' : 'Top Documentary Films'].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _image(String url, int width) => CachedNetworkImage(
    imageUrl: url,
    fit: BoxFit.cover,
    memCacheWidth: width,
    fadeInDuration: const Duration(milliseconds: 120),
    placeholder: (_, _) => const ColoredBox(color: Color(0xFF1C2E38)),
    errorWidget: (_, _, _) => const ColoredBox(color: Color(0xFF1C2E38)),
  );
}

class _Card extends StatefulWidget {
  const _Card({required this.onPressed, required this.child, this.autofocus = false});

  final VoidCallback onPressed;
  final Widget child;
  final bool autofocus;

  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: widget.autofocus,
    onFocusChange: (f) {
      setState(() => _focused = f);
      if (f) {
        Scrollable.ensureVisible(context, alignment: 0.4, duration: const Duration(milliseconds: 140));
      }
    },
    onKeyEvent: (node, event) {
      final k = event.logicalKey;
      if (event is KeyDownEvent &&
          (k == LogicalKeyboardKey.select ||
              k == LogicalKeyboardKey.enter ||
              k == LogicalKeyboardKey.numpadEnter ||
              k == LogicalKeyboardKey.gameButtonA)) {
        widget.onPressed();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: GestureDetector(
      onTap: widget.onPressed,
      child: AnimatedScale(
        scale: _focused ? 1.05 : 1,
        duration: const Duration(milliseconds: 120),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _focused ? Colors.white : Colors.transparent, width: 2),
          ),
          child: widget.child,
        ),
      ),
    ),
  );
}
