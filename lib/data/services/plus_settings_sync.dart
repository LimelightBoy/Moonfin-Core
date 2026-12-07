import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';

import '../../preference/user_preferences.dart';
import 'plugin_sync_service.dart';
import 'plus_saved.dart';
import 'plus_quiet.dart';

/// Lenny: keeps the settings of the TVs at home in step, straight over the
/// home network with no server in between. Each TV says hello on the network
/// every so often; whichever has the newer settings passes them to the
/// other. A TV set to keep its settings separate takes no part.
class PlusSettingsSync {
  PlusSettingsSync._();

  static final instance = PlusSettingsSync._();

  static const _announcePort = 8771;
  static const _httpPort = 8772;
  static const _path = '/lenny/settings';

  /// Lenny's own settings, which the sync profile doesn't cover.
  static final List<Preference<String>> _plusPrefs = [
    UserPreferences.plusIptvPlaylists,
    UserPreferences.plusIptvFavoriteChannels,
    UserPreferences.plusIptvHiddenChannels,
    UserPreferences.plusGameFolders,
    UserPreferences.plusMarkedIntros,
    UserPreferences.plusNtfyTopic,
    UserPreferences.plusCalendarReminders,
    UserPreferences.tmdbApiKey,
  ];

  final String _id = Random.secure().nextInt(1 << 32).toRadixString(16);
  late UserPreferences _prefs;
  HttpServer? _server;
  RawDatagramSocket? _socket;
  Timer? _announceTimer;
  Timer? _changeTimer;
  bool _importing = false;
  bool _started = false;

  /// What happened last, for the settings screen.
  final ValueNotifier<String> status = ValueNotifier<String>(
    'Looking for your other TV…',
  );

  /// Other TVs seen on the network, by address.
  final Map<String, DateTime> _peers = {};

  int get _changedAt => _prefs.get(UserPreferences.plusSettingsChangedAt);
  bool get _separate => _prefs.get(UserPreferences.plusSyncSeparate);

