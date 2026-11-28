import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:server_plex/server_plex.dart';

import '../../../data/services/media_server_client_factory.dart';
import '../../../data/services/plus_presets.dart';
import '../../../data/services/plus_drive_games_api.dart';
import '../../../preference/user_preferences.dart';
import '../../widgets/settings/clean_settings_typography.dart';
import 'settings_app_bar.dart';
import 'emulator_cores_screen.dart';
import '../../widgets/plus_vpn_chip.dart';

/// Moonfin Plus: the M3U playlists Live TV adds to a Plex server.
class LiveTvPlaylistsScreen extends StatefulWidget {
  const LiveTvPlaylistsScreen({super.key});

  @override
  State<LiveTvPlaylistsScreen> createState() => _LiveTvPlaylistsScreenState();
}

class _LiveTvPlaylistsScreenState extends State<LiveTvPlaylistsScreen> {
  final _prefs = GetIt.instance<UserPreferences>();
  late List<PlexIptvPlaylist> _playlists = readPlusIptvPlaylists(_prefs);
  late Map<String, String> _hidden = readPlusHiddenChannels(_prefs);
  late List<String> _gameFolders = readPlusGameFolders(_prefs);

  Future<void> _saveGameFolders(List<String> folders) async {
    setState(() => _gameFolders = folders);
    await writePlusGameFolders(_prefs, folders);
  }

  Future<void> _addGameFolder() async {
    final link = TextEditingController();
    final added = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add a Google Drive games folder'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Paste the folder\'s link. In Google Drive, share it as '
              '"Anyone with the link". A console folder like "Genesis" or '
              '"Super Nintendo Roms", or a folder of console folders, works.',
            ),
            TextField(
              controller: link,
              autofocus: true,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Folder link',
                hintText: 'https://drive.google.com/drive/folders/…',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (plusDriveFolderId(link.text) == null) return;
              Navigator.of(context).pop(link.text.trim());
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
    link.dispose();
    if (added == null || !mounted) return;
    await _saveGameFolders([
      for (final f in _gameFolders)
        if (plusDriveFolderId(f) != plusDriveFolderId(added)) f,
      added,
    ]);
  }

  Future<void> _unhide(String? id) async {
    final next = id == null ? <String, String>{} : ({..._hidden}..remove(id));
    setState(() => _hidden = next);
    await plusIptvStore().saveHiddenChannels(next);
  }

  bool _isOn(PlusPreset preset) => _playlists.any((p) => p.url == preset.url);

  Future<void> _save(List<PlexIptvPlaylist> playlists) async {
    setState(() => _playlists = playlists);
    await writePlusIptvPlaylists(_prefs, playlists);
  }

  Future<void> _toggle(PlusPreset preset, bool on) => _save([
    for (final playlist in _playlists)
      if (playlist.url != preset.url) playlist,
    if (on) preset.playlist,
  ]);

  Future<void> _remove(PlexIptvPlaylist playlist) => _save([
    for (final p in _playlists)
      if (p.url != playlist.url) p,
  ]);

