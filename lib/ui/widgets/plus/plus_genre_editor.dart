import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart';

/// Lenny: shows a film's or show's genres on the Plex server, and lets them
/// be removed or added. An episode or a recorded episode edits its show,
/// since Plex keeps genres on the show. Changed genres are locked, so Plex
/// doesn't put the old ones back when it refreshes the title.
Future<void> plusEditGenres(BuildContext context, String itemId) async {
  final client = GetIt.instance<MediaServerClient>();
  final dio = Dio(
    BaseOptions(
      baseUrl: client.baseUrl,
      headers: {
        'X-Plex-Token': client.accessToken ?? '',
        'Accept': 'application/json',
      },
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );
  final messenger = ScaffoldMessenger.maybeOf(context);
  void tell(String text) => messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<Map?> metadata(String id) async {
    final r = await dio.get<Map>('/library/metadata/$id');
    final list = (r.data?['MediaContainer'] as Map?)?['Metadata'] as List?;
    return list?.firstOrNull as Map?;
  }

  Map? m;
  try {
    m = await metadata(itemId);
    if (m != null && (m['type'] == 'episode' || m['type'] == 'season')) {
      final show = '${m['grandparentRatingKey'] ?? m['parentRatingKey'] ?? ''}';
      m = show.isEmpty ? null : await metadata(show);
    }
  } catch (_) {
    m = null;
  }
  final section = '${m?['librarySectionID'] ?? ''}';
  final typeNumber = switch (m?['type']) {
    'movie' => 1,
    'show' => 2,
    _ => null,
  };
  if (m == null || section.isEmpty || typeNumber == null) {
    tell("Lenny couldn't find this title's genres on your Plex server.");
    return;
  }
  final id = '${m['ratingKey']}';
  final title = '${m['title'] ?? ''}';
  final genres = <String>[
    for (final g in m['Genre'] as List? ?? const [])
      if (g is Map && '${g['tag'] ?? ''}'.isNotEmpty) '${g['tag']}',
  ];

  // Every genre already used in this library, to pick from when adding.
  final known = <String>[];
  try {
    final r = await dio.get<Map>('/library/sections/$section/genre');
    for (final d in (r.data?['MediaContainer'] as Map?)?['Directory'] as List? ?? const []) {
      if (d is Map && '${d['title'] ?? ''}'.isNotEmpty) known.add('${d['title']}');
    }
  } catch (_) {}
  known.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  Future<bool> change(String genre, {required bool add}) async {
    final query = add
        ? 'genre%5B0%5D.tag.tag=${Uri.encodeQueryComponent(genre)}'
        : 'genre%5B%5D.tag.tag-=${Uri.encodeQueryComponent(genre)}';
    try {
      await dio.put<void>(
        '/library/sections/$section/all?type=$typeNumber&id=$id'
        '&includeExternalMedia=1&$query&genre.locked=1',
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    useRootNavigator: true,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) {
        Future<void> remove(String g) async {
          if (await change(g, add: false)) {
            setState(() => genres.remove(g));
            tell('Removed $g from $title');
          } else {
            tell("Lenny couldn't remove $g. Plex said no.");
          }
        }

        Future<void> add() async {
          final picked = await _pickGenre(
            dialogContext,
            [for (final k in known) if (!genres.contains(k)) k],
          );
          if (picked == null || picked.isEmpty || genres.contains(picked)) return;
          if (await change(picked, add: true)) {
            setState(() => genres.add(picked));
            if (!known.contains(picked)) known.add(picked);
            tell('Added $picked to $title');
          } else {
            tell("Lenny couldn't add $picked. Plex said no.");
          }
        }

        return AlertDialog(
          backgroundColor: const Color(0xFF15121C),
          title: Text(
            'Genres: $title',
            style: const TextStyle(color: Colors.white),
          ),
          content: SizedBox(
            width: 520,
            child: ListView(
              shrinkWrap: true,
              children: [
                if (genres.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text(
                      'No genres yet.',
                      style: TextStyle(color: Colors.white60),
                    ),
                  ),
                for (final g in genres)
                  ListTile(
                    title: Text(g, style: const TextStyle(color: Colors.white)),
                    subtitle: const Text(
                      'OK to remove',
                      style: TextStyle(color: Colors.white38),
                    ),
                    trailing: const Icon(Icons.remove_circle_outline, color: Colors.redAccent),
                    onTap: () => unawaited(remove(g)),
                  ),
                ListTile(
                  autofocus: true,
                  leading: const Icon(Icons.add_circle_outline, color: Colors.tealAccent),
                  title: const Text('Add a genre', style: TextStyle(color: Colors.white)),
                  onTap: () => unawaited(add()),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Done'),
            ),
          ],
        );
      },
    ),
  );
}

/// The genres in the library to pick from, plus typing a new one.
Future<String?> _pickGenre(BuildContext context, List<String> choices) =>
    showDialog<String>(
      context: context,
      useRootNavigator: true,
      builder: (pickContext) => AlertDialog(
        backgroundColor: const Color(0xFF15121C),
        title: const Text('Add a genre', style: TextStyle(color: Colors.white)),
        content: SizedBox(
          width: 520,
          height: 460,
          child: ListView(
            children: [
              ListTile(
                autofocus: true,
                leading: const Icon(Icons.keyboard, color: Colors.tealAccent),
                title: const Text('Type a new genre', style: TextStyle(color: Colors.white)),
                onTap: () async {
                  final typed = await _typeGenre(pickContext);
                  if (pickContext.mounted && typed != null && typed.isNotEmpty) {
                    Navigator.of(pickContext).pop(typed);
                  }
                },
              ),
              for (final c in choices)
                ListTile(
                  title: Text(c, style: const TextStyle(color: Colors.white)),
                  onTap: () => Navigator.of(pickContext).pop(c),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(pickContext).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );

Future<String?> _typeGenre(BuildContext context) async {
  final controller = TextEditingController();
  final typed = await showDialog<String>(
    context: context,
    useRootNavigator: true,
    builder: (typeContext) => AlertDialog(
      backgroundColor: const Color(0xFF15121C),
      title: const Text('New genre', style: TextStyle(color: Colors.white)),
      content: SizedBox(
        width: 520,
        child: TextField(
          controller: controller,
          autofocus: true,
          style: const TextStyle(color: Colors.white, fontSize: 20),
          decoration: const InputDecoration(
            hintText: 'Genre name',
            hintStyle: TextStyle(color: Colors.white38),
          ),
          textInputAction: TextInputAction.done,
          onSubmitted: (v) => Navigator.of(typeContext).pop(v),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(typeContext).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(typeContext).pop(controller.text),
          child: const Text('Add'),
        ),
      ],
    ),
  );
  controller.dispose();
  return typed?.trim();
}
