import '../../widgets/plus/plus_tv_field.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../data/services/plus_recorder.dart';
import '../../../data/services/plus_phone_keyboard.dart';
import '../playback/plus_direct_player_screen.dart';
import '../../../data/services/plus_saved.dart';

/// Lenny: recordings on the NAS, the planner (reminders, recordings and
/// series to come, catch-up channels) and the NAS and live TV settings.
class PlusRecordingsScreen extends StatefulWidget {
  const PlusRecordingsScreen({super.key, this.startOnPlanner = false});

  final bool startOnPlanner;

  @override
  State<PlusRecordingsScreen> createState() => _PlusRecordingsScreenState();
}

class _PlusRecordingsScreenState extends State<PlusRecordingsScreen> {
  final _rec = PlusRecorder.instance;
  late int _tab = widget.startOnPlanner ? 1 : 0;
  List<Map<String, dynamic>> _files = [];
  List<Map<String, dynamic>> _planned = [];
  List<Map<String, dynamic>> _running = [];
  List<PlusReminder> _reminders = [];
  List<PlusSeriesRule> _rules = [];
  List<String> _catchup = [];
  PlusNas _nas = PlusNas.empty;
  bool _pause = true;
  bool _window = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _rec.changed.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _rec.changed.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final results = await Future.wait<Object>([
      _rec.recordings(),
      _rec.planned(),
      _rec.running(),
      _rec.reminders(),
      _rec.seriesRules(),
      _rec.catchupChannels(),
      _rec.nas(),
      _rec.pauseLiveOn(),
      _rec.liveWindowOn(),
    ]);
    if (!mounted) return;
    setState(() {
      _files = results[0] as List<Map<String, dynamic>>;
      _planned = results[1] as List<Map<String, dynamic>>;
      _running = results[2] as List<Map<String, dynamic>>;
      _reminders = results[3] as List<PlusReminder>;
      _rules = results[4] as List<PlusSeriesRule>;
      _catchup = results[5] as List<String>;
      _nas = results[6] as PlusNas;
      _pause = results[7] as bool;
      _window = results[8] as bool;
      _loading = false;
    });
  }

  static String _when(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    String two(int n) => n.toString().padLeft(2, '0');
    return '${days[d.weekday - 1]} ${d.day}/${d.month} ${two(d.hour)}:${two(d.minute)}';
  }

  static String _size(num bytes) {
    if (bytes > 1e9) return '${(bytes / 1e9).toStringAsFixed(1)} GB';
    return '${(bytes / 1e6).toStringAsFixed(0)} MB';
  }

  Future<bool> _confirm(String title, String body, String yes) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(yes),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _openFile(Map<String, dynamic> f) async {
    final path = '${f['path']}';
    final action = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('${f['name']}'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'play'),
            child: const Text('Play'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'delete'),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'play') {
      final url = await _rec.playUrl(path);
      if (!mounted || url == null) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlusDirectPlayerScreen(url: url, title: '${f['name']}'),
        ),
      );
    } else if (await _confirm(
      'Delete this recording?',
      '${f['name']} will be deleted from your NAS. This can\'t be undone.',
      'Delete',
    )) {
      final ok = await _rec.delete(path);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ok ? 'Deleted.' : "That recording couldn't be deleted.")),
      );
      await _load();
    }
  }

  Future<void> _editNas() async {
    // The NAS address comes from the Plex connection, since Plex runs on it.
    final host = TextEditingController(
      text: _nas.host.isNotEmpty ? _nas.host : (_rec.nasHostFromPlex() ?? ''),
    );
    final share = TextEditingController(text: _nas.share);
    final folder = TextEditingController(text: _nas.folder);
    final user = TextEditingController(text: _nas.user);
    final pass = TextEditingController(text: _nas.password);
    // Lenny: the same boxes on the phone. Save and test there fills these
    // in and saves, just like the button here.
    final phone = PlusPhoneKeyboard.instance;
    final phoneLink = phone.nasUrl;
    StreamSubscription<Map<String, String>>? fromPhone;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) {
        fromPhone ??= phone.added.stream.listen((m) {
          if (m['kind'] != 'nas') return;
          host.text = m['host']!.trim();
          user.text = m['user']!.trim();
          pass.text = m['pass']!;
          if (m['share']!.trim().isNotEmpty) share.text = m['share']!.trim();
          if (m['folder']!.trim().isNotEmpty) folder.text = m['folder']!.trim();
          if (context.mounted) Navigator.pop(context, true);
        });
        return AlertDialog(
        title: const Text('Your NAS'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'Recordings are saved to a shared folder on your Synology '
                  '(turn on SMB in File Services). Use a NAS account that can '
                  'write to that folder. Press OK on a box to type, or use the '
                  'code to type on your phone.',
                ),
              ),
              if (phoneLink != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    children: [
                      Container(
                        color: Colors.white,
                        padding: const EdgeInsets.all(8),
                        child: QrImageView(data: phoneLink, size: 140),
                      ),
                      const SizedBox(width: 16),
                      const Expanded(
                        child: Text(
                          'Scan to fill these in on your phone. Press Save '
                          'and test there, or here with the remote.',
                        ),
                      ),
                    ],
                  ),
                ),
              PlusTvField(
                controller: host,
                autofocus: true,
                label: 'NAS address, like 192.168.1.45',
                url: true,
              ),
              PlusTvField(controller: user, label: 'NAS username'),
              PlusTvField(
                controller: pass,
                label: 'NAS password',
                password: true,
              ),
              PlusTvField(
                controller: share,
                label: 'Shared folder name, like video',
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Pick the shared folder from the NAS'),
                  onPressed: () async {
                    // Needs the address and the login filled in first.
                    final messenger = ScaffoldMessenger.maybeOf(context);
                    try {
                      final found = await _rec.shares(
                        host.text.trim(),
                        user.text.trim(),
                        pass.text,
                      );
                      if (!context.mounted) return;
                      if (found.isEmpty) {
                        messenger?.showSnackBar(
                          const SnackBar(content: Text('The NAS showed no shared folders for that login.')),
                        );
                        return;
                      }
                      final picked = await showDialog<String>(
                        context: context,
                        builder: (context) => SimpleDialog(
                          title: const Text('Shared folders'),
                          children: [
                            for (final (i, name) in found.indexed)
                              SimpleDialogOption(
                                onPressed: () => Navigator.pop(context, name),
                                child: Text(
                                  name,
                                  style: TextStyle(
                                    fontWeight: i == 0 ? FontWeight.w600 : FontWeight.w400,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                      if (picked != null) share.text = picked;
                    } catch (e) {
                      messenger?.showSnackBar(
                        SnackBar(
                          content: Text(
                            "Couldn't list the folders. Check the address, "
                            'username and password first. ($e)',
                          ),
                        ),
                      );
                    }
                  },
                ),
              ),
              PlusTvField(
                controller: folder,
                label: 'Folder inside it for Lenny',
              ),
            ],
          ),
        ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save and test')),
        ],
      );
      },
    );
    await fromPhone?.cancel();
    final nas = PlusNas(
      host: host.text.trim(),
      share: share.text.trim().replaceAll('/', ''),
      folder: folder.text.trim().isEmpty ? 'Lenny' : folder.text.trim(),
      user: user.text.trim(),
      password: pass.text,
    );
    for (final c in [host, share, folder, user, pass]) {
      c.dispose();
    }
    if (ok != true) return;
    await _rec.setNas(nas);
    final problem = await _rec.testNas(nas);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          problem == null
              ? 'Lenny can save to your NAS.'
              : "Lenny couldn't reach the NAS: $problem",
        ),
      ),
    );
    await _load();
  }

  Widget _section(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        color: Theme.of(context).colorScheme.primary,
      ),
    ),
  );

  List<Widget> _recordingsTab() => [
    if (!_nas.isSet)
      ListTile(
        leading: const Icon(Icons.dns_outlined),
        title: const Text('Set up your NAS'),
        subtitle: const Text('Recordings need somewhere to go'),
        onTap: _editNas,
      ),
    if (_running.isNotEmpty) _section('Recording now'),
    for (final r in _running)
      ListTile(
        leading: Icon(
          Icons.fiber_manual_record,
          color: r['error'] == null ? Colors.red : Colors.orange,
        ),
        title: Text('${r['title']}'),
        subtitle: Text(
          '${r['channel']} · ${_size((r['bytes'] as num?) ?? 0)}'
          '${r['kind'] == 'catchup' ? ' · catch-up' : ' · until ${_when((r['endAt'] as num).toInt())}'}'
          '${r['error'] == null ? '' : ' · problem: ${r['error']}'}',
        ),
        trailing: TextButton(
          onPressed: () async {
            if (await _confirm('Stop recording?', 'What has been recorded so far is kept.', 'Stop')) {
              await _rec.cancel('${r['id']}');
              await _load();
            }
          },
          child: const Text('Stop'),
        ),
      ),
    _section('On your NAS'),
    if (_files.isEmpty)
      ListTile(
        title: Text(_loading ? 'Looking…' : 'No recordings yet'),
        subtitle: const Text('Record from the TV guide: press OK on a programme'),
      ),
    for (final f in _files)
      ListTile(
        leading: Icon(
          '${f['path']}'.contains('/Catch-up/') ? Icons.history : Icons.movie_outlined,
        ),
        title: Text('${f['name']}'),
        subtitle: Text(
          '${_when((f['modified'] as num).toInt())} · ${_size((f['size'] as num?) ?? 0)}',
        ),
        onTap: () => _openFile(f),
        trailing: IconButton(
          tooltip: 'Delete',
          icon: const Icon(Icons.delete_outline),
          onPressed: () async {
            if (await _confirm(
              'Delete this recording?',
              '${f['name']} will be deleted from your NAS. This can\'t be undone.',
              'Delete',
            )) {
              await _rec.delete('${f['path']}');
              await _load();
            }
          },
        ),
      ),
  ];

  /// Lenny: a reminder you set by hand, for a website channel the guide has
  /// no schedule for. Lenny pops up at the time, and your phone gets it too.
  Future<void> _newWebReminder() async {
    final channels = [
      for (final t in await PlusSaved.all())
        if (t.kind == PlusSavedKind.channel) t,
    ];
    if (!mounted) return;
    if (channels.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Save a live channel from a website first.')),
      );
      return;
    }
    final channel = await showDialog<PlusSavedTitle>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Which channel?'),
        children: [
          for (final c in channels)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, c),
              child: Text(c.title),
            ),
        ],
      ),
    );
    if (channel == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(DateTime.now().add(const Duration(hours: 1))),
      helpText: 'When does it start?',
    );
    if (time == null || !mounted) return;
    final name = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("What's on?"),
        content: TextField(
          controller: name,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'e.g. Match of the Day'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context, name.text),
            child: const Text('Next'),
          ),
        ],
      ),
    );
    if (title == null || !mounted) return;
    final lead = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Remind me'),
        children: [
          for (final m in const [0, 5, 10, 15])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, m),
              child: Text(m == 0 ? 'When it starts' : '$m minutes before'),
            ),
        ],
      ),
    );
    if (lead == null) return;
    final now = DateTime.now();
    var start = DateTime(now.year, now.month, now.day, time.hour, time.minute);
    // A time earlier than now means tomorrow.
    if (!start.isAfter(now)) start = start.add(const Duration(days: 1));
    final shown = title.trim().isEmpty ? channel.title : title.trim();
    await _rec.addReminder(
      PlusReminder(
        id: 'lennyweb:${channel.url.hashCode}|${start.millisecondsSinceEpoch}',
        title: shown,
        channelName: channel.title,
        channelId: 'lennyweb:${channel.url.hashCode}',
        start: start,
        leadMinutes: lead,
        webUrl: channel.url,
        logo: channel.poster,
      ),
    );
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text("Lenny will remind you about $shown, here and on your phone.")),
    );
  }

  List<Widget> _plannerTab() {
    final reminders = [..._reminders]..sort((a, b) => a.start.compareTo(b.start));
    final planned = [..._planned.where((p) => p['kind'] != 'catchup')]
      ..sort((a, b) => (a['startAt'] as num).compareTo(b['startAt'] as num));
    return [
      _section('Reminders'),
      // Lenny: for a website channel with no schedule in the guide.
      ListTile(
        leading: const Icon(Icons.add_alarm_rounded),
        title: const Text('Remind me at…'),
        subtitle: const Text('For a channel saved from a website: pick a time and name it'),
        onTap: _newWebReminder,
      ),
      if (reminders.isEmpty)
        const ListTile(title: Text('None set'), subtitle: Text('Use Remind me in the TV guide')),
      for (final r in reminders)
        ListTile(
          leading: const Icon(Icons.notifications_active_outlined),
          title: Text(r.title),
          subtitle: Text(
            '${r.channelName} · ${_when(r.start.millisecondsSinceEpoch)} · ${r.leadMinutes} min before',
          ),
          trailing: IconButton(
            tooltip: 'Remove',
            icon: const Icon(Icons.close),
            onPressed: () async {
              await _rec.removeReminder(r.id);
              await _load();
            },
          ),
        ),
      _section('Recordings to come'),
      if (planned.isEmpty) const ListTile(title: Text('None planned')),
      for (final p in planned)
        ListTile(
          leading: const Icon(Icons.fiber_manual_record, color: Colors.red),
          title: Text('${p['title']}'),
          subtitle: Text('${p['channel']} · ${_when((p['startAt'] as num).toInt())}'),
          trailing: IconButton(
            tooltip: 'Cancel',
            icon: const Icon(Icons.close),
            onPressed: () async {
              await _rec.cancel('${p['id']}');
              await _load();
            },
          ),
        ),
      _section('Series'),
      if (_rules.isEmpty) const ListTile(title: Text('No series being recorded')),
      for (final rule in _rules)
        ListTile(
          leading: const Icon(Icons.repeat),
          title: Text(rule.title),
          subtitle: Text('Every showing on ${rule.channelName}'),
          trailing: TextButton(
            onPressed: () async {
              final choice = await showDialog<String>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text('Stop recording ${rule.title}?'),
                  content: const Text('Keep what it has recorded, or delete it too?'),
                  actions: [
                    TextButton(autofocus: true, onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                    TextButton(onPressed: () => Navigator.pop(context, 'keep'), child: const Text('Stop, keep recordings')),
                    FilledButton(onPressed: () => Navigator.pop(context, 'delete'), child: const Text('Stop and delete')),
                  ],
                ),
              );
              if (choice == null) return;
              await _rec.cancelSeries(rule, deleteRecordings: choice == 'delete');
              await _load();
            },
            child: const Text('Stop'),
          ),
        ),
      _section('Catch-up'),
      ListTile(
        leading: const Icon(Icons.history),
        title: Text(
          _catchup.isEmpty
              ? 'Off for every channel'
              : 'On for ${_catchup.length} channel${_catchup.length == 1 ? '' : 's'}',
        ),
        subtitle: const Text(
          'Up to three channels keep their last 24 hours on your NAS. Turn it '
          'on or off for a channel from the TV guide.',
        ),
      ),
    ];
  }

  List<Widget> _settingsTab() => [
    ListTile(
      leading: const Icon(Icons.dns_outlined),
      title: const Text('Your NAS'),
      subtitle: Text(
        _nas.isSet
            ? '${_nas.host} · ${_nas.share}/${_nas.folder}'
            : 'Not set up yet',
      ),
      onTap: _editNas,
    ),
    SwitchListTile(
      value: _pause,
      title: const Text('Pause and rewind live TV'),
      subtitle: const Text(
        'Plays channels through a buffer on the TV, so you can pause, rewind '
        'about 90 minutes and jump back to live.',
      ),
      onChanged: (on) async {
        await _rec.setPauseLive(on);
        await _load();
      },
    ),
    SwitchListTile(
      value: _window,
      title: const Text('Keep watching in a small window'),
      subtitle: const Text(
        'When you leave Live TV, the channel keeps playing in a corner while '
        'you browse. Press Stop on the remote to close it.',
      ),
      onChanged: (on) async {
        await _rec.setLiveWindow(on);
        await _load();
      },
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final tabs = const ['Recordings', 'Planner', 'Settings'];
    return Scaffold(
      appBar: AppBar(title: const Text('Lenny recordings')),
      body: Theme(
        data: plusFocusTheme(context),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Wrap(
              spacing: 8,
              children: [
                for (final (i, t) in tabs.indexed)
                  ChoiceChip(
                    label: Text(t),
                    selected: _tab == i,
                    autofocus: i == _tab,
                    onSelected: (_) => setState(() => _tab = i),
                  ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                children: switch (_tab) {
                  0 => _recordingsTab(),
                  1 => _plannerTab(),
                  _ => _settingsTab(),
                },
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}