  Future<void> start(UserPreferences prefs) async {
    if (_started || kIsWeb) return;
    _started = true;
    _prefs = prefs;
    prefs.addListener(_onPrefsChanged);
    // Lenny: saved films and shows travel with the settings too.
    PlusSaved.changed.addListener(_onPrefsChanged);
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, _httpPort);
      _server!.listen((r) => unawaited(_handle(r)));
    } catch (e) {
      debugPrint('[SettingsSync] no http server: $e');
    }
    try {
      _socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        _announcePort,
        reuseAddress: true,
      );
      _socket!.broadcastEnabled = true;
      _socket!.listen((event) {
        if (event == RawSocketEvent.read) _onDatagram();
      });
    } catch (e) {
      debugPrint('[SettingsSync] no udp socket: $e');
    }
    _announce();
    _announceTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => _announce(),
    );
  }

  void _onPrefsChanged() {
    if (_importing) return;
    // Settings often change in bursts, so wait for them to settle.
    _changeTimer?.cancel();
    _changeTimer = Timer(const Duration(seconds: 2), () async {
      if (_importing) return;
      _importing = true;
      try {
        await _prefs.set(
          UserPreferences.plusSettingsChangedAt,
          DateTime.now().millisecondsSinceEpoch,
        );
      } finally {
        _importing = false;
      }
      _announce();
    });
  }

  void _announce() {
    final socket = _socket;
    if (socket == null || _separate) return;
    // Lenny: quiet while split screen is on; the next one after catches up.
    if (PlusQuiet.active.value) return;
    final message = utf8.encode(
      jsonEncode({'lenny': 1, 'id': _id, 'changedAt': _changedAt}),
    );
    try {
      socket.send(message, InternetAddress('255.255.255.255'), _announcePort);
    } catch (_) {}
  }

  void _onDatagram() {
    final datagram = _socket?.receive();
    if (datagram == null || _separate) return;
    try {
      final json = jsonDecode(utf8.decode(datagram.data));
      if (json is! Map || json['lenny'] != 1 || json['id'] == _id) return;
      final address = datagram.address.address;
      _peers[address] = DateTime.now();
      final theirs = (json['changedAt'] as num?)?.toInt() ?? 0;
      if (theirs > _changedAt) {
        unawaited(_pull(address));
      } else if (theirs < _changedAt) {
        unawaited(_push(address));
      } else if (status.value.startsWith('Looking')) {
        status.value = 'In step with your other TV.';
      }
    } catch (_) {}
  }

  Map<String, dynamic> _export() {
    final profile = GetIt.instance.isRegistered<PluginSyncService>()
        ? GetIt.instance<PluginSyncService>().plusExportSettings()
        : <String, dynamic>{};
    return {
      'changedAt': _changedAt,
      'profile': profile,
      'plus': {for (final p in _plusPrefs) p.key: _prefs.get(p)},
      'saved': ?PlusSaved.exportNow(),
    };
  }

  static bool _blank(String v) {
    final t = v.trim();
    return t.isEmpty || t == '[]' || t == '{}' || t == 'null';
  }

  /// Both TVs' copies of a list setting put together, or null when it isn't
  /// a list (then the newer one wins as before).
  static String? _merge(String mine, String theirs) {
    try {
      final a = jsonDecode(mine);
      final b = jsonDecode(theirs);
      if (a is List && b is List) {
        final out = [...b];
        final seen = {for (final x in b) jsonEncode(x)};
        for (final x in a) {
          if (seen.add(jsonEncode(x))) out.add(x);
        }
        return jsonEncode(out);
      }
      if (a is Map && b is Map) {
        return jsonEncode({...a, ...b});
      }
    } catch (_) {}
    return null;
  }

  Future<bool> _import(Map<dynamic, dynamic> json) async {
    final theirs = (json['changedAt'] as num?)?.toInt() ?? 0;
    if (_separate || theirs <= _changedAt) return false;
    _importing = true;
    try {
      final profile = json['profile'];
      if (profile is Map && GetIt.instance.isRegistered<PluginSyncService>()) {
        await GetIt.instance<PluginSyncService>().plusImportSettings(
          profile.cast<String, dynamic>(),
        );
      }
      final plus = json['plus'];
      if (plus is Map) {
        for (final p in _plusPrefs) {
          final value = plus[p.key];
          if (value is! String) continue;
          final mine = _prefs.get(p);
          // Lenny: a blank setting from the other TV never wipes one this
          // TV has (that's how the TMDB key and favourites kept vanishing),
          // and lists are merged rather than replaced.
          if (_blank(value)) {
            if (!_blank(mine)) continue;
          } else if (!_blank(mine) &&
              p.key == UserPreferences.plusIptvFavoriteChannels.key) {
            // Starred channels from both TVs are kept.
            final merged = _merge(mine, value);
            if (merged != null) {
              await _prefs.set(p, merged);
              continue;
            }
          }
          await _prefs.set(p, value);
        }
      }
      final saved = json['saved'];
      if (saved is List && saved.isNotEmpty) {
        await PlusSaved.importList(saved);
      }
      await _prefs.set(UserPreferences.plusSettingsChangedAt, theirs);
    } finally {
      _importing = false;
    }
    status.value = 'Settings copied from your other TV.';
    return true;
  }

  Future<void> _pull(String address) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.get(address, _httpPort, _path);
      final response = await request.close();
      if (response.statusCode != 200) return;
      final body = await utf8.decodeStream(response);
      final json = jsonDecode(body);
      if (json is Map) await _import(json);
    } catch (e) {
      debugPrint('[SettingsSync] pull failed: $e');
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _push(String address) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.post(address, _httpPort, _path);
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(_export()));
      final response = await request.close();
      await response.drain<void>();
      if (response.statusCode == 200) {
        status.value = 'Settings sent to your other TV.';
      }
    } catch (e) {
      debugPrint('[SettingsSync] push failed: $e');
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      if (request.uri.path != _path || _separate) {
        response.statusCode = HttpStatus.notFound;
      } else if (request.method == 'GET') {
        response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(_export()));
      } else if (request.method == 'POST') {
        final body = await utf8.decodeStream(request);
        final json = jsonDecode(body);
        final applied = json is Map && await _import(json);
        response.statusCode = applied ? HttpStatus.ok : HttpStatus.noContent;
      } else {
        response.statusCode = HttpStatus.methodNotAllowed;
      }
    } catch (_) {
      response.statusCode = HttpStatus.badRequest;
    }
    await response.close();
  }

  /// Sends this TV's settings to every other TV seen, whatever their age.
  Future<void> pushNow() async {
    if (_separate) return;
    await _prefs.set(
      UserPreferences.plusSettingsChangedAt,
      DateTime.now().millisecondsSinceEpoch,
    );
    if (_peers.isEmpty) {
      status.value = 'No other TV found yet. Open Lenny on it.';
      _announce();
      return;
    }
    for (final address in _peers.keys) {
      await _push(address);
    }
  }

  void dispose() {
    _announceTimer?.cancel();
    _changeTimer?.cancel();
    _socket?.close();
    _server?.close(force: true);
  }
}
