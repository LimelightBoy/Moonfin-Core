import 'package:flutter/material.dart';

import '../../../data/services/plus_saved.dart';
import '../../../data/services/plus_tmdb.dart';

/// Lenny: choose the wide picture a saved title uses on its tiles and as
/// its background: one of TMDB's pictures for it (scenes and cast shots),
/// one from a web address, or back to the automatic one.
Future<bool> plusChangeArtwork(BuildContext context, {required String url}) async {
  final saved = await PlusSaved.find(url);
  if (saved == null || !context.mounted) return false;
  final show = saved.kind == PlusSavedKind.show;

  final pictures = <String>[];
  try {
    final tmdb = PlusTmdb.instance;
    final hit = await tmdb.searchOne(saved.title, show: show, year: saved.year);
    final id = (hit?['id'] as num?)?.toInt();
    if (id != null) {
      final images = await tmdb.fetch(
        '/${show ? 'tv' : 'movie'}/$id/images',
        {'include_image_language': 'en,null'},
      );
      final backdrops = [
        for (final b in images?['backdrops'] as List? ?? const [])
          if (b is Map && b['file_path'] is String) b,
      ]..sort((a, b) => ((b['vote_average'] as num?) ?? 0)
          .compareTo((a['vote_average'] as num?) ?? 0));
      for (final b in backdrops.take(40)) {
        pictures.add('${PlusTmdb.imageBase}w780${b['file_path']}');
      }
    }
  } catch (_) {}
  if (!context.mounted) return false;

  final picked = await showDialog<String>(
    context: context,
    useRootNavigator: true,
    builder: (c) => AlertDialog(
      backgroundColor: const Color(0xFF15121C),
      title: Text(
        'Artwork: ${saved.title}',
        style: const TextStyle(color: Colors.white),
      ),
      content: SizedBox(
        width: 900,
        height: 520,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Wrap(
                spacing: 12,
                children: [
                  TextButton.icon(
                    autofocus: pictures.isEmpty,
                    icon: const Icon(Icons.link_rounded),
                    label: const Text('Use a picture from a web address'),
                    onPressed: () async {
                      final typed = await _askAddress(c);
                      if (c.mounted && typed != null) Navigator.of(c).pop(typed);
                    },
                  ),
                  if (saved.art != null)
                    TextButton.icon(
                      icon: const Icon(Icons.auto_awesome_rounded),
                      label: const Text('Back to automatic'),
                      onPressed: () => Navigator.of(c).pop(''),
                    ),
                ],
              ),
            ),
            if (pictures.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    "TMDB has no pictures for this one. You can still use one from a web address.",
                    style: TextStyle(color: Colors.white70),
                  ),
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.only(top: 12),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  childAspectRatio: 16 / 9,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                ),
                delegate: SliverChildBuilderDelegate(
                  (_, i) => _Choice(
                    url: pictures[i],
                    chosen: pictures[i] == saved.art,
                    autofocus: i == 0,
                    onPick: () => Navigator.of(c).pop(pictures[i]),
                  ),
                  childCount: pictures.length,
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Cancel')),
      ],
    ),
  );
  if (picked == null) return false;
  await PlusSaved.save(saved.withArt(picked.isEmpty ? null : picked));
  return true;
}

class _Choice extends StatefulWidget {
  const _Choice({
    required this.url,
    required this.chosen,
    required this.autofocus,
    required this.onPick,
  });

  final String url;
  final bool chosen;
  final bool autofocus;
  final VoidCallback onPick;

  @override
  State<_Choice> createState() => _ChoiceState();
}

class _ChoiceState extends State<_Choice> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => InkWell(
    autofocus: widget.autofocus,
    onTap: widget.onPick,
    onFocusChange: (f) {
      setState(() => _focused = f);
      if (f) Scrollable.ensureVisible(context, alignment: 0.5);
    },
    borderRadius: BorderRadius.circular(12),
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: _focused
              ? Colors.white
              : widget.chosen
              ? Colors.tealAccent
              : Colors.transparent,
          width: 4,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(
          widget.url,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF2A2633)),
        ),
      ),
    ),
  );
}

Future<String?> _askAddress(BuildContext context) async {
  final controller = TextEditingController();
  final typed = await showDialog<String>(
    context: context,
    useRootNavigator: true,
    builder: (c) => AlertDialog(
      backgroundColor: const Color(0xFF15121C),
      title: const Text('Picture web address', style: TextStyle(color: Colors.white)),
      content: SizedBox(
        width: 640,
        child: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.url,
          style: const TextStyle(color: Colors.white, fontSize: 18),
          decoration: const InputDecoration(
            hintText: 'https://…/picture.jpg',
            hintStyle: TextStyle(color: Colors.white38),
          ),
          onSubmitted: (v) => Navigator.of(c).pop(v),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.of(c).pop(controller.text),
          child: const Text('Use it'),
        ),
      ],
    ),
  );
  controller.dispose();
  final t = typed?.trim() ?? '';
  return t.startsWith('http') ? t : null;
}
