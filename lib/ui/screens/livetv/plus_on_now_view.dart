import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/viewmodels/live_tv_guide_view_model.dart';
import '../../widgets/offline_aware_image.dart';
import '../../../util/focus/dpad_keys.dart';
import '../../widgets/plus/plus_service_logo.dart';
import 'package:server_plex/server_plex.dart'
    show plexIptvKeyFromChannelId, plexIptvWorkingChannels;
import 'package:shared_preferences/shared_preferences.dart';

/// Lenny Glass: the "On now" Live TV guide. Filters with counts down the
/// left, and a card per channel with what's on, how far through it is and
/// the time left. OK watches; the star beside a card adds it to Favourites.
/// The timeline guide is one button away.
class PlusOnNowView extends StatefulWidget {
  const PlusOnNowView({
    super.key,
    required this.vm,
    required this.onWatch,
    required this.onTimeline,
  });

  final LiveTvGuideViewModel vm;
  /// The channel picked, and the list on screen (for channel up and down).
  final void Function(String channelId, List<GuideChannel> shown) onWatch;
  final VoidCallback onTimeline;

  @override
  State<PlusOnNowView> createState() => PlusOnNowViewState();
}

/// One entry in the filter panel. A service or genre can stand for several
/// spellings from different playlists ("Films" and "Movies"), so it keeps
/// every value it covers.
class _Filter {
  const _Filter(this.label, this.guide, {this.kind, this.values = const {}});
  final String label;
  final GuideFilter guide;

  /// 'service' or 'genre', or null for All channels and Favourites.
  final String? kind;
  final Set<String> values;

  String get id => '${guide.name}|$kind|$label';
}

