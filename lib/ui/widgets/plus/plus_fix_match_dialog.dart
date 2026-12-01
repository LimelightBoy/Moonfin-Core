import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart';
import 'package:server_plex/server_plex.dart';

/// Lenny: fixes a film or show Plex matched to the wrong title, and picks its
/// poster. Both are saved on the Plex server, so every app shows the fix.
class PlusFixMatchDialog extends StatefulWidget {
  const PlusFixMatchDialog({
    super.key,
    required this.ratingKey,
    required this.title,
    this.year,
  });

  final String ratingKey;
  final String title;
  final int? year;

  static PlexMediaServerClient? get plex {
    if (!GetIt.instance.isRegistered<MediaServerClient>()) return null;
    final client = GetIt.instance<MediaServerClient>();
    return client is PlexMediaServerClient ? client : null;
  }

  /// True when something changed, so the page can reload.
  static Future<bool> show(
    BuildContext context, {
    required String ratingKey,
    required String title,
    int? year,
  }) async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) =>
          PlusFixMatchDialog(ratingKey: ratingKey, title: title, year: year),
    );
    return changed == true;
  }

  @override
  State<PlusFixMatchDialog> createState() => _PlusFixMatchDialogState();
}

class _PlusFixMatchDialogState extends State<PlusFixMatchDialog> {
  late final TextEditingController _title = TextEditingController(
    text: widget.title,
  );
  late final TextEditingController _year = TextEditingController(
    text: widget.year?.toString() ?? '',
  );
  bool _posterTab = false;
  bool _busy = false;
  String? _message;
  List<PlexPlusMatch>? _matches;
  List<PlexPlusPoster>? _posters;
  bool _changed = false;

  PlexPlusApi? get _api => PlusFixMatchDialog.plex?.plus;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _title.dispose();
    _year.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final api = _api;
    if (api == null) {
      setState(() => _message = 'This only works with a Plex server.');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final found = await api.matches(
        widget.ratingKey,
        title: _title.text,
        year: int.tryParse(_year.text.trim()),
      );
      if (!mounted) return;
      setState(() {
        _matches = found;
        _message = found.isEmpty
            ? 'Plex found nothing. Try a shorter title or a different year.'
            : null;
      });
    } catch (e) {
      if (mounted) setState(() => _message = 'Plex could not search: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadPosters() async {
    final api = _api;
    if (api == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final found = await api.posters(widget.ratingKey);
      if (!mounted) return;
      setState(() {
        _posters = found;
        _message = found.isEmpty ? 'Plex has no other posters for this.' : null;
      });
    } catch (e) {
      if (mounted) setState(() => _message = 'Plex could not load posters: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickMatch(PlexPlusMatch match) async {
    final api = _api;
    if (api == null) return;
    setState(() => _busy = true);
    try {
      await api.applyMatch(widget.ratingKey, match);
      _changed = true;
      if (!mounted) return;
      setState(() {
        _message =
            'Matched to ${match.name}${match.year == null ? '' : ' (${match.year})'}. '
            'Plex is fetching its details and artwork now. Pick a poster next if you like.';
        _posterTab = true;
        _posters = null;
      });
      await Future<void>.delayed(const Duration(seconds: 3));
      if (mounted) await _loadPosters();
    } catch (e) {
      if (mounted) setState(() => _message = 'Plex did not accept that match: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickPoster(PlexPlusPoster poster) async {
    final api = _api;
    if (api == null) return;
    setState(() => _busy = true);
    try {
      await api.setPoster(widget.ratingKey, poster);
      _changed = true;
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _message = 'Plex did not save that poster: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {},
      child: AlertDialog(
        title: const Text('Fix match and poster'),
        content: SizedBox(
          width: 720,
          height: 460,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ChoiceChip(
                    label: const Text('Match'),
                    selected: !_posterTab,
                    onSelected: (_) => setState(() => _posterTab = false),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('Poster'),
                    selected: _posterTab,
                    onSelected: (_) {
                      setState(() => _posterTab = true);
                      if (_posters == null) _loadPosters();
                    },
                  ),
                  const Spacer(),
                  if (_busy)
                    const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(_message!, style: theme.textTheme.bodyMedium),
                ),
              const SizedBox(height: 10),
              Expanded(child: _posterTab ? _posterGrid() : _matchList()),
            ],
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

  Widget _matchList() {
    final matches = _matches ?? const <PlexPlusMatch>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _title,
                decoration: const InputDecoration(labelText: 'Title'),
                onSubmitted: (_) => _search(),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 100,
              child: TextField(
                controller: _year,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Year'),
                onSubmitted: (_) => _search(),
              ),
            ),
            const SizedBox(width: 12),
            FilledButton(onPressed: _busy ? null : _search, child: const Text('Search')),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            itemCount: matches.length,
            itemBuilder: (context, i) {
              final m = matches[i];
              return ListTile(
                autofocus: i == 0,
                leading: SizedBox(
                  width: 40,
                  height: 60,
                  child: m.thumb == null
                      ? const Icon(Icons.movie_outlined)
                      : Image.network(
                          m.thumb!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              const Icon(Icons.movie_outlined),
                        ),
                ),
                title: Text('${m.name}${m.year == null ? '' : ' (${m.year})'}'),
                subtitle: Text(
                  m.summary.isEmpty ? 'Match score ${m.score}' : m.summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: _busy ? null : () => _pickMatch(m),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _posterGrid() {
    final posters = _posters ?? const <PlexPlusPoster>[];
    return GridView.builder(
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 130,
        childAspectRatio: 2 / 3,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
      ),
      itemCount: posters.length,
      itemBuilder: (context, i) {
        final p = posters[i];
        return _PosterTile(
          poster: p,
          autofocus: i == 0,
          onTap: _busy ? null : () => _pickPoster(p),
        );
      },
    );
  }
}

class _PosterTile extends StatefulWidget {
  const _PosterTile({required this.poster, required this.onTap, this.autofocus = false});

  final PlexPlusPoster poster;
  final VoidCallback? onTap;
  final bool autofocus;

  @override
  State<_PosterTile> createState() => _PosterTileState();
}

class _PosterTileState extends State<_PosterTile> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return InkWell(
      autofocus: widget.autofocus,
      onTap: widget.onTap,
      onFocusChange: (f) => setState(() => _focused = f),
      child: AnimatedScale(
        scale: _focused ? 1.06 : 1,
        duration: const Duration(milliseconds: 120),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: _focused
                  ? accent
                  : widget.poster.selected
                  ? Colors.white70
                  : Colors.transparent,
              width: 3,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.network(
                widget.poster.thumb,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const Icon(Icons.image_not_supported),
              ),
              if (widget.poster.selected)
                const Positioned(
                  right: 4,
                  top: 4,
                  child: Icon(Icons.check_circle, color: Colors.white),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
