import 'plus_plex.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart';
import 'package:server_plex/server_plex.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../preference/user_preferences.dart';
import 'plus_calendar.dart';
import 'plus_notify.dart';
import 'plus_plex.dart';
import 'plus_quiet.dart';
import 'plus_web_guide.dart';

/// Lenny's NAS, where recordings go: an SMB share on the Synology.
class PlusNas {
  const PlusNas({
    required this.host,
    required this.share,
    required this.folder,
    required this.user,
    required this.password,
  });

  final String host;
  final String share;
  final String folder;
  final String user;
  final String password;

  bool get isSet => host.trim().isNotEmpty && share.trim().isNotEmpty;

  Map<String, String> toJson() => {
    'host': host,
    'share': share,
    'folder': folder,
    'user': user,
    'password': password,
  };

  static PlusNas fromJson(Map<String, dynamic> j) => PlusNas(
    host: '${j['host'] ?? ''}',
    share: '${j['share'] ?? ''}',
    folder: '${j['folder'] ?? 'Lenny'}',
    user: '${j['user'] ?? ''}',
    password: '${j['password'] ?? ''}',
  );

  static const empty = PlusNas(
    host: '',
    share: '',
    folder: 'Lenny',
    user: '',
    password: '',
  );
}

/// A reminder for a programme: spoken, shown and sent to the phone.
class PlusReminder {
  const PlusReminder({
    required this.id,
    required this.title,
    required this.channelName,
    required this.channelId,
    required this.start,
    required this.leadMinutes,
    this.webUrl,
    this.phoneBooked = false,
    this.logo,
  });

  final String id;
  final String title;
  final String channelName;
  final String channelId;
  final DateTime start;
  final int leadMinutes;

  /// Lenny: for a channel saved from a website, its page, so Watch now
  /// opens it.
  final String? webUrl;

  /// Lenny: the phone alert was handed to ntfy when the reminder was set,
  /// to arrive on time even with the TV off, so it isn't sent again.
  final bool phoneBooked;

  /// Lenny: the channel's logo, for the calendar.
  final String? logo;

  PlusReminder booked() => PlusReminder(
    id: id,
    title: title,
    channelName: channelName,
    channelId: channelId,
    start: start,
    leadMinutes: leadMinutes,
    webUrl: webUrl,
    phoneBooked: true,
    logo: logo,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'channelName': channelName,
    'channelId': channelId,
    'start': start.millisecondsSinceEpoch,
    'lead': leadMinutes,
    'webUrl': ?webUrl,
    if (phoneBooked) 'phone': true,
    'logo': ?logo,
  };

  static PlusReminder fromJson(Map<String, dynamic> j) => PlusReminder(
    id: '${j['id']}',
    title: '${j['title']}',
    channelName: '${j['channelName'] ?? ''}',
    channelId: '${j['channelId'] ?? ''}',
    start: DateTime.fromMillisecondsSinceEpoch((j['start'] as num).toInt()),
    leadMinutes: (j['lead'] as num?)?.toInt() ?? 5,
    webUrl: j['webUrl'] as String?,
    phoneBooked: j['phone'] == true,
    logo: j['logo'] as String?,
  );
}

/// A series rule: record every showing of [title] on [channelKey].
class PlusSeriesRule {
  const PlusSeriesRule({
    required this.title,
    required this.channelKey,
    required this.channelName,
  });

  final String title;
  final String channelKey;
  final String channelName;

  Map<String, String> toJson() => {
    'title': title,
    'channelKey': channelKey,
    'channelName': channelName,
  };

  static PlusSeriesRule fromJson(Map<String, dynamic> j) => PlusSeriesRule(
    title: '${j['title']}',
    channelKey: '${j['channelKey']}',
    channelName: '${j['channelName'] ?? ''}',
  );
}

/// Lenny: recording live TV to the NAS, the pause-and-rewind buffer,
/// catch-up on favourite channels, spoken reminders and the planner.
class PlusRecorder {
  PlusRecorder._();

  static final instance = PlusRecorder._();

  static const _channel = MethodChannel('lenny/recorder');
  static const _platform = MethodChannel('org.moonfin.androidtv/platform');