/// Lenny: one name for genres that playlists spell differently.
String _genreKey(String raw) {
  final g = raw.toLowerCase().replaceAll('&', 'and').replaceAll(RegExp(r'[^a-z ]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  bool has(List<String> words) => words.any((w) => RegExp('\\b$w').hasMatch(g));
  if (has(['movie', 'film', 'cinema'])) return 'Films';
  if (has(['documentar', 'docu', 'factual'])) return 'Documentaries';
  if (has(['kid', 'child', 'famil', 'cartoon', 'anim'])) return 'Kids and family';
  if (has(['news', 'weather', 'business'])) return 'News';
  if (has(['sport'])) return 'Sport';
  if (has(['comed', 'sitcom'])) return 'Comedy';
  if (has(['music'])) return 'Music';
  if (has(['crime', 'mystery', 'investig', 'true crime'])) return 'Crime';
  if (has(['reality'])) return 'Reality';
  if (has(['sci', 'fantasy'])) return 'Sci-fi and fantasy';
  if (has(['drama', 'soap'])) return 'Drama';
  if (has(['classic', 'retro', 'vintage'])) return 'Classics';
  if (has(['lifestyle', 'food', 'cook', 'home', 'travel'])) return 'Lifestyle';
  if (has(['game', 'quiz'])) return 'Game shows';
  if (has(['entertain', 'general', 'variety'])) return 'Entertainment';
  if (has(['relig', 'faith'])) return 'Faith';
  if (has(['shop'])) return 'Shopping';
  if (g.isEmpty) return '';
  return g[0].toUpperCase() + g.substring(1);
}

/// Lenny: one name for services spelt differently ("Pluto" and "Pluto TV").
String _serviceKey(String raw) => raw
    .toLowerCase()
    .replaceAll(RegExp(r'\b(tv|live|channels?|plus|\+)\b'), ' ')
    .replaceAll(RegExp(r'[^a-z0-9]'), '');

class PlusOnNowViewState extends State<PlusOnNowView> {
  static const _bg = Color(0xFF0B1C24);
  static const _card = Color(0xFF13252E);

  final _scroll = ScrollController();
  final _asked = <String>{};
  Timer? _ask;
  Timer? _clock;
  int _focusedRow = 0;

  /// Lenny: OK on a filter moves down to its first channel; Back from the
  /// channels goes up to the filter that's picked.
  final _firstCard = FocusNode(debugLabel: 'OnNowFirstChannel');
  final _filterNodes = <String, FocusNode>{};
  DateTime _backAt = DateTime.fromMillisecondsSinceEpoch(0);

  FocusNode _nodeFor(_Filter f) =>
      _filterNodes.putIfAbsent(f.id, () => FocusNode(debugLabel: f.id));

  bool get _inFilters => _filterNodes.values.any((n) => n.hasFocus);

  /// Back: from the channels to the filters (true); from the filters it's
  /// not handled, so Live TV closes.
  bool handleBack() {
    if (DateTime.now().difference(_backAt) < const Duration(milliseconds: 400)) {
      return true;
    }
    if (_inFilters) return false;
    _backAt = DateTime.now();
    (_filterNodes[_picked.id] ?? _nodeFor(_picked)).requestFocus();
    return true;
  }

  /// Lenny: only channels the weekly check found working.
  bool _workingOnly = false;
  static const _workingKey = 'lenny_on_now_working_only';

  /// Plex's own, aerial and web channels aren't checked; they count as
  /// working. Playlist channels need the check to have passed them.
  bool _works(GuideChannel c) {
    final key = plexIptvKeyFromChannelId(c.id);
    return key == null || plexIptvWorkingChannels.contains(key);
  }

  List<GuideChannel> get _channels {
    final f = _picked;
    var all = _vm.filteredChannels;
    if (f.kind != null) {
      final field = f.kind == 'service' ? 'PlusService' : 'PlusGenre';
      all = [
        for (final c in all)
          if (f.values.contains(c.rawData[field])) c,
      ];
    }
    if (!_workingOnly || plexIptvWorkingChannels.isEmpty) return all;
    return [for (final c in all) if (_works(c)) c];
  }

  Future<void> _toggleWorking() async {
    setState(() {
      _workingOnly = !_workingOnly;
      _focusedRow = 0;
    });
    _asked.clear();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _askAround(0);
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_workingKey, _workingOnly);
    } catch (_) {}
  }

  LiveTvGuideViewModel get _vm => widget.vm;

  @override
  void initState() {
    super.initState();
    _vm.addListener(_changed);
    // On now does its own service and genre filtering.
    if (_vm.channelFilter != null) _vm.setChannelFilter(null);
    if (_vm.filter == GuideFilter.favorites) _picked = _favs;
    // Progress bars and time left move on by themselves.
    _clock = Timer.periodic(const Duration(seconds: 30), (_) {
      // Not while a channel is playing over this screen.
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
      setState(() {});
    });
    _askAround(0);
    unawaited(
      SharedPreferences.getInstance().then((p) {
        if (mounted && (p.getBool(_workingKey) ?? false)) {
          setState(() => _workingOnly = true);
        }
      }),
    );
  }

  @override
  void dispose() {
    _vm.removeListener(_changed);
    _ask?.cancel();
    _clock?.cancel();
    _scroll.dispose();
    _firstCard.dispose();
    for (final n in _filterNodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  static const _all = _Filter('All channels', GuideFilter.all);
  static const _favs = _Filter('Favourites', GuideFilter.favorites);
  _Filter _picked = _all;
  _Filter get _current => _picked;

  /// Services and genres, each once, with how many channels they have.
  ({List<(_Filter, int)> services, List<(_Filter, int)> genres}) get _groups {
    final services = <String, (String, Set<String>, int)>{};
    final genres = <String, (Set<String>, int)>{};
    final nameCounts = <String, Map<String, int>>{};
    for (final c in _vm.allChannels) {
      final s = c.rawData['PlusService'];
      if (s is String && s.isNotEmpty) {
        final k = _serviceKey(s);
        final names = nameCounts.putIfAbsent(k, () => {});
        names[s] = (names[s] ?? 0) + 1;
        final old = services[k];
        services[k] = (s, {...?old?.$2, s}, (old?.$3 ?? 0) + 1);
      }
      final g = c.rawData['PlusGenre'];
      if (g is String && g.isNotEmpty) {
        final k = _genreKey(g);
        if (k.isEmpty) continue;
        final old = genres[k];
        genres[k] = ({...?old?.$1, g}, (old?.$2 ?? 0) + 1);
      }
    }
    String label(String k) {
      final names = nameCounts[k]!;
      return names.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    }
    final s = [
      for (final e in services.entries)
        (
          _Filter(label(e.key), GuideFilter.all, kind: 'service', values: e.value.$2),
          e.value.$3,
        ),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    final g = [
      for (final e in genres.entries)
        (
          _Filter(e.key, GuideFilter.all, kind: 'genre', values: e.value.$1),
          e.value.$2,
        ),
    ]..sort((a, b) => a.$1.label.compareTo(b.$1.label));
    return (services: s, genres: g);
  }

  void _pick(_Filter f) {
    setState(() => _picked = f);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _channels.isNotEmpty) _firstCard.requestFocus();
    });
    if (_vm.filter != f.guide) _vm.setFilter(f.guide);
    if (_vm.channelFilter != null) _vm.setChannelFilter(null);
    _asked.clear();
    _focusedRow = 0;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _askAround(0);
  }

  Widget _sectionTitle(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 22, 0, 10),
    child: Text(
      text,
      style: const TextStyle(
        color: Color(0xFF7D8D95),
        fontSize: 13,
        fontWeight: FontWeight.w600,
        letterSpacing: 2.5,
      ),
    ),
  );

  /// Programmes load for the channels near the one in view.
  void _askAround(int index) {
    _ask?.cancel();
    _ask = Timer(const Duration(milliseconds: 200), () {
      final channels = _channels;
      if (channels.isEmpty) return;
      final from = (index - 8).clamp(0, channels.length);
      final to = (index + 24).clamp(0, channels.length);
      final ids = [
        for (final c in channels.sublist(from, to))
          if (_asked.add(c.id)) c.id,
      ];
      if (ids.isNotEmpty) unawaited(_vm.ensureProgramsForChannels(ids));
    });
  }

  GuideProgram? _onNow(GuideChannel channel) {
    final now = DateTime.now();
    for (final p in _vm.unfilteredProgramsForChannel(channel.id)) {
      if (!p.startDate.isAfter(now) && p.endDate.isAfter(now)) return p;
    }
    return null;
  }

  String? _logoUrl(GuideChannel channel) {
    final tags = channel.rawData['ImageTags'];
    final logo = tags is Map ? tags['Logo'] as String? : null;
    if (logo != null) {
      return _vm.imageApi.getLogoImageUrl(channel.id, maxWidth: 300, tag: logo);
    }
    if (channel.imageTag != null) {
      return _vm.imageApi.getPrimaryImageUrl(
        channel.id,
        maxWidth: 300,
        tag: channel.imageTag,
      );
    }
    return null;
  }

  static String _left(Duration d) {
    final m = d.inMinutes + (d.inSeconds % 60 > 0 ? 1 : 0);
    if (m >= 60) return '${m ~/ 60}h ${m % 60}m left';
    return '${m}m left';
  }

  @override
  Widget build(BuildContext context) {
    final channels = _channels;
    final current = _current;
    final groups = _groups;
    final checked = plexIptvWorkingChannels.isNotEmpty;
    return ColoredBox(
      color: _bg,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 300,
            child: FocusTraversalGroup(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 28, 12, 24),
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(18, 0, 0, 12),
                    child: Text(
                      'CHANNELS',
                      style: TextStyle(
                        color: Color(0xFF7D8D95),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 2.5,
                      ),
                    ),
                  ),
                  _FilterTile(
                    label: _all.label,
                    count: _vm.allChannels.length,
                    selected: current.id == _all.id,
                    focusNode: _nodeFor(_all),
                    onPressed: () => _pick(_all),
                  ),
                  _FilterTile(
                    label: _favs.label,
                    count: _vm.allChannels.where((c) => c.isFavorite).length,
                    selected: current.id == _favs.id,
                    focusNode: _nodeFor(_favs),
                    onPressed: () => _pick(_favs),
                  ),
                  if (groups.services.isNotEmpty) _sectionTitle('STREAMING SERVICES'),
                  for (final (f, count) in groups.services)
                    _FilterTile(
                      label: f.label,
                      count: count,
                      selected: current.id == f.id,
                      focusNode: _nodeFor(f),
                      onPressed: () => _pick(f),
                    ),
                  if (groups.genres.isNotEmpty) _sectionTitle('GENRES'),
                  for (final (f, count) in groups.genres)
                    _FilterTile(
                      label: f.label,
                      count: count,
                      selected: current.id == f.id,
                      focusNode: _nodeFor(f),
                      onPressed: () => _pick(f),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: (_, e) {
                if (e is KeyDownEvent && e.logicalKey.isBackKey && handleBack()) {
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 28, 40, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const SizedBox(
                        width: 132,
                        height: 52,
                        child: ClipRRect(
                          borderRadius: BorderRadius.all(Radius.circular(12)),
                          child: PlusLiveTvLogo(),
                        ),
                      ),
                      const SizedBox(width: 16),
                      _GlassButton(
                        icon: _workingOnly
                            ? Icons.check_rounded
                            : Icons.signal_cellular_alt_rounded,
                        label: !checked
                            ? 'Working · not checked yet'
                            : _workingOnly
                            ? 'Working only'
                            : 'All channels',
                        onPressed: () => unawaited(_toggleWorking()),
                      ),
                      const SizedBox(width: 16),
                      Text(
                        _workingOnly && checked
                            ? '${channels.length} working of ${_vm.filteredChannels.length}'
                            : '${channels.length} channels',
                        style: const TextStyle(color: Color(0xFF9AA6AC), fontSize: 17),
                      ),
                      const Spacer(),
                      _Clock(),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const Text(
                        'On now',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 40,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1,
                        ),
                      ),
                      const SizedBox(width: 18),
                      Text(
                        '${channels.length} channels live',
                        style: const TextStyle(color: Color(0xFF9AA6AC), fontSize: 19),
                      ),
                      const Spacer(),
                      _GlassButton(
                        icon: Icons.view_timeline_outlined,
                        label: 'Timeline guide',
                        onPressed: widget.onTimeline,
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Expanded(
                    child: _vm.state == GuideState.loading && channels.isEmpty
                        ? const Center(child: CircularProgressIndicator())
                        : channels.isEmpty
                        ? const Center(
                            child: Text(
                              'No channels here. Pick another filter.',
                              style: TextStyle(color: Colors.white70, fontSize: 20),
                            ),
                          )
                        : FocusTraversalGroup(
                            child: ListView.builder(
                              controller: _scroll,
                              padding: const EdgeInsets.only(bottom: 40),
                              itemCount: channels.length,
                              itemExtent: 162,
                              itemBuilder: (context, i) {
                                final channel = channels[i];
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 14),
                                  child: _ChannelCard(
                                    focusNode: i == 0 ? _firstCard : null,
                                    autofocus: i == _focusedRow,
                                    channel: channel,
                                    programme: _onNow(channel),
                                    logoUrl: _logoUrl(channel),
                                    left: _left,
                                    onFocus: () {
                                      _focusedRow = i;
                                      _askAround(i);
                                    },
                                    onWatch: () => widget.onWatch(channel.id, _channels),
                                    onStar: () => unawaited(
                                      _vm.toggleChannelFavorite(channel.id),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                  ),
                ],
              ),
            ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChannelCard extends StatelessWidget {
  const _ChannelCard({
    required this.channel,
    required this.programme,
    required this.logoUrl,
    required this.left,
    required this.onFocus,
    required this.onWatch,
    required this.onStar,
    this.autofocus = false,
    this.focusNode,
  });

  final FocusNode? focusNode;

  final GuideChannel channel;
  final GuideProgram? programme;
  final String? logoUrl;
  final String Function(Duration) left;
  final VoidCallback onFocus;
  final VoidCallback onWatch;
  final VoidCallback onStar;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final p = programme;
    final now = DateTime.now();
    final total = p == null ? 0 : p.endDate.difference(p.startDate).inSeconds;
    final done = p == null ? 0 : now.difference(p.startDate).inSeconds;
    final progress = total <= 0 ? 0.0 : (done / total).clamp(0.0, 1.0);
    final name = channel.name.toUpperCase();
    return Row(
      children: [
        Expanded(
          child: _Pressable(
            focusNode: focusNode,
            autofocus: autofocus,
            onFocus: onFocus,
            onPressed: onWatch,
            builder: (focused) => AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: const EdgeInsets.fromLTRB(22, 0, 24, 0),
              decoration: BoxDecoration(
                color: PlusOnNowViewState._card,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: focused ? Colors.white : const Color(0x12FFFFFF),
                  width: focused ? 2 : 1,
                ),
                boxShadow: focused
                    ? const [BoxShadow(color: Color(0x40FFFFFF), blurRadius: 18)]
                    : null,
              ),
              child: Row(
                children: [
                  Container(
                    width: 150,
                    height: 96,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1C2E38),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    child: logoUrl == null
                        ? Text(
                            channel.name,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          )
                        : OfflineAwareImage(
                            imageUrl: logoUrl!,
                            fit: BoxFit.contain,
                            errorWidget: (_, _, _) => Text(
                              channel.name,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(width: 26),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              decoration: const BoxDecoration(
                                color: Color(0xFFFF3B3B),
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(color: Color(0xFFFF3B3B), blurRadius: 8),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFFD6D6D6),
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.2,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          p?.titleWithEpisode ?? 'Live',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if ((p?.overview ?? '').isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            p!.overview!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF9CA6AB),
                              fontSize: 16,
                            ),
                          ),
                        ],
                        if (p != null) ...[
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(3),
                                  child: LinearProgressIndicator(
                                    value: progress,
                                    minHeight: 5,
                                    backgroundColor: const Color(0xFF2E3E46),
                                    valueColor: const AlwaysStoppedAnimation(
                                      Color(0xFFEAEAEA),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 16),
                              SizedBox(
                                width: 96,
                                child: Text(
                                  left(p.endDate.difference(now)),
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(
                                    color: Color(0xFFB8B8B8),
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        _Pressable(
          onPressed: onStar,
          builder: (focused) => AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: focused ? Colors.white : Colors.transparent,
            ),
            child: Icon(
              channel.isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
              size: 34,
              color: focused
                  ? const Color(0xFF0B1C24)
                  : channel.isFavorite
                  ? Colors.white
                  : const Color(0xFF9A9A9A),
            ),
          ),
        ),
      ],
    );
  }
}

class _FilterTile extends StatelessWidget {
  const _FilterTile({
    required this.label,
    required this.count,
    required this.selected,
    required this.onPressed,
    this.focusNode,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: _Pressable(
      focusNode: focusNode,
      onPressed: onPressed,
      builder: (focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: focused
              ? Colors.white
              : selected
              ? const Color(0xFF26363E)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: focused ? const Color(0xFF0B1C24) : Colors.white,
                  fontSize: 20,
                  fontWeight: selected || focused ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            Text(
              '$count',
              style: TextStyle(
                color: focused ? const Color(0xFF3A4A52) : const Color(0xFF8F9A9F),
                fontSize: 16,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _GlassButton extends StatelessWidget {
  const _GlassButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => _Pressable(
    onPressed: onPressed,
    builder: (focused) => AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
      decoration: BoxDecoration(
        color: focused ? Colors.white : const Color(0xB8141E26),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0x24FFFFFF)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: focused ? const Color(0xFF0B1C24) : Colors.white),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              color: focused ? const Color(0xFF0B1C24) : Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

/// OK or a tap presses it; it redraws when focus comes and goes.
class _Pressable extends StatefulWidget {
  const _Pressable({
    required this.onPressed,
    required this.builder,
    this.onFocus,
    this.autofocus = false,
    this.focusNode,
  });

  final VoidCallback onPressed;
  final VoidCallback? onFocus;
  final Widget Function(bool focused) builder;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: widget.focusNode,
    autofocus: widget.autofocus,
    onFocusChange: (f) {
      setState(() => _focused = f);
      if (f) {
        widget.onFocus?.call();
        Scrollable.ensureVisible(
          context,
          alignment: 0.35,
          duration: const Duration(milliseconds: 150),
        );
      }
    },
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
    child: GestureDetector(onTap: widget.onPressed, child: widget.builder(_focused)),
  );
}


class _Clock extends StatefulWidget {
  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = DateTime.now();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0x33FFFFFF)),
      ),
      child: Text(
        '${n.hour.toString().padLeft(2, '0')}:${n.minute.toString().padLeft(2, '0')}',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
