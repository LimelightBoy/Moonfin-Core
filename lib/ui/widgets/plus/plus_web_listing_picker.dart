import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/services/plus_saved.dart';
import '../../../data/services/plus_web_guide.dart';

/// Lenny: picks which listings a saved website channel uses ("Use guide
/// from…"), with a search box. Used from Settings and the guide.
Future<void> plusChooseWebListing(BuildContext context, PlusSavedTitle channel) async {
  final names = await PlusWebGuide.allNames();
  if (!context.mounted) return;
  final search = TextEditingController(text: channel.title.split(' ').first);
  final picked = await showDialog<String>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialog) {
        final q = PlusWebGuide.key(search.text);
        final hits = q.isEmpty
            ? <String>[]
            : names.where((n) => PlusWebGuide.key(n).contains(q)).take(40).toList();
        return AlertDialog(
          title: Text('Use guide from… (${channel.title})'),
          content: SizedBox(
            width: 620,
            height: 440,
            child: Column(
              children: [
                // Lenny: Down (or OK/Done on the keyboard) leaves the box for
                // the list, so the remote can pick a result.
                Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onKeyEvent: (node, event) {
                    if (event is KeyDownEvent &&
                        event.logicalKey == LogicalKeyboardKey.arrowDown) {
                      FocusScope.of(dialogContext).nextFocus();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: TextField(
                    controller: search,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded),
                      hintText: 'Type a channel name, e.g. CBS',
                    ),
                    onChanged: (_) => setDialog(() {}),
                    onSubmitted: (_) => FocusScope.of(dialogContext).nextFocus(),
                  ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  focusColor: Colors.white.withValues(alpha: 0.28),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  leading: const Icon(Icons.auto_fix_high_rounded),
                  title: const Text('Match by name (automatic)'),
                  onTap: () => Navigator.pop(dialogContext, ''),
                ),
                Expanded(
                  child: names.isEmpty
                      ? const Center(child: Text("Couldn't load the listings right now."))
                      : ListView(
                          children: [
                            for (final n in hits)
                              ListTile(
                                focusColor: Colors.white.withValues(alpha: 0.28),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                title: Text(n),
                                onTap: () => Navigator.pop(dialogContext, n),
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (picked == null) return;
  await PlusWebGuide.choose(channel.url, picked.isEmpty ? null : picked);
}
