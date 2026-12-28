import '../../widgets/plus/plus_web_listing_picker.dart';
import 'dart:async';
import '../../../data/services/plus_plex.dart';
import '../../../data/services/plus_fast_start.dart';
import '../../../data/services/plus_web_quality.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:get_it/get_it.dart';
import 'package:server_plex/server_plex.dart';

import '../../../data/services/media_server_client_factory.dart';
import '../../../data/services/plus_presets.dart';
import '../../../data/services/plus_drive_games_api.dart';
import '../../../preference/user_preferences.dart';
import '../../widgets/settings/clean_settings_typography.dart';
import 'settings_app_bar.dart';
import 'plus_websites_screen.dart';
import 'plus_recordings_screen.dart';
import '../../../data/services/plus_outside_rows.dart';
import '../../widgets/plus/plus_tv_field.dart';
import '../../widgets/plus/plus_phone_add_dialog.dart';
import 'emulator_cores_screen.dart';
import 'plus_hdmi_test_screen.dart';
import '../../widgets/plus/plus_split_screen.dart';
import '../../widgets/plus_vpn_chip.dart';
import 'dart:math';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../data/services/plus_calendar.dart';
import '../../../data/services/plus_nas_watch.dart';
import '../../../data/services/plus_phone_keyboard.dart';
import '../../../data/services/plus_settings_sync.dart';
import '../../../data/services/plus_look.dart';
import '../../../data/services/plus_startup.dart';
import '../../theme/app_theme_controller.dart';
import '../../../preference/preference_constants.dart';
import '../../../data/services/plus_trending.dart';
import '../../../data/services/plus_country.dart';
import '../../../data/services/plus_backup.dart';
import '../../../data/services/plus_device_copy.dart';
import '../../../data/services/plus_notify.dart';
import '../../../data/services/plus_recorder.dart';
import '../../../data/services/plus_channel_check.dart';
import '../../../data/services/plus_streaming.dart';
import '../../../data/services/plus_web_guide.dart';
import '../../../data/services/plus_saved.dart';