  Future<void> _add() async {
    final name = TextEditingController();
    final url = TextEditingController();
    final epg = TextEditingController();
    final added = await showDialog<PlexIptvPlaylist>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add a playlist'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Name'),
                textInputAction: TextInputAction.next,
              ),
              TextField(
                controller: url,
                decoration: const InputDecoration(
                  labelText: 'M3U playlist link',
                  hintText: 'https://…/playlist.m3u',
                ),
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.next,
              ),
              TextField(
                controller: epg,
                decoration: const InputDecoration(
                  labelText: 'TV guide link (XMLTV, optional)',
                  hintText: 'https://…/guide.xml.gz',
                ),
                keyboardType: TextInputType.url,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final link = url.text.trim();
              if (!link.startsWith('http')) return;
              Navigator.of(context).pop(
                PlexIptvPlaylist(
                  name: name.text.trim().isEmpty
                      ? 'My playlist'
                      : name.text.trim(),
                  url: link,
                  epg: epg.text.trim().isEmpty ? null : epg.text.trim(),
                ),
              );
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
    name.dispose();
    url.dispose();
    epg.dispose();
    if (added == null || !mounted) return;
    await _save([
      for (final p in _playlists)
        if (p.url != added.url) p,
      added,
    ]);
  }

  Future<void> _editTmdbKey() async {
    final key = TextEditingController(
      text: _prefs.get(UserPreferences.tmdbApiKey),
    );
    final saved = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('TMDB API key'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Free from themoviedb.org: sign up, then Settings, then API. '
              'Copy the "API Key", not the read access token.',
            ),
            TextField(
              controller: key,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'API key'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(key.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    key.dispose();
    if (saved == null || !mounted) return;
    await _prefs.set(UserPreferences.tmdbApiKey, saved);
    setState(() {});
  }

  Widget _header(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
    child: Text(
      text,
      style: Theme.of(
        context,
      ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
    ),
  );

  List<Widget> _presetTiles(List<PlusPreset> presets, {bool first = false}) => [
    for (final (i, preset) in presets.indexed)
      SwitchListTile(
        autofocus: first && i == 0,
        title: Text(preset.name),
        subtitle: Text(preset.note),
        value: _isOn(preset),
        onChanged: (on) => _toggle(preset, on),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final presetUrls = {
      for (final preset in [...plusUkPresets, ...plusUsPresets]) preset.url,
    };
    final custom = [
      for (final playlist in _playlists)
        if (!presetUrls.contains(playlist.url)) playlist,
    ];
    return withCleanSettingsTypography(
      context,
      Scaffold(
        appBar: buildSettingsAppBar(context, const Text('Moonfin Plus')),
        body: ListView(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                "Channels from these lists join Plex's own free channels in "
                'Live TV. Star a channel to keep it in Favourite Channels on '
                'the home screen.',
              ),
            ),
            _header('Connection'),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: PlusVpnChip(),
              ),
            ),
            _header('Streaming service rows'),
            ListTile(
              leading: const Icon(Icons.key),
              title: const Text('TMDB API key'),
              subtitle: Text(
                _prefs.get(UserPreferences.tmdbApiKey).trim().isEmpty
                    ? 'Needed for the Netflix, Prime Video, Disney+ and Apple TV rows'
                    : 'Saved. Add the "Popular on ..." rows in Home screen settings',
              ),
              onTap: _editTmdbKey,
            ),
            _header('Free channels in the UK'),
            ..._presetTiles(plusUkPresets, first: true),
            _header('Free channels in the US'),
            ..._presetTiles(plusUsPresets),
            _header('Your playlists'),
            for (final playlist in custom)
              ListTile(
                leading: const Icon(Icons.playlist_play),
                title: Text(playlist.name),
                subtitle: Text(
                  playlist.epg == null
                      ? playlist.url
                      : '${playlist.url}\nGuide: ${playlist.epg}',
                ),
                trailing: IconButton(
                  tooltip: 'Remove',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _remove(playlist),
                ),
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Add a playlist'),
              subtitle: const Text('Any M3U link, with an optional TV guide'),
              onTap: _add,
            ),
            _header('Games'),
            for (final folder in _gameFolders)
              ListTile(
                leading: const Icon(Icons.sports_esports_outlined),
                title: Text('Drive folder ${plusDriveFolderId(folder)}'),
                trailing: IconButton(
                  tooltip: 'Remove',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _saveGameFolders([
                    for (final f in _gameFolders)
                      if (f != folder) f,
                  ]),
                ),
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Add a Google Drive games folder'),
              subtitle: const Text(
                'Games then appear under Games in the side menu',
              ),
              onTap: _addGameFolder,
            ),
            ListTile(
              leading: const Icon(Icons.videogame_asset_outlined),
              title: const Text('Download emulators'),
              subtitle: const Text(
                'Get the Super Nintendo (snes9x) and Genesis (Genesis Plus GX) '
                'emulators, once per device',
              ),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const EmulatorCoresScreen(),
                ),
              ),
            ),
            _header('Intro skipping'),
            ListTile(
              leading: const Icon(Icons.skip_next_outlined),
              title: const Text('Last intro lookup'),
              subtitle: Text(
                TheIntroDb.lastLookup ??
                    'Play an episode, then come back here to see what '
                        'TheIntroDB found for it.',
              ),
              onTap: () => setState(() {}),
            ),
            _header('Hidden channels'),
            if (_hidden.isEmpty)
              const ListTile(
                title: Text('No hidden channels'),
                subtitle: Text(
                  'Hide a channel from its menu in the Live TV guide',
                ),
              )
            else ...[
              for (final MapEntry(key: id, value: name) in _hidden.entries)
                ListTile(
                  leading: const Icon(Icons.visibility_off_outlined),
                  title: Text(name),
                  trailing: TextButton(
                    onPressed: () => _unhide(id),
                    child: const Text('Show again'),
                  ),
                ),
              ListTile(
                leading: const Icon(Icons.visibility_outlined),
                title: const Text('Show all hidden channels'),
                onTap: () => _unhide(null),
              ),
            ],
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Text(
                'The free channel lists are kept by the iptv-org community '
                'project, so channels can come and go. Channels stream '
                'straight from each service, not through your NAS.',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
