import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:server_plex/server_plex.dart';

import '../../../data/services/media_server_client_factory.dart';
import '../../../preference/user_preferences.dart';
import '../../widgets/settings/clean_settings_typography.dart';
import 'settings_app_bar.dart';

/// A free channel list offered with one switch.
class _Preset {
  const _Preset(this.name, this.note, this.file);

  final String name;
  final String note;

  /// The list's file in iptv-org's community playlists.
  final String file;

  String get url =>
      'https://raw.githubusercontent.com/iptv-org/iptv/master/streams/$file.m3u';
}

/// Lists of free, ad-supported channels that services stream publicly,
/// gathered by the iptv-org community project. Plex's own free channels are
/// already in Live TV, so they aren't here.
const _ukPresets = [
  _Preset('Pluto TV', 'UK channels', 'uk_pluto'),
  _Preset('Samsung TV Plus', 'UK channels', 'uk_samsung'),
  _Preset('Rakuten TV', 'UK channels', 'uk_rakuten'),
];

const _usPresets = [
  _Preset('Tubi', 'US channels, may not play outside the US', 'us_tubi'),
  _Preset(
    'Xumo Play',
    'US channels, the same ones behind Google TV Freeplay',
    'us_xumo',
  ),
  _Preset('The Roku Channel', 'US channels, may not play outside the US', 'us_roku'),
  _Preset('Pluto TV (US)', 'US channels, may not play outside the US', 'us_pluto'),
  _Preset('Samsung TV Plus (US)', 'US channels, may not play outside the US', 'us_samsung'),
  _Preset('TCL Channel', 'US channels, may not play outside the US', 'us_tcl'),
];

/// Moonfin Plus: the M3U playlists Live TV adds to a Plex server.
class LiveTvPlaylistsScreen extends StatefulWidget {
  const LiveTvPlaylistsScreen({super.key});

  @override
  State<LiveTvPlaylistsScreen> createState() => _LiveTvPlaylistsScreenState();
}

class _LiveTvPlaylistsScreenState extends State<LiveTvPlaylistsScreen> {
  final _prefs = GetIt.instance<UserPreferences>();
  late List<PlexIptvPlaylist> _playlists = readPlusIptvPlaylists(_prefs);

  bool _isOn(_Preset preset) => _playlists.any((p) => p.url == preset.url);

  Future<void> _save(List<PlexIptvPlaylist> playlists) async {
    setState(() => _playlists = playlists);
    await writePlusIptvPlaylists(_prefs, playlists);
  }

  Future<void> _toggle(_Preset preset, bool on) => _save([
    for (final playlist in _playlists)
      if (playlist.url != preset.url) playlist,
    if (on) PlexIptvPlaylist(name: preset.name, url: preset.url),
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

  List<Widget> _presetTiles(List<_Preset> presets, {bool first = false}) => [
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
      for (final preset in [..._ukPresets, ..._usPresets]) preset.url,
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
            ..._presetTiles(_ukPresets, first: true),
            _header('Free channels in the US'),
            ..._presetTiles(_usPresets),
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
