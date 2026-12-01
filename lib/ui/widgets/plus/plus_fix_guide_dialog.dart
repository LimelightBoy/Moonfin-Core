import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart';
import 'package:server_plex/server_plex.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lenny: picks the TV guide listing for a channel whose guide is missing or
/// wrong, from every guide Lenny knows. Saved on the TV.
class PlusFixGuideDialog extends StatefulWidget {
  const PlusFixGuideDialog({super.key, required this.channel});

  final PlexIptvChannel channel;

  static const _prefsKey = 'plus_guide_overrides';

  /// Loads saved choices into the guide matcher. Called at start-up.
  static Future<void> loadOverrides() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      PlexIptv.guideOverrides = {
        for (final MapEntry(:key, :value) in map.entries)
          if (value is Map && value['url'] is String && value['id'] is String)
            key: (url: value['url'] as String, id: value['id'] as String),
      };
    } catch (_) {}
  }

  static Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKey,
      jsonEncode({
        for (final MapEntry(:key, :value) in PlexIptv.guideOverrides.entries)
          key: {'url': value.url, 'id': value.id},
      }),
    );
  }

  /// Opens the picker for a Live TV channel id. Says when it isn't a
  /// playlist channel. True when a guide was picked.
  static Future<bool> showForChannelId(BuildContext context, String channelId) async {
    final key = plexIptvKeyFromChannelId(channelId);
    if (!GetIt.instance.isRegistered<MediaServerClient>() || key == null) {
      _tell(context, 'Only channels from your playlists can have their guide changed.');
      return false;
    }
    final client = GetIt.instance<MediaServerClient>();
    final iptv = client is PlexMediaServerClient ? client.iptv : null;
    final channel = await iptv?.channel(key);
    if (!context.mounted) return false;
    if (channel == null) {
      _tell(context, "Lenny couldn't find that channel in your playlists.");
      return false;
    }
    final picked = await showDialog<bool>(
      context: context,
      builder: (_) => PlusFixGuideDialog(channel: channel),
    );
    return picked == true;
  }

  static void _tell(BuildContext context, String text) =>
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));

  @override
  State<PlusFixGuideDialog> createState() => _PlusFixGuideDialogState();
}

class _PlusFixGuideDialogState extends State<PlusFixGuideDialog> {
  late final TextEditingController _search = TextEditingController(
    text: widget.channel.name,
  );
  List<({String url, String id, String name})>? _found;
  bool _busy = false;

  PlexIptv? get _iptv {
    final client = GetIt.instance<MediaServerClient>();
    return client is PlexMediaServerClient ? client.iptv : null;
  }

  @override
  void initState() {
    super.initState();
    _look();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    final iptv = _iptv;
    if (iptv == null) return;
    setState(() => _busy = true);
    try {
      final found = await iptv.guideCandidates(
        widget.channel,
        search: _search.text,
      );
      if (mounted) setState(() => _found = found);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _source(String url) {
    final u = Uri.tryParse(url);
    if (u == null) return url;
    final parts = u.pathSegments;
    return '${u.host}${parts.isEmpty ? '' : ' · ${parts.last}'}';
  }

  @override
  Widget build(BuildContext context) {
    final found = _found ?? const [];
    final current = PlexIptv.guideOverrides[widget.channel.key];
    return AlertDialog(
      title: Text('Fix guide for ${widget.channel.name}'),
      content: SizedBox(
        width: 640,
        height: 420,
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _search,
                    decoration: const InputDecoration(labelText: 'Search the guides'),
                    onSubmitted: (_) => _look(),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(onPressed: _busy ? null : _look, child: const Text('Search')),
              ],
            ),
            if (_busy) const LinearProgressIndicator(),
            Expanded(
              child: found.isEmpty && !_busy
                  ? const Center(child: Text('No guide listing found. Try a shorter name.'))
                  : ListView.builder(
                      itemCount: found.length,
                      itemBuilder: (context, i) {
                        final f = found[i];
                        final chosen = current?.url == f.url && current?.id == f.id;
                        return ListTile(
                          autofocus: i == 0,
                          leading: Icon(chosen ? Icons.check_circle : Icons.event_note_outlined),
                          title: Text(f.name),
                          subtitle: Text('${f.id} · ${_source(f.url)}'),
                          onTap: () async {
                            PlexIptv.guideOverrides = {
                              ...PlexIptv.guideOverrides,
                              widget.channel.key: (url: f.url, id: f.id),
                            };
                            await PlusFixGuideDialog._save();
                            if (context.mounted) Navigator.of(context).pop(true);
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        if (current != null)
          TextButton(
            onPressed: () async {
              PlexIptv.guideOverrides = {...PlexIptv.guideOverrides}
                ..remove(widget.channel.key);
              await PlusFixGuideDialog._save();
              if (context.mounted) Navigator.of(context).pop(true);
            },
            child: const Text('Back to automatic'),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Close')),
      ],
    );
  }
}