  static const _nasKey = 'plus_nas';
  static const _remindersKey = 'plus_reminders';
  static const _seriesKey = 'plus_series_rules';
  static const _remindSeriesKey = 'lenny_remind_series';
  static const _catchupKey = 'plus_catchup_channels';
  static const _pauseKey = 'plus_pause_live';
  static const _windowKey = 'plus_live_window';

  /// Notes the planner and recordings screens listen to.
  final ValueNotifier<int> changed = ValueNotifier<int>(0);

  /// A reminder that has just come due, for the app to show.
  final StreamController<PlusReminder> due =
      StreamController<PlusReminder>.broadcast();

  final _timers = <String, Timer>{};

  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  PlexIptv? get _iptv {
    return plusPlex()?.iptv;
  }

  // ---- Settings ---------------------------------------------------------

  Future<PlusNas> nas() async {
    final raw = (await _prefs).getString(_nasKey);
    if (raw == null || raw.isEmpty) return PlusNas.empty;
    try {
      return PlusNas.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return PlusNas.empty;
    }
  }

  Future<void> setNas(PlusNas nas) async {
    await (await _prefs).setString(_nasKey, jsonEncode(nas.toJson()));
    changed.value++;
  }

  /// The shared folders on the NAS at [host], to pick from. Throws with
  /// what went wrong when it can't log in.
  Future<List<String>> shares(String host, String user, String password) async {
    final list = await _channel.invokeMethod<List<dynamic>>('shares', {
      'nas': {'host': host, 'user': user, 'password': password},
    });
    return [for (final s in list ?? const []) '$s'];
  }

  /// The NAS's address from the Plex connection, since Plex runs on it.
  String? nasHostFromPlex() {
    final plex = plusPlex();
    if (plex == null) return null;
    final host = Uri.tryParse(plex.baseUrl)?.host;
    if (host == null || host.isEmpty) return null;
    // Only a home-network address; a plex.direct or remote one won't do.
    final private = RegExp(
      r'^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)',
    ).hasMatch(host);
    if (private) return host;
    // plex.direct names carry the address, like 192-168-1-45.abc.plex.direct.
    final m = RegExp(r'^(\d+)-(\d+)-(\d+)-(\d+)\.').firstMatch(host);
    if (m != null) {
      final ip = '${m[1]}.${m[2]}.${m[3]}.${m[4]}';
      if (RegExp(r'^(10\.|192\.168\.|172\.)').hasMatch(ip)) return ip;
    }
    return null;
  }

  /// Null when Lenny can reach the share, else what went wrong.
  Future<String?> testNas(PlusNas nas) async {
    if (!_android) return 'Recording works on the TV only.';
    try {
      return await _channel.invokeMethod<String>('test', {'nas': nas.toJson()});
    } catch (e) {
      return '$e';
    }
  }

  // Off unless turned on: it records every channel watched to the TV.
  Future<bool> pauseLiveOn() async => (await _prefs).getBool(_pauseKey) ?? false;

  Future<void> setPauseLive(bool on) async {
    await (await _prefs).setBool(_pauseKey, on);
    _applyRewriter(on);
  }

  Future<bool> liveWindowOn() async =>
      (await _prefs).getBool(_windowKey) ?? false;

  Future<void> setLiveWindow(bool on) async =>
      (await _prefs).setBool(_windowKey, on);

  // ---- Start-up -----------------------------------------------------------

  /// Sets up the pause buffer, reminders and series rules. Call once.
  Future<void> init() async {
    if (!_android) return;
    _applyRewriter(await pauseLiveOn());
    for (final r in await reminders()) {
      _arm(r);
    }
    // Series rules are matched against the guide now and every half hour.
    unawaited(refreshSeries());
    Timer.periodic(const Duration(minutes: 30), (_) => refreshSeries());
    unawaited(refreshRemindSeries());
    Timer.periodic(const Duration(minutes: 30), (_) => refreshRemindSeries());
  }

  final _watching = <String>{};

  void _applyRewriter(bool on) {
    PlexIptv.liveUrlRewriter = on
        ? (url) async {
            // Only HLS streams can be buffered and replayed as HLS.
            if (!url.toLowerCase().contains('.m3u8')) return url;
            for (final old in _watching.where((u) => u != url).toList()) {
              unawaited(_unwatch(old));
            }
            final local = await _channel
                .invokeMethod<String>('watch', {'url': url, 'minutes': 90})
                .timeout(const Duration(seconds: 15));
            _watching.add(url);
            return local ?? url;
          }
        : null;
  }

