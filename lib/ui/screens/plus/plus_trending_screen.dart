import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../data/services/plus_favourites.dart';
import '../../../data/services/plus_phone_keyboard.dart';
import '../../../preference/user_preferences.dart';
import '../../../data/services/plus_streaming.dart';
import '../../../data/services/plus_trending.dart';
import '../../navigation/destinations.dart';
import '../../widgets/plus/plus_service_logo.dart';
import '../../widgets/plus/plus_save_dialogs.dart';
import '../../../data/services/plus_saved.dart';
import 'plus_saved_details_screen.dart';

/// Lenny: the Trending tab. One row per streaming service of what's new and
/// popular there, saved on the TV and refreshed weekly. OK opens the title
/// in the service's app; holding OK adds it to Favourites.
class PlusTrendingScreen extends StatefulWidget {
  const PlusTrendingScreen({super.key});

  @override
  State<PlusTrendingScreen> createState() => _PlusTrendingScreenState();
}

class _PlusTrendingScreenState extends State<PlusTrendingScreen> {
  Map<String, List<PlusTrendingTitle>> _rows = {};
  Set<String> _off = {};
  DateTime? _at;
  bool _loaded = false;

  bool get _hasKey =>
      GetIt.instance.isRegistered<UserPreferences>() &&
      GetIt.instance<UserPreferences>()
          .get(UserPreferences.tmdbApiKey)
          .trim()
          .isNotEmpty;

  @override
  void initState() {
    super.initState();
    PlusTrending.changed.addListener(_reload);
    unawaited(_reload());
    // Opened before Home got round to it: fetch now.
    unawaited(PlusTrending.refresh());
  }