/// Lenny's own settings: Live TV playlists, games, library scans, phone
/// alerts, phone typing and the sync between TVs.
/// Lenny: running on an iPhone or iPad.
bool get _iPhone => defaultTargetPlatform == TargetPlatform.iOS;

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

  List<PlexPlusSection>? _sections;
  String? _scanMessage;

  PlexMediaServerClient? get _plex => plusPlex();

  @override
  void initState() {
    super.initState();
    _loadSections();
  }

  Future<void> _loadSections() async {
    final plex = _plex;
    if (plex == null) return;
    try {
      final sections = await plex.plus.sections();
      if (mounted) setState(() => _sections = sections);
    } catch (_) {}
  }

  Future<void> _scan([PlexPlusSection? section]) async {
    final plex = _plex;
    if (plex == null) return;
    setState(() => _scanMessage = 'Starting the scan…');
    try {
      final count = await plex.plus.scan(section?.key);
      if (!mounted) return;
      setState(
        () => _scanMessage = section == null
            ? 'Plex is scanning all $count libraries. New files show up in a minute or two.'
            : 'Plex is scanning ${section.title}. New files show up in a minute or two.',
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => _scanMessage =
              "Couldn't start the scan. Only the server's owner can scan.",
        );
      }
    }
  }

  Future<void> _forgetMarkedIntros() async {
    await _prefs.set(UserPreferences.plusMarkedIntros, '');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Marked intros cleared.')),
    );
  }

  Future<void> _editNtfyTopic() async {
    var current = _prefs.get(UserPreferences.plusNtfyTopic).trim();
    if (current.isEmpty) {
      const chars = 'abcdefghijkmnpqrstuvwxyz23456789';
      final r = Random.secure();
      current =
          'lenny-${List.generate(10, (_) => chars[r.nextInt(chars.length)]).join()}';
    }
    final topic = TextEditingController(text: current);
    final saved = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Phone alerts topic'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Install the free ntfy app on your phone, tap +, and subscribe '
              'to this topic. Keep it hard to guess, since anyone who knows '
              'it can read the alerts.',
            ),
            TextField(
              controller: topic,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Topic'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(topic.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    topic.dispose();
    if (saved == null || !mounted) return;
    await _prefs.set(UserPreferences.plusNtfyTopic, saved);
    setState(() {});
  }

  Future<void> _testNtfy() async {
    final topic = _prefs.get(UserPreferences.plusNtfyTopic).trim();
    if (topic.isEmpty) return _editNtfyTopic();
    final sent = await sendNtfy(
      topic,
      title: 'Lenny',
      message: 'Phone alerts are working.',
      tags: 'dog',
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          sent
              ? 'Test alert sent. Check your phone.'
              : "Couldn't reach ntfy. Check the TV's internet connection.",
        ),
      ),
    );
  }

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
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PlusTvField(
                controller: name,
                autofocus: true,
                label: 'Name',
              ),
              PlusTvField(
                controller: url,
                url: true,
                label: 'M3U playlist link',
              ),
              PlusTvField(
                controller: epg,
                url: true,
                label: 'TV guide link (XMLTV, optional)',
              ),
            ],
          ),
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

  Future<void> _addFromPhone() async {
    final added = await PlusPhoneAddDialog.show(context, 'playlist');
    if (added == null || !mounted) return;
    final link = added['url'] ?? '';
    final guide = added['guide'] ?? '';
    final playlist = PlexIptvPlaylist(
      name: (added['name'] ?? '').isEmpty ? 'My playlist' : added['name']!,
      url: link,
      epg: guide.isEmpty ? null : guide,
    );
    await _save([
      for (final p in _playlists)
        if (p.url != playlist.url) p,
      playlist,
    ]);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Added ${playlist.name}.')),
    );
  }

  Future<void> _editTmdbKey() async {
    // Lenny: the key comes from the phone, saved straight onto the TV;
    // "Type on the TV" is still there as a fallback.
    final fromPhone = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('TMDB API key'),
        content: const Text(
          'The easiest way is from your phone: scan a code, paste the key, '
          'done. Or type it on the TV.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop('tv'),
            child: const Text('Type on the TV'),
          ),
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.of(context).pop('phone'),
            child: const Text('Use my phone'),
          ),
        ],
      ),
    );
    if (!mounted || fromPhone == null) return;
    if (fromPhone == 'phone') {
      final added = await PlusPhoneAddDialog.show(context, 'tmdb');
      if (added != null && mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('TMDB key saved.')),
        );
        unawaited(PlusTrending.refresh(force: true));
      }
      return;
    }
    final key = TextEditingController(
      text: _prefs.get(UserPreferences.tmdbApiKey),
    );
    final saved = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('TMDB API key'),
        // A fixed width like the playlist box: the TV text box can't size
        // itself inside a dialog that shrinks to fit, which left it dead.
        content: SizedBox(
          width: 560,
          child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Free from themoviedb.org: sign up, then Settings, then API. '
              'Copy the "API Key", not the read access token.',
            ),
            PlusTvField(
              controller: key,
              autofocus: true,
              label: 'API key',
              // OK or Done on the keyboard saves straight away.
              onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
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

  /// Lenny: each website live channel and the listings it uses, with a way
  /// to choose different ones ("Use guide from…").
  Future<void> _webListings(BuildContext context) async {
    var channels = await PlusSaved.ofKind(PlusSavedKind.channel);
    await PlusWebGuide.start();
    if (!context.mounted) return;
    if (channels.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Save a live channel from a website first (green button).')),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialog) => AlertDialog(
          title: const Text('Website channel listings'),
          content: SizedBox(
            width: 620,
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final c in channels)
                  ListTile(
                    // Lenny: the remote's position shows as a light band.
                    focusColor: Colors.white.withValues(alpha: 0.28),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    title: Text(c.title),
                    subtitle: Text(
                      PlusWebGuide.usingFor(c.url) == null
                          ? 'No listings found. Press to choose some'
                          : 'Using: ${PlusWebGuide.usingFor(c.url)}',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () async {
                      final what = await showDialog<String>(
                        context: dialogContext,
                        builder: (ctx) => SimpleDialog(
                          title: Text(c.title),
                          children: [
                            for (final (id, label, icon) in const [
                              ('rename', 'Rename', Icons.edit_rounded),
                              ('guide', 'Use guide from…', Icons.view_list_rounded),
                            ])
                              ListTile(
                                autofocus: id == 'rename',
                                focusColor: Colors.white.withValues(alpha: 0.28),
                                leading: Icon(icon),
                                title: Text(label),
                                onTap: () => Navigator.pop(ctx, id),
                              ),
                          ],
                        ),
                      );
                      if (!dialogContext.mounted) return;
                      if (what == 'rename') {
                        final name = TextEditingController(text: c.title);
                        final newName = await showDialog<String>(
                          context: dialogContext,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Channel name'),
                            content: TextField(
                              controller: name,
                              autofocus: true,
                              textInputAction: TextInputAction.done,
                              decoration: const InputDecoration(hintText: 'e.g. BET'),
                              onSubmitted: (v) => Navigator.pop(ctx, v),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, name.text),
                                child: const Text('Save'),
                              ),
                            ],
                          ),
                        );
                        if (newName != null && newName.trim().isNotEmpty) {
                          await PlusSaved.save(c.renamed(newName.trim()));
                          // The new name may match listings by itself.
                          await PlusWebGuide.refresh(force: true);
                          channels = await PlusSaved.ofKind(PlusSavedKind.channel);
                        }
                      } else if (what == 'guide') {
                        await _chooseListing(dialogContext, c);
                      }
                      setDialog(() {});
                    },
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _chooseListing(BuildContext context, PlusSavedTitle channel) =>
      plusChooseWebListing(context, channel);

  Future<void> _phoneAlerts(BuildContext context) async {
    final topic = await PlusNotify.topic();
    // The NAS gets the script and your shows now, not in half an hour.
    final synced = await PlusNotify.sync(force: true);
    if (!context.mounted) return;
    String? status = synced == null
        ? 'The NAS is ready. Set up the scheduled task once, below.'
        : synced;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialog) => AlertDialog(
          title: const Text('Phone alerts for new episodes'),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        color: Colors.white,
                        padding: const EdgeInsets.all(8),
                        child: QrImageView(
                          data: '${PlusNotify.server}/$topic',
                          size: 150,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '1. On your phone, install the free ntfy app, '
                              'tap +, and subscribe to this topic (or scan '
                              'the code with your camera):',
                            ),
                            const SizedBox(height: 8),
                            SelectableText(
                              topic,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Keep it to yourself: anyone with the topic can '
                              'read the alerts.',
                              style: TextStyle(fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    '2. On the NAS (DSM in a browser): Control Panel, Task '
                    'Scheduler, Create, Scheduled Task, User-defined script. '
                    'Call it Lenny alerts, user root. On Schedule pick Daily, '
                    'first run 00:00, Frequency every 2 hours, last run '
                    '22:00. On Task Settings, paste this as the script:',
                  ),
                  const SizedBox(height: 8),
                  FutureBuilder(
                    future: PlusRecorder.instance.nas(),
                    builder: (_, snap) {
                      final nas = snap.data;
                      final share = (nas?.share ?? '').isEmpty ? 'YourShare' : nas!.share;
                      final folder = (nas?.folder ?? '').isEmpty ? 'Lenny' : nas!.folder;
                      return SelectableText(
                        'python3 /volume1/$share/$folder/${PlusNotify.scriptName}',
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 16),
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'To try it, select the task and press Run. Add --test on '
                    'the end once to get a test alert from the NAS.',
                  ),
                  if (status != null) ...[
                    const SizedBox(height: 14),
                    Text(status!, style: const TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final err = await PlusNotify.test();
                setDialog(() => status = err ??
                    'Sent from the TV. If your phone showed it, step 1 is done.');
              },
              child: const Text('Send a test alert'),
            ),
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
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
    final presetUrls = {for (final preset in plusPresets) preset.url};
    final custom = [
      for (final playlist in _playlists)
        if (!presetUrls.contains(playlist.url)) playlist,
    ];
    return withCleanSettingsTypography(
      context,
      Scaffold(
        appBar: buildSettingsAppBar(context, const Text('Lenny')),
        // A strong orange highlight, so it's clear which row the remote is on.
        body: Theme(
          data: Theme.of(context).copyWith(
            focusColor: const Color(0xFFA06CF0).withValues(alpha: 0.38),
            hoverColor: const Color(0xFFA06CF0).withValues(alpha: 0.18),
            listTileTheme: Theme.of(context).listTileTheme.copyWith(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          child: ListView(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                "Channels from these lists join Plex's own free channels in "
                'Live TV. Star a channel to keep it in Favourite Channels on '
                'the home screen.',
              ),
            ),
            _header('Lenny'),
            ListTile(
              leading: const Icon(Icons.view_list_rounded),
              title: const Text('Website channel listings'),
              subtitle: const Text(
                "Which TV listings each live channel from a website uses in the guide",
              ),
              onTap: () => _webListings(context),
            ),
            // Lenny: set up from the TV, which writes the NAS files.
            if (!_iPhone)
            ListTile(
              leading: const Icon(Icons.notifications_active_rounded),
              title: const Text('Phone alerts for new episodes'),
              subtitle: const Text(
                'Your NAS checks every 2 hours and sends a notification '
                'to the ntfy app on your phone',
              ),
              onTap: () => _phoneAlerts(context),
            ),
            _header('Look and speed'),
            SwitchListTile(
              secondary: const Icon(Icons.bolt),
              title: const Text('Snappy mode'),
              subtitle: const Text(
                'Solid panels instead of frosted glass, quicker animations and '
                'no settings preview, so menus keep up with the remote',
              ),
              value: _prefs.get(UserPreferences.plusSnappy),
              onChanged: (on) async {
                await PlusLook.applySnappy(_prefs, on);
                if (mounted) setState(() {});
              },
            ),
            ListTile(
              leading: const Icon(Icons.blur_on_rounded),
              title: const Text('Use the Lenny Glass look'),
              subtitle: const Text(
                'Deep teal with frosted pill buttons and white highlights, '
                'your services on Home, and the "On now" Live TV guide.',
              ),
              onTap: () async {
                await PlusLook.applyGlassLayout(_prefs);
                if (!mounted) return;
                try {
                  await AppThemeScope.of(context).applyThemeSelection(
                    _prefs,
                    VisualThemeId.lennyGlass,
                  );
                } catch (_) {}
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Lenny Glass is on.')),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.dashboard_customize_outlined),
              title: const Text('Use the Lenny Hub look'),
              subtitle: const Text(
                'Warm and dark with rounded cards, the menu along the top and '
                'your services and sites as tiles on Home.',
              ),
              onTap: () async {
                await PlusLook.applyHubLayout(_prefs);
                if (!mounted) return;
                try {
                  await AppThemeScope.of(context).applyThemeSelection(
                    _prefs,
                    VisualThemeId.lennyHub,
                  );
                } catch (_) {}
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Lenny Hub is on.')),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.movie_filter_outlined),
              title: const Text('Use the Lenny Cinema look'),
              subtitle: const Text(
                'Dark and flat with orange highlights, the menu along the top '
                'and a big banner on Home. Change it back in Appearance.',
              ),
              onTap: () async {
                await PlusLook.applyCinemaLayout(_prefs);
                if (!mounted) return;
                try {
                  await AppThemeScope.of(context).applyThemeSelection(
                    _prefs,
                    VisualThemeId.lennyCinema,
                  );
                } catch (_) {}
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Lenny Cinema is on.')),
                );
              },
            ),
            ValueListenableBuilder<int?>(
              valueListenable: PlusStartup.lastStartMs,
              builder: (context, ms, _) => ValueListenableBuilder<int?>(
                valueListenable: PlusStartup.lastAllLoadedMs,
                builder: (context, all, _) => ListTile(
                  leading: const Icon(Icons.timer_outlined),
                  title: const Text('Last start-up'),
                  subtitle: Text(
                    ms == null
                        ? 'Not timed yet. Restart Lenny to see it.'
                        : 'Home appeared after ${(ms / 1000).toStringAsFixed(1)} seconds'
                              '${all == null ? '' : ', everything loaded after ${(all / 1000).toStringAsFixed(1)} seconds'}'
                              '${PlusStartup.slowest.value == null ? '' : '. Slowest: ${PlusStartup.slowest.value}'}',
                  ),
                ),
              ),
            ),
            StatefulBuilder(
              builder: (context, setTile) => SwitchListTile(
                secondary: const Icon(Icons.play_circle_outline_rounded),
                title: const Text('Faster play'),
                subtitle: const Text(
                  'Gets a film or episode ready to play while its page is open, '
                  'so pressing OK starts it sooner',
                ),
                value: PlusFastStart.on,
                onChanged: (v) async {
                  await PlusFastStart.set(v);
                  setTile(() {});
                },
              ),
            ),
            // Lenny: a smaller stream for website channels plays smoother.
            StatefulBuilder(
              builder: (context, setTile) => FutureBuilder<String>(
                future: PlusWebQuality.get(),
                builder: (context, snap) {
                  final v = snap.data ?? 'auto';
                  return ListTile(
                    leading: const Icon(Icons.high_quality_outlined),
                    title: const Text('Website channel quality'),
                    subtitle: Text(
                      '${PlusWebQuality.label(v)}. A lower quality plays smoother, '
                      'most of all in split screen.',
                    ),
                    onTap: () async {
                      const order = ['auto', '720', '480'];
                      await PlusWebQuality.set(order[(order.indexOf(v) + 1) % order.length]);
                      setTile(() {});
                    },
                  );
                },
              ),
            ),
            ListTile(
              leading: const Icon(Icons.bolt_outlined),
              title: const Text('Quick start'),
              subtitle: Text(
                switch (_prefs.get(UserPreferences.plusQuickStartHours)) {
                  0 => 'Off: every Home row loads fresh when Lenny opens',
                  final h => 'Rows saved in the last $h hours show straight away '
                      'and refresh in the background. Continue watching, '
                      'Next up and Live TV always load fresh',
                },
              ),
              onTap: () async {
                const options = [3, 6, 12, 24, 0];
                final now = _prefs.get(UserPreferences.plusQuickStartHours);
                final next = options[(options.indexOf(now) + 1) % options.length];
                await _prefs.set(UserPreferences.plusQuickStartHours, next);
                if (mounted) setState(() {});
              },
            ),
            ListTile(
              leading: const Icon(Icons.skip_next_outlined),
              title: const Text('Next episode screen'),
              subtitle: Text(
                switch (_prefs.get(UserPreferences.plusNextUpSeconds)) {
                  0 => 'At the very end, or when the credits start',
                  final s => '$s seconds before the end',
                },
              ),
              onTap: () async {
                const options = [10, 15, 30, 0];
                final now = _prefs.get(UserPreferences.plusNextUpSeconds);
                final next = options[(options.indexOf(now) + 1) % options.length];
                await _prefs.set(UserPreferences.plusNextUpSeconds, next);
                if (mounted) setState(() {});
              },
            ),
            _header('Home rows'),
            for (final (pref, title, note) in [
              (UserPreferences.plusRowTop10, 'Top 10 in Lenny', 'Your most watched films and shows'),
              if (!_iPhone)
                (UserPreferences.plusRowClassics, 'Free classics', 'Public-domain films from the Internet Archive'),
              if (!_iPhone)
                (UserPreferences.plusRowYouTube, 'Free films on YouTube', "Full films from studios' own channels"),
            ])
              SwitchListTile(
                title: Text(title),
                subtitle: Text(note),
                value: _prefs.get(pref),
                onChanged: (on) async {
                  await _prefs.set(pref, on);
                  if (mounted) setState(() {});
                },
              ),
            _header('Settings backup'),
            ListTile(
              leading: const Icon(Icons.backup_rounded),
              title: const Text('Back up Lenny settings to the NAS now'),
              subtitle: const Text(
                'Lenny does this by itself every few minutes when something '
                'changes, and takes in changes made on your other devices. It '
                'saves your TMDB key, playlists, starred channels, favourites, '
                'websites and other Lenny choices.',
              ),
              onTap: () async {
                final messenger = ScaffoldMessenger.of(context);
                final error = await PlusBackup.backup(force: true);
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(error ?? 'Lenny settings backed up to the NAS.'),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.devices_rounded),
              title: const Text('Copy settings from another device'),
              subtitle: const Text(
                'Copies everything, keys and NAS details included, from Lenny '
                'on another device on your Wi-Fi. You press Allow on that device.',
              ),
              onTap: () async {
                final messenger = ScaffoldMessenger.of(context);
                messenger.showSnackBar(
                  const SnackBar(content: Text('Looking for Lenny on your Wi-Fi…')),
                );
                final found = await PlusDeviceCopy.find();
                messenger.hideCurrentSnackBar();
                if (!context.mounted) return;
                if (found.isEmpty) {
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text(
                        'No other device with Lenny settings found. Is Lenny open on it?',
                      ),
                    ),
                  );
                  return;
                }
                final pick = found.length == 1
                    ? found.first
                    : await showDialog<({String ip, String name})>(
                        context: context,
                        builder: (context) => SimpleDialog(
                          title: const Text('Copy from…'),
                          children: [
                            for (final d in found)
                              ListTile(
                                autofocus: d == found.first,
                                title: Text(d.name),
                                subtitle: Text(d.ip),
                                onTap: () => Navigator.of(context).pop(d),
                              ),
                          ],
                        ),
                      );
                if (pick == null || !context.mounted) return;
                await PlusDeviceCopy.run(context, pick);
              },
            ),
            ListTile(
              leading: const Icon(Icons.settings_backup_restore_rounded),
              title: const Text('Restore Lenny settings from the NAS'),
              subtitle: const Text(
                'Puts back everything from the last backup. Restart Lenny afterwards.',
              ),
              onTap: () async {
                final messenger = ScaffoldMessenger.of(context);
                try {
                  final count = await PlusBackup.restore();
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        'Restored $count settings. Restart Lenny to see them all.',
                      ),
                    ),
                  );
                } catch (e) {
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        '$e'.replaceFirst('Bad state: ', ''),
                      ),
                    ),
                  );
                }
              },
            ),
            _header('Trending tab'),
            FutureBuilder<Set<String>>(
              future: PlusTrending.off(),
              builder: (context, snap) {
                final off = snap.data ?? const <String>{};
                return Column(
                  children: [
                    for (final service in plusTrendingServices)
                      SwitchListTile(
                        title: Text(plusServiceLabel(service)),
                        value: !off.contains(service.name),
                        onChanged: (on) async {
                          await PlusTrending.setOn(service.name, on);
                          if (mounted) setState(() {});
                        },
                      ),
                  ],
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.local_fire_department_rounded),
              title: const Text('Refresh Trending now'),
              subtitle: const Text(
                'Trending updates once a week by itself. This fetches it again now.',
              ),
              onTap: () {
                unawaited(PlusTrending.refresh(force: true));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Updating Trending now.')),
                );
              },
            ),
            _header('Live TV channels'),
            SwitchListTile(
              secondary: const Icon(Icons.satellite_alt_rounded),
              title: const Text('Pluto TV channels'),
              subtitle: const Text(
                "Pluto's free channels, built in, for the country your "
                'connection is in. Pluto channels from other playlists are '
                'left out, as they are usually for another country.',
              ),
              value: PlusChannelCheck.plutoOn,
              onChanged: (on) async {
                await PlusChannelCheck.setPluto(on);
                if (mounted) setState(() {});
              },
            ),
            SwitchListTile(
              secondary: const Icon(Icons.live_tv_rounded),
              title: const Text('Plex channels only'),
              subtitle: const Text(
                "Just Plex's own free channels and your aerial, like the "
                'original Moonfin. Your playlists and web channels are left '
                'out until you switch this off.',
              ),
              value: plexIptvPlexOnly,
              onChanged: (on) async {
                await PlusChannelCheck.setPlexOnly(on);
                if (mounted) setState(() {});
              },
            ),
            for (final mode in PlusChannelCountries.values)
              RadioListTile<PlusChannelCountries>(
                value: mode,
                groupValue: PlusCountry.instance.mode,
                title: Text(switch (mode) {
                  PlusChannelCountries.matchVpn => 'Match my VPN',
                  PlusChannelCountries.ukUs => 'UK and US',
                  PlusChannelCountries.all => 'All countries',
                }),
                subtitle: Text(switch (mode) {
                  PlusChannelCountries.matchVpn =>
                    'Only channels from the country your connection is in'
                        '${PlusCountry.instance.country.value == null ? '' : ' (now ${PlusCountry.countryName(PlusCountry.instance.country.value!)})'}. '
                        "Channels that don't say where they're from stay.",
                  PlusChannelCountries.ukUs => 'UK and US channels, whatever the VPN.',
                  PlusChannelCountries.all => 'Every channel in your playlists.',
                }),
                onChanged: (m) async {
                  if (m == null) return;
                  await PlusCountry.instance.setMode(m);
                  if (mounted) setState(() {});
                },
              ),
            ValueListenableBuilder<(int, int)?>(
              valueListenable: PlusChannelCheck.progress,
              builder: (context, running, _) => ListTile(
                leading: const Icon(Icons.fact_check_rounded),
                title: Text(
                  running == null
                      ? 'Check channels'
                      : 'Checking channels… ${running.$1} of ${running.$2}',
                ),
                subtitle: running == null
                    ? FutureBuilder<DateTime?>(
                        future: PlusChannelCheck.lastRun(),
                        builder: (context, snap) {
                          final at = snap.data;
                          String when() {
                            const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
                            const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
                              'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
                            final t = at!.toLocal();
                            final hh = t.hour.toString().padLeft(2, '0');
                            final mm = t.minute.toString().padLeft(2, '0');
                            return '${days[t.weekday - 1]} ${t.day} ${months[t.month - 1]} at $hh:$mm';
                          }

                          return Text(
                            '${at == null ? 'Not checked yet.' : 'Last checked ${when()}.'} '
                            'Tries every playlist channel and hides the ones that '
                            "won't play from here (with your VPN as it is now). "
                            'Favourites are never hidden. Runs weekly by itself.',
                          );
                        },
                      )
                    : LinearProgressIndicator(
                        value: running.$2 == 0 ? null : running.$1 / running.$2,
                      ),
                onTap: running != null
                    ? null
                    : () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final result = await PlusChannelCheck.run();
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              result == null
                                  ? 'No playlist channels to check.'
                                  : '${result.$1} channels work. '
                                        '${result.$2} were hidden.',
                            ),
                          ),
                        );
                      },
              ),
            ),
            SwitchListTile(
              title: const Text('Show channels that failed the check'),
              value: plexIptvShowDead,
              onChanged: (on) async {
                await PlusChannelCheck.setShowHidden(on);
                if (mounted) setState(() {});
              },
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
            FutureBuilder<bool>(
              future: plusStreamingInBrowser(),
              builder: (context, snap) => SwitchListTile(
                secondary: const Icon(Icons.public),
                title: const Text("Open in Lenny's browser"),
                subtitle: const Text(
                  "Films and shows on a streaming service open on its website in Lenny's "
                  "browser instead of its app. Some services won't play in a browser.",
                ),
                value: snap.data ?? true,
                onChanged: (on) async {
                  await setPlusStreamingInBrowser(on);
                  if (mounted) setState(() {});
                },
              ),
            ),
            _header('Free channels in the UK'),
            ..._presetTiles(
              PlusPresetStatus.live(plusUkPresets),
              first: true,
            ),
            _header('Free channels in the US'),
            ..._presetTiles(PlusPresetStatus.live(plusUsPresets)),
            _header('Free channels by type'),
            ..._presetTiles(PlusPresetStatus.live(plusTypePresets)),
            _header('Pluto TV'),
            ..._presetTiles(plusPlutoPresets),
            if (PlusPresetStatus.checkedAt case final at?)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Text(
                  'Built-in lists last checked $at.'
                  '${PlusPresetStatus.dead.isEmpty ? ' All working.' : ' ${PlusPresetStatus.dead.length} no longer load and are hidden.'}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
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
            if (!_iPhone)
            ListTile(
              leading: const Icon(Icons.qr_code_2),
              title: const Text('Add a playlist from your phone'),
              subtitle: const Text('Scan the code and paste the links on your phone'),
              onTap: _addFromPhone,
            ),
            ValueListenableBuilder<String>(
              valueListenable: PlusStartup.homeRowsNote,
              builder: (context, note, _) => ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text("Lenny's Home rows"),
                subtitle: Text(note),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.event_repeat),
              title: const Text('Refresh Upcoming now'),
              subtitle: const Text(
                'Upcoming checks for new episode dates once a week. This checks '
                'again the next time Home loads.',
              ),
              onTap: () async {
                await PlusOutsideRows.refreshUpcomingSoon();
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Upcoming will check again in a moment.'),
                  ),
                );
              },
            ),
            // Lenny: recording and reminders are TV-only.
            if (!_iPhone) _header('Recordings'),
            if (!_iPhone)
            ListTile(
              leading: const Icon(Icons.fiber_manual_record, color: Color(0xFFFF3B3B)),
              title: const Text('Recordings, planner and NAS'),
              subtitle: const Text(
                'Recordings on your NAS, reminders and recordings to come, '
                'and pause and rewind for live TV',
              ),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PlusRecordingsScreen(),
                ),
              ),
            ),
            _header('Websites'),
            ListTile(
              leading: const Icon(Icons.public),
              title: const Text('Websites'),
              subtitle: const Text(
                'Sites you add show as tiles on Home and open inside Lenny',
              ),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PlusWebsitesScreen(),
                ),
              ),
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
            _header('Your Plex library'),
            ListTile(
              leading: const Icon(Icons.radar),
              title: const Text('Scan all libraries for new files'),
              subtitle: Text(
                _scanMessage ??
                    'Asks Plex to pick up anything just added to your NAS',
              ),
              onTap: _plex == null ? null : () => _scan(),
            ),
            for (final section in _sections ?? const <PlexPlusSection>[])
              if (section.type == 'movie' ||
                  section.type == 'show' ||
                  section.type == 'artist')
                ListTile(
                  leading: Icon(
                    switch (section.type) {
                      'movie' => Icons.movie_outlined,
                      'show' => Icons.tv_outlined,
                      _ => Icons.library_music_outlined,
                    },
                  ),
                  title: Text('Scan ${section.title}'),
                  onTap: () => _scan(section),
                ),
            _header('Phone alerts'),
            ListTile(
              leading: const Icon(Icons.notifications_active_outlined),
              title: const Text('Phone alerts topic (ntfy)'),
              subtitle: Text(
                _prefs.get(UserPreferences.plusNtfyTopic).trim().isEmpty
                    ? 'Set this up to get calendar reminders on your phone'
                    : _prefs.get(UserPreferences.plusNtfyTopic).trim(),
              ),
              onTap: _editNtfyTopic,
            ),
            ListTile(
              leading: const Icon(Icons.send_outlined),
              title: const Text('Send a test alert'),
              onTap: _testNtfy,
            ),
            if (!_iPhone)
              FutureBuilder<List<bool>>(
                future: Future.wait([PlusNasWatch.recordingsOn(), PlusNasWatch.nasOn()]),
                builder: (context, snap) {
                  final v = snap.data ?? const [true, true];
                  return Column(
                    children: [
                      SwitchListTile(
                        secondary: const Icon(Icons.fiber_manual_record_outlined),
                        title: const Text('Recordings'),
                        subtitle: const Text('When a recording starts, finishes or goes wrong'),
                        value: v[0],
                        onChanged: (on) async {
                          await PlusNasWatch.setRecordingsOn(on);
                          if (mounted) setState(() {});
                        },
                      ),
                      SwitchListTile(
                        secondary: const Icon(Icons.dns_outlined),
                        title: const Text('NAS offline'),
                        subtitle: const Text("When Lenny can't reach your NAS, and when it's back"),
                        value: v[1],
                        onChanged: (on) async {
                          await PlusNasWatch.setNasOn(on);
                          if (mounted) setState(() {});
                        },
                      ),
                    ],
                  );
                },
              ),
            if (!_iPhone) _header('Type from your phone'),
            if (!_iPhone)
            ValueListenableBuilder<String?>(
              valueListenable: PlusPhoneKeyboard.instance.url,
              builder: (context, url, _) => ListTile(
                leading: const Icon(Icons.phone_android),
                title: const Text('Phone keyboard'),
                subtitle: Text(
                  url == null
                      ? 'Not available on this device'
                      : 'Open a text box and scan the code above the keyboard, '
                            'or go to $url on your phone',
                ),
              ),
            ),
            _header('Split screen'),
            ListTile(
              leading: const Icon(Icons.vertical_split_outlined),
              title: const Text('Split screen with your console or PC'),
              subtitle: const Text(
                'Lenny on one side, an HDMI input on the other. Also in the '
                'player controls.',
              ),
              onTap: () => showPlusSplitScreenMenu(context),
            ),
            ListTile(
              leading: const Icon(Icons.settings_input_hdmi),
              title: const Text('Split screen'),
              subtitle: const Text(
                'Checks whether this TV lets Lenny show your console or PC '
                'next to a video',
              ),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PlusHdmiTestScreen(),
                ),
              ),
            ),
            _header('Settings sync between your TVs'),
            SwitchListTile(
              secondary: const Icon(Icons.devices_outlined),
              title: const Text("Keep this TV's settings separate"),
              subtitle: const Text(
                'Off: settings changed on one TV copy to the other when both '
                'have Lenny open on the same Wi-Fi',
              ),
              value: _prefs.get(UserPreferences.plusSyncSeparate),
              onChanged: (on) async {
                await _prefs.set(UserPreferences.plusSyncSeparate, on);
                if (mounted) setState(() {});
              },
            ),
            ValueListenableBuilder<String>(
              valueListenable: PlusSettingsSync.instance.status,
              builder: (context, status, _) => ListTile(
                leading: const Icon(Icons.sync),
                title: const Text("Send this TV's settings now"),
                subtitle: Text(status),
                onTap: _prefs.get(UserPreferences.plusSyncSeparate)
                    ? null
                    : () => PlusSettingsSync.instance.pushNow(),
              ),
            ),
            _header('Intro skipping'),
            ListTile(
              leading: const Icon(Icons.flag_outlined),
              title: const Text('Mark an intro yourself'),
              subtitle: const Text(
                'In the player, press the flag button when the intro starts '
                'and again when it ends. Lenny skips it on every episode of '
                'that season.',
              ),
              onTap: _forgetMarkedIntros,
              trailing: const Text('Clear all'),
            ),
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
      ),
    );
  }
}