  Future<void> _unwatch(String url) async {
    _watching.remove(url);
    try {
      await _channel.invokeMethod<void>('unwatch', {'url': url});
    } catch (_) {}
  }

  /// Called when Live TV closes: the buffer stops unless a recording uses it.
  Future<void> stopWatching() async {
    for (final url in _watching.toList()) {
      await _unwatch(url);
    }
  }

  // ---- Recording ----------------------------------------------------------

  static String _safe(String s) =>
      s.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ').trim();

  /// Records a channel's programme to the NAS. [start] and [end] are the
  /// programme's times; a minute is added either side. Returns a message to
  /// show when it can't.
  Future<String?> record({
    required String channelId,
    required String title,
    required DateTime start,
    required DateTime end,
    String? series,
    String? channelName,
  }) async {
    if (!_android) return 'Recording works on the TV only.';
    final settings = await nas();
    if (!settings.isSet) {
      return 'Set up your NAS first in Settings > Lenny > Recordings.';
    }
    final key = plexIptvKeyFromChannelId(channelId);
    final playlist = key == null ? null : await _iptv?.channel(key);
    // Lenny: Plex's own free channels record to the NAS too.
    final cloud = playlist == null ? plexLiveRecordUrl?.call(channelId) : null;
    if (playlist == null && cloud == null) {
      return "Lenny can't record this channel.";
    }
    final channel = (
      key: key ?? _cloudKey(channelId),
      name: playlist?.name ?? channelName ?? 'Plex',
      url: playlist?.url ?? cloud!,
    );
    final id = 'rec-${channel.key}-${start.millisecondsSinceEpoch}';
    final folder =
        '${settings.folder.isEmpty ? 'Lenny' : settings.folder}/Recordings/${_safe(series ?? title)}';
    try {
      await _channel.invokeMethod<void>('schedule', {
        'id': id,
        'kind': 'record',
        'title': title,
        'channel': channel.name,
        'url': channel.url,
        'startAt': start.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch,
        'endAt': end.add(const Duration(minutes: 2)).millisecondsSinceEpoch,
        'nas': settings.toJson(),
        'folder': folder,
      });
      changed.value++;
      unawaited(_tellPhone('Recording set: $title on ${channel.name}'));
      return null;
    } catch (e) {
      return 'Lenny could not set the recording: $e';
    }
  }