  @override
  void dispose() {
    PlusTrending.changed.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final rows = await PlusTrending.load();
    final off = await PlusTrending.off();
    final at = await PlusTrending.lastFetched();
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _off = off;
      _at = at;
      _loaded = true;
    });
  }

  Future<void> _open(PlusStreamingService service, PlusTrendingTitle t) async {
    // Lenny: Lenny's details page first.
    await PlusSavedDetailsScreen.openStreaming(
      context,
      name: t.name,
      isShow: t.type == 'Series',
      service: service.name,
      poster: t.poster,
      year: t.year,
    );
  }

  // ignore: unused_element
  Future<void> _openService(PlusStreamingService service, PlusTrendingTitle t) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final result = await openPlusStreamingApp(service, t.name);
    if (result == 'missing') {
      messenger?.showSnackBar(
        SnackBar(
          content: Text("${plusServiceLabel(service)} isn't installed on this TV"),
        ),
      );
    }
  }

  Future<void> _favourite(
    PlusStreamingService service,
    PlusTrendingTitle t,
  ) async {
    final now = await PlusFavourites.toggle(
      name: t.name,
      service: service.name,
      type: t.type,
      poster: t.poster,
      year: t.year,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          now ? '${t.name} added to Favourites.' : '${t.name} taken out of Favourites.',
        ),
      ),
    );
  }

  String _ago() {
    final at = _at;
    if (at == null) return '';
    final days = DateTime.now().difference(at).inDays;
    return switch (days) {
      0 => 'Updated today',
      1 => 'Updated yesterday',
      _ => 'Updated $days days ago',
    };
  }

  @override
  Widget build(BuildContext context) {
    final services = [
      for (final s in plusTrendingServices)
        if (!_off.contains(s.name) && (_rows[s.name]?.isNotEmpty ?? false)) s,
    ];
    return Scaffold(
      backgroundColor: const Color(0xFF14110F),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(40, 20, 40, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Home',
                    icon: const Icon(Icons.home_rounded, color: Colors.white),
                    onPressed: () => context.go(Destinations.home),
                  ),
                  const SizedBox(width: 12),
                  const Text(
                    'Trending',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Text(
                    PlusTrending.refreshing ? 'Updating…' : _ago(),
                    style: const TextStyle(color: Colors.white60, fontSize: 15),
                  ),
                ],
              ),
            ),
            Expanded(
              child: services.isEmpty && !_hasKey
                  ? _AddKeyHere(onAdded: () => unawaited(PlusTrending.refresh(force: true)))
                  : services.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(40),
                        child: Text(
                          !_loaded || PlusTrending.refreshing
                              ? 'Loading what\'s trending…'
                              : 'Nothing to show yet. Trending needs a TMDB key in '
                                    "Settings, Lenny, and at least one service "
                                    'switched on.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70, fontSize: 18),
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 40),
                      itemCount: services.length,
                      itemBuilder: (context, r) {
                        final service = services[r];
                        final titles = _rows[service.name]!;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(48, 18, 48, 10),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 56,
                                    height: 32,
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(6),
                                      child: PlusServiceLogo(serviceName: service.name),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    'Trending on ${plusServiceLabel(service)}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 20,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(
                              height: 250,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 8),
                                itemCount: titles.length,
                                separatorBuilder: (_, _) => const SizedBox(width: 14),
                                itemBuilder: (context, i) => _TrendingCard(
                                  title: titles[i],
                                  autofocus: r == 0 && i == 0,
                                  // Lenny: OK opens its details page,
                                  // with Play there.
                                  onTap: () => unawaited(
                                    PlusSavedDetailsScreen.open(
                                      context,
                                      PlusQuickSave.keyFor(
                                        name: titles[i].name,
                                        type: titles[i].type,
                                        service: service.name,
                                      ),
                                      preview: PlusSavedTitle(
                                        url: PlusQuickSave.keyFor(
                                          name: titles[i].name,
                                          type: titles[i].type,
                                          service: service.name,
                                        ),
                                        title: titles[i].name,
                                        kind: titles[i].type == 'Series'
                                            ? PlusSavedKind.show
                                            : PlusSavedKind.film,
                                        poster: titles[i].poster,
                                        year: titles[i].year,
                                        service: service.name,
                                      ),
                                    ),
                                  ),
                                  // Lenny: a held OK offers Add, Remove
                                  // or Cancel (the Fire Stick has no
                                  // coloured buttons).
                                  onLongPress: () => PlusQuickSave.menu(
                                    context,
                                    name: titles[i].name,
                                    type: titles[i].type,
                                    poster: titles[i].poster,
                                    year: titles[i].year,
                                    service: service.name,
                                  ),
                                  serviceName: service.name,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrendingCard extends StatefulWidget {
  const _TrendingCard({
    required this.title,
    required this.onTap,
    required this.onLongPress,
    this.autofocus = false,
    this.serviceName,
  });

  final String? serviceName;
  final PlusTrendingTitle title;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final bool autofocus;

  @override
  State<_TrendingCard> createState() => _TrendingCardState();
}

class _TrendingCardState extends State<_TrendingCard> {
  bool _focused = false;
  bool _held = false;

  static bool _isOk(KeyEvent e) =>
      e.logicalKey == LogicalKeyboardKey.select ||
      e.logicalKey == LogicalKeyboardKey.enter;

  @override
  Widget build(BuildContext context) {
    final t = widget.title;
    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (f) {
        setState(() => _focused = f);
        if (f) {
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
          type: t.type,
          poster: t.poster,
          year: t.year,
          service: widget.serviceName,
        )) {
          return KeyEventResult.handled;
        }
        if (e is KeyDownEvent && _isOk(e)) {
          _held = false;
          return KeyEventResult.handled;
        }
        if (e is KeyRepeatEvent && _isOk(e)) {
          if (!_held) {
            _held = true;
            widget.onLongPress();
          }
          return KeyEventResult.handled;
        }
        if (e is KeyUpEvent && _isOk(e)) {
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
          child: SizedBox(
            width: 150,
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
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  _poster(t),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: PlusSavedTick(
                      savedKey: PlusQuickSave.keyFor(
                        name: t.name,
                        type: t.type,
                        service: widget.serviceName,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _poster(PlusTrendingTitle t) {
    return t.poster == null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(
                          t.name,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                    )
                  : Image.network(
                      t.poster!,
                      fit: BoxFit.cover,
                      errorBuilder: (c, e, s) => Center(
                        child: Text(
                          t.name,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                    );
  }
}

/// Lenny: with no TMDB key yet, Trending shows a code to scan: the key is
/// pasted on the phone and saved straight onto the TV.
class _AddKeyHere extends StatefulWidget {
  const _AddKeyHere({required this.onAdded});

  final VoidCallback onAdded;

  @override
  State<_AddKeyHere> createState() => _AddKeyHereState();
}

class _AddKeyHereState extends State<_AddKeyHere> {
  StreamSubscription<Map<String, String>>? _sub;
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    _sub = PlusPhoneKeyboard.instance.added.stream.listen((added) {
      if (added['kind'] == 'tmdb' && mounted) {
        setState(() => _saved = true);
        widget.onAdded();
      }
    });
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_saved) {
      return const Center(
        child: Text(
          "Key saved. Loading what's trending…",
          style: TextStyle(color: Colors.white70, fontSize: 18),
        ),
      );
    }
    return Center(
      child: ValueListenableBuilder<String?>(
        valueListenable: PlusPhoneKeyboard.instance.url,
        builder: (context, _, _) {
          final link = PlusPhoneKeyboard.instance.addUrl('tmdb');
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (link != null)
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.all(10),
                  child: QrImageView(data: link, size: 200),
                ),
              const SizedBox(width: 28),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Text(
                  link == null
                      ? "Trending needs your TMDB key. Lenny can't find its "
                            'address on your home network yet, so check the TV '
                            'is on Wi-Fi and come back in a moment.'
                      : 'Trending needs your TMDB key.\n\nScan this with your '
                            'phone, paste the key (themoviedb.org, Settings, '
                            'API, "API Key") and press Save key. It goes '
                            'straight onto the TV.',
                  style: const TextStyle(color: Colors.white, fontSize: 18),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