  /// Lenny: starts recording the channel being watched straight away, for up
  /// to four hours or until [cancel] is called with the id. Playlist channels
  /// record from their own link; Plex's channels from the stream playing now.
  /// Returns the recording's id, or a message when it can't record.
  Future<(String?, String?)> recordNow({
    required String channelId,
    required String channelName,
    required String title,
    String? streamUrl,
  }) async {
    if (!_android) return (null, 'Recording works on the TV only.');
    final settings = await nas();
    if (!settings.isSet) {
      return (null, 'Set up your NAS first in Settings > Lenny > Recordings.');
    }
    final key = plexIptvKeyFromChannelId(channelId);
    final channel = key == null ? null : await _iptv?.channel(key);
    // Plex's own channels record from Plex's stream, not the player's copy.
    final url = channel?.url ?? plexLiveRecordUrl?.call(channelId) ?? streamUrl;
    if (url == null || url.isEmpty) {
      return (null, "Lenny couldn't find this channel's stream to record.");
    }
    final now = DateTime.now();
    final id = 'now-${channelId.hashCode}-${now.millisecondsSinceEpoch}';
    final stamp =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}.${now.minute.toString().padLeft(2, '0')}';
    final name = _safe(title.isEmpty ? channelName : title);
    final folder =
        '${settings.folder.isEmpty ? 'Lenny' : settings.folder}/Recordings/$name';
    try {
      await _channel.invokeMethod<void>('schedule', {
        'id': id,
        'kind': 'record',
        'title': '$name $stamp',
        'channel': channelName,
        'url': url,
        'startAt': now.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch,
        'endAt': now.add(const Duration(hours: 4)).millisecondsSinceEpoch,
        'nas': settings.toJson(),
        'folder': folder,
      });
      changed.value++;
      return (id, null);
    } catch (e) {
      return (null, 'Lenny could not start the recording: $e');
    }
  }

  /// Records every showing of [title] on the channel from now on.
  Future<String?> recordSeries({
    required String channelId,
    required String title,
  }) async {
    final key = plexIptvKeyFromChannelId(channelId);
    final channel = key == null ? null : await _iptv?.channel(key);
    if (channel == null) {
      return 'Only channels from your playlists can be recorded by Lenny.';
    }
    final rules = await seriesRules();
    if (!rules.any((r) => r.title == title && r.channelKey == channel.key)) {
      rules.add(
        PlusSeriesRule(
          title: title,
          channelKey: channel.key,
          channelName: channel.name,
        ),
      );
      await _saveRules(rules);
    }
    await refreshSeries();
    return null;
  }

  Future<List<PlusSeriesRule>> seriesRules() async {
    final raw = (await _prefs).getString(_seriesKey);
    if (raw == null) return [];
    try {
      return [
        for (final e in jsonDecode(raw) as List)
          PlusSeriesRule.fromJson((e as Map).cast<String, dynamic>()),
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveRules(List<PlusSeriesRule> rules) async {
    await (await _prefs).setString(
      _seriesKey,
      jsonEncode([for (final r in rules) r.toJson()]),
    );
    changed.value++;
  }

  /// Stops a series rule. [deleteRecordings] also deletes what it recorded.
  Future<void> cancelSeries(
    PlusSeriesRule rule, {
    bool deleteRecordings = false,
  }) async {
    final rules = await seriesRules()
      ..removeWhere(
        (r) => r.title == rule.title && r.channelKey == rule.channelKey,
      );
    await _saveRules(rules);
    for (final p in await planned()) {
      if ('${p['id']}'.startsWith('rec-${rule.channelKey}-') &&
          p['title'] == rule.title) {
        await cancel('${p['id']}');
      }
    }
    if (deleteRecordings) {
      final settings = await nas();
      final folder =
          '${settings.folder.isEmpty ? 'Lenny' : settings.folder}/Recordings/${_safe(rule.title)}';
      for (final f in await recordings(folder: folder)) {
        await delete('${f['path']}');
      }
    }
  }

  /// Schedules the next day and a half of showings for every series rule.
  Future<void> refreshSeries() async {
    // Lenny: waits while split screen is on.
    if (PlusQuiet.hold('series', () => unawaited(refreshSeries()))) return;
    final rules = await seriesRules();
    final iptv = _iptv;
    if (rules.isEmpty || iptv == null) return;
    final now = DateTime.now();
    try {
      final shows = await iptv.programmes(
        now,
        now.add(const Duration(hours: 36)),
        keys: {for (final r in rules) r.channelKey},
      );
      for (final (channel, programme) in shows) {
        for (final rule in rules) {
          if (rule.channelKey != channel.key) continue;
          if (programme.title.trim().toLowerCase() !=
              rule.title.trim().toLowerCase()) {
            continue;
          }
          if (programme.stop.isBefore(now)) continue;
          await record(
            channelId: 'channel-$plexIptvSourceName-${channel.key}',
            title: programme.title,
            start: programme.start.toLocal(),
            end: programme.stop.toLocal(),
            series: rule.title,
          );
        }
      }
    } catch (e) {
      debugPrint('[PlusRecorder] series: $e');
    }
  }

  // ---- Series reminders ---------------------------------------------------

  /// A title without "[NEW]" and the like, for matching every showing.
  static String seriesTitle(String title) => title
      .replaceAll(RegExp(r'[\[(]\s*new\s*[\])]', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toLowerCase();

  /// Lenny: the shows to be reminded about every time they're on a channel.
  Future<List<Map<String, dynamic>>> remindSeriesRules() async {
    final raw = (await _prefs).getString(_remindSeriesKey);
    if (raw == null) return [];
    try {
      return [for (final e in jsonDecode(raw) as List) (e as Map).cast<String, dynamic>()];
    } catch (_) {
      return [];
    }
  }

  Future<bool> hasRemindSeries(String channelId, String title) async {
    final t = seriesTitle(title);
    return (await remindSeriesRules()).any((r) => r['channelId'] == channelId && r['title'] == t);
  }

  /// Reminds about every showing of [title] on this channel from now on.
  Future<void> remindSeries({
    required String channelId,
    required String channelName,
    required String title,
    required int leadMinutes,
    String? webUrl,
    String? logo,
  }) async {
    final t = seriesTitle(title);
    final rules = await remindSeriesRules()
      ..removeWhere((r) => r['channelId'] == channelId && r['title'] == t)
      ..add({
        'channelId': channelId,
        'channelName': channelName,
        'title': t,
        'shown': title,
        'lead': leadMinutes,
        'webUrl': ?webUrl,
        'logo': ?logo,
      });
    await (await _prefs).setString(_remindSeriesKey, jsonEncode(rules));
    await refreshRemindSeries();
  }

  /// Stops the series reminder, and the reminders it set that haven't gone off.
  Future<void> stopRemindSeries(String channelId, String title) async {
    final t = seriesTitle(title);
    final rules = await remindSeriesRules()
      ..removeWhere((r) => r['channelId'] == channelId && r['title'] == t);
    await (await _prefs).setString(_remindSeriesKey, jsonEncode(rules));
    final now = DateTime.now();
    for (final r in await reminders()) {
      if (r.channelId == channelId && seriesTitle(r.title) == t && r.start.isAfter(now)) {
        await removeReminder(r.id);
      }
    }
  }

  /// Sets a reminder for each showing in the next day and a half that matches
  /// a series reminder. Reminders already set are left as they are.
  Future<void> refreshRemindSeries() async {
    final rules = await remindSeriesRules();
    if (rules.isEmpty) return;
    final now = DateTime.now();
    final until = now.add(const Duration(hours: 36));
    final have = {for (final r in await reminders()) r.id};
    final found = <(Map<String, dynamic>, String, DateTime)>[];
    try {
      final iptvKeys = <String>{
        for (final r in rules) ?plexIptvKeyFromChannelId('${r['channelId']}'),
      };
      final iptv = _iptv;
      if (iptvKeys.isNotEmpty && iptv != null) {
        final shows = await iptv.programmes(now, until, keys: iptvKeys);
        for (final (channel, programme) in shows) {
          for (final rule in rules) {
            if (plexIptvKeyFromChannelId('${rule['channelId']}') != channel.key) continue;
            if (seriesTitle(programme.title) != rule['title']) continue;
            found.add((rule, programme.title, programme.start.toLocal()));
          }
        }
      }
      await PlusWebGuide.start();
      for (final rule in rules) {
        final url = rule['webUrl'] as String?;
        if (url == null) continue;
        for (final (start, _, title, _)
            in PlusWebGuide.all[url] ?? const <(DateTime, DateTime, String, String)>[]) {
          if (seriesTitle(title) == rule['title']) found.add((rule, title, start.toLocal()));
        }
      }
      for (final (rule, title, start) in found) {
        if (!start.isAfter(now) || start.isAfter(until)) continue;
        final id = '${rule['channelId']}|${start.millisecondsSinceEpoch}';
        if (have.contains(id)) continue;
        have.add(id);
        await addReminder(
          PlusReminder(
            id: id,
            title: title,
            channelName: '${rule['channelName'] ?? ''}',
            channelId: '${rule['channelId']}',
            start: start,
            leadMinutes: (rule['lead'] as num?)?.toInt() ?? 5,
            webUrl: rule['webUrl'] as String?,
            logo: rule['logo'] as String?,
          ),
        );
      }
    } catch (e) {
      debugPrint('[PlusRecorder] series reminders: $e');
    }
  }

  /// The source name in Live TV channel ids for playlist channels.
  static const plexIptvSourceName = 'm3u';

  Future<void> cancel(String id) async {
    try {
      await _channel.invokeMethod<void>('cancel', {'id': id});
    } catch (_) {}
    changed.value++;
  }

  Future<List<Map<String, dynamic>>> _list(String method) async {
    if (!_android) return const [];
    try {
      final list = await _channel.invokeMethod<List<dynamic>>(method);
      return [
        for (final e in list ?? const [])
          if (e is Map) e.cast<String, dynamic>(),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<List<Map<String, dynamic>>> planned() => _list('planned');

  Future<List<Map<String, dynamic>>> running() => _list('running');

  /// Whether a recording is planned or running for this channel and start.
  static String _cloudKey(String channelId) =>
      channelId.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');

  /// The id a recording of [channelId] starting at [start] goes by.
  static String recordingId(String channelId, DateTime start) =>
      'rec-${plexIptvKeyFromChannelId(channelId) ?? _cloudKey(channelId)}-'
      '${start.millisecondsSinceEpoch}';

  Future<bool> isRecording(String channelId, DateTime start) async {
    final id = recordingId(channelId, start);
    return [...await planned(), ...await running()].any((p) => p['id'] == id);
  }

  /// Recordings on the NAS, newest first.
  Future<List<Map<String, dynamic>>> recordings({String? folder}) async {
    if (!_android) return const [];
    final settings = await nas();
    if (!settings.isSet) return const [];
    try {
      final list = await _channel.invokeMethod<List<dynamic>>('list', {
        'nas': settings.toJson(),
        'folder': folder ?? (settings.folder.isEmpty ? 'Lenny' : settings.folder),
      });
      return [
        for (final e in list ?? const [])
          if (e is Map) e.cast<String, dynamic>(),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Deletes one recording (only files in Lenny's folder can go).
  Future<bool> delete(String path) async {
    final settings = await nas();
    final root = settings.folder.isEmpty ? 'Lenny' : settings.folder;
    if (!path.startsWith('$root/')) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('delete', {
        'nas': settings.toJson(),
        'path': path,
      });
      changed.value++;
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Where the player plays a NAS recording from.
  Future<String?> playUrl(String path) async {
    final settings = await nas();
    try {
      return await _channel.invokeMethod<String>('playUrl', {
        'nas': settings.toJson(),
        'path': path,
      });
    } catch (_) {
      return null;
    }
  }

  // ---- Catch-up -----------------------------------------------------------

  /// Lenny: where to watch a programme that's on (or was on today) from its
  /// start: a recording of it that's running, else the channel's catch-up.
  /// Null when neither has it.
  Future<String?> fromStartUrl(String channelId, DateTime start) async {
    if (!_android) return null;
    final settings = await nas();
    if (!settings.isSet) return null;
    final key = plexIptvKeyFromChannelId(channelId);
    final channel = key == null ? null : await _iptv?.channel(key);
    if (channel == null) return null;
    try {
      // A recording that began by the programme's start.
      for (final r in await running()) {
        final path = '${r['path'] ?? ''}';
        final began = (r['startAt'] as num?)?.toInt() ?? 0;
        if (r['kind'] != 'catchup' &&
            r['channel'] == channel.name &&
            path.endsWith('.ts') &&
            began > 0 &&
            began <= start.add(const Duration(minutes: 2)).millisecondsSinceEpoch) {
          return await _channel.invokeMethod<String>('fromUrl', {
            'nas': settings.toJson(),
            'path': path,
          });
        }
      }
      if (!(await catchupChannels()).contains(channel.key)) return null;
      if (DateTime.now().difference(start) > const Duration(hours: 23)) return null;
      final folder =
          '${settings.folder.isEmpty ? 'Lenny' : settings.folder}/Catch-up/${_safe(channel.name)}';
      return await _channel.invokeMethod<String>('fromUrl', {
        'nas': settings.toJson(),
        'folder': folder,
        'from': start.millisecondsSinceEpoch,
      });
    } catch (_) {
      return null;
    }
  }

  /// Whether catch-up is on for this channel.
  Future<bool> hasCatchup(String channelId) async {
    final key = plexIptvKeyFromChannelId(channelId);
    final channel = key == null ? null : await _iptv?.channel(key);
    return channel != null && (await catchupChannels()).contains(channel.key);
  }

  Future<List<String>> catchupChannels() async =>
      (await _prefs).getStringList(_catchupKey) ?? const [];

  /// Lenny: catch-up on the NAS is gone (watch from the start uses the
  /// broadcasters' own players), so any channel still keeping one stops.
  Future<void> stopAllCatchup() async {
    final list = await catchupChannels();
    if (list.isEmpty) return;
    for (final key in list) {
      try {
        await cancel('catchup-$key');
      } catch (_) {}
    }
    await (await _prefs).setStringList(_catchupKey, const []);
    changed.value++;
  }

  /// Turns catch-up on or off for a channel, at most three at once. Returns
  /// a message when it can't.
  Future<String?> setCatchup(String channelId, bool on) async {
    final key = plexIptvKeyFromChannelId(channelId);
    final channel = key == null ? null : await _iptv?.channel(key);
    if (channel == null) return 'Only playlist channels can have catch-up.';
    final list = [...await catchupChannels()];
    final settings = await nas();
    if (on) {
      if (!settings.isSet) {
        return 'Set up your NAS first in Settings > Lenny > Recordings.';
      }
      if (!list.contains(channel.key)) {
        if (list.length >= 3) return 'Catch-up is on for three channels already.';
        list.add(channel.key);
      }
      await _channel.invokeMethod<void>('schedule', {
        'id': 'catchup-${channel.key}',
        'kind': 'catchup',
        'title': channel.name,
        'channel': channel.name,
        'url': channel.url,
        'startAt': 0,
        'endAt': 0,
        'nas': settings.toJson(),
        'folder':
            '${settings.folder.isEmpty ? 'Lenny' : settings.folder}/Catch-up/${_safe(channel.name)}',
      });
    } else {
      list.remove(channel.key);
      await cancel('catchup-${channel.key}');
    }
    await (await _prefs).setStringList(_catchupKey, list);
    changed.value++;
    return null;
  }

  // ---- Reminders ----------------------------------------------------------

  Future<List<PlusReminder>> reminders() async {
    final raw = (await _prefs).getString(_remindersKey);
    if (raw == null) return [];
    try {
      final now = DateTime.now();
      return [
        for (final e in jsonDecode(raw) as List)
          if (PlusReminder.fromJson((e as Map).cast<String, dynamic>())
              case final r when r.start.isAfter(now.subtract(const Duration(hours: 1))))
            r,
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveReminders(List<PlusReminder> list) async {
    await (await _prefs).setString(
      _remindersKey,
      jsonEncode([for (final r in list) r.toJson()]),
    );
    changed.value++;
  }

  Future<void> addReminder(PlusReminder reminder) async {
    // Lenny: the phone alert is booked with ntfy now, for the right time, so
    // it arrives even if the TV is off by then.
    if (!reminder.phoneBooked && await _bookPhone(reminder)) {
      reminder = reminder.booked();
    }
    final list = await reminders()
      ..removeWhere((r) => r.id == reminder.id)
      ..add(reminder);
    await _saveReminders(list);
    _arm(reminder);
  }

  Future<void> removeReminder(String id) async {
    _timers.remove(id)?.cancel();
    await _saveReminders(await reminders()..removeWhere((r) => r.id == id));
  }

  void _arm(PlusReminder r) {
    _timers.remove(r.id)?.cancel();
    final at = r.start.subtract(Duration(minutes: r.leadMinutes));
    final wait = at.difference(DateTime.now());
    if (wait.isNegative && r.start.isBefore(DateTime.now())) return;
    _timers[r.id] = Timer(wait.isNegative ? Duration.zero : wait, () {
      _timers.remove(r.id);
      unawaited(_fire(r));
    });
  }

  static String _reminderText(PlusReminder r) {
    final when = r.leadMinutes <= 0
        ? 'is starting now'
        : 'starts in ${r.leadMinutes} minute${r.leadMinutes == 1 ? '' : 's'}';
    return '${r.title} $when on ${r.channelName}.';
  }

  /// Hands the phone alert to ntfy to deliver at the reminder's time.
  Future<bool> _bookPhone(PlusReminder r) async {
    try {
      final topic = await PlusNotify.topic();
      final at = r.start.subtract(Duration(minutes: r.leadMinutes));
      if (!at.isAfter(DateTime.now().add(const Duration(seconds: 30)))) return false;
      // ntfy holds messages for up to about three days.
      if (at.isAfter(DateTime.now().add(const Duration(days: 3)))) return false;
      return await sendNtfy(
        topic,
        title: 'Lenny reminder',
        message: _reminderText(r),
        at: at,
        tags: 'alarm_clock',
      );
    } catch (_) {
      return false;
    }
  }

  Future<void> _fire(PlusReminder r) async {
    // Lenny: no voiceover; the pop-up and the phone alert are enough.
    final text = _reminderText(r);
    due.add(r);
    if (!r.phoneBooked) await _tellPhone(text);
  }

  Future<void> _tellPhone(String text) async {
    try {
      await sendNtfy(await PlusNotify.topic(), title: 'Lenny', message: text);
    } catch (_) {}
  }
}
