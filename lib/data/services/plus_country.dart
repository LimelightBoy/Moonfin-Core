import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:server_plex/server_plex.dart' show plexIptvCountries;
import 'package:shared_preferences/shared_preferences.dart';

import 'plus_vpn.dart';

/// Which playlist channels Live TV shows.
enum PlusChannelCountries {
  /// The country the connection appears to be in (the VPN's, when it's on).
  matchVpn,

  /// UK and US channels.
  ukUs,

  /// Every country.
  all,
}

/// Lenny: works out which country the TV's connection is in, and keeps Live
/// TV to that country's channels when set to "Match my VPN". Rechecks when
/// the network changes (a VPN connecting or dropping) and when Live TV opens.
class PlusCountry {
  PlusCountry._();
  static final instance = PlusCountry._();

  static const _modeKey = 'lenny_channel_countries';

  /// The connection's country as a two-letter code (`GB`, `US`...), once
  /// known. Changes when the VPN changes country.
  final ValueNotifier<String?> country = ValueNotifier<String?>(null);

  PlusChannelCountries _mode = PlusChannelCountries.matchVpn;
  PlusChannelCountries get mode => _mode;

  DateTime _checkedAt = DateTime.fromMillisecondsSinceEpoch(0);
  Future<String?>? _checking;
  StreamSubscription<List<ConnectivityResult>>? _networkSub;
  Timer? _debounce;

  static final _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 5),
      responseType: ResponseType.plain,
    ),
  );

  Future<void> init() async {
    try {
      final p = await SharedPreferences.getInstance();
      final saved = p.getString(_modeKey);
      // The old "UK and US only" switch, if it was turned off.
      final oldUkUs = p.getBool('lenny_uk_us_only');
      _mode = PlusChannelCountries.values.firstWhere(
        (m) => m.name == saved,
        orElse: () => oldUkUs == false
            ? PlusChannelCountries.all
            : PlusChannelCountries.matchVpn,
      );
    } catch (_) {}
    _apply();
    unawaited(checkNow());
    _networkSub ??= Connectivity().onConnectivityChanged.listen((_) {
      // A VPN takes a moment to settle after connecting.
      _debounce?.cancel();
      _debounce = Timer(const Duration(seconds: 4), () => unawaited(checkNow()));
    });
  }

  Future<void> setMode(PlusChannelCountries mode) async {
    _mode = mode;
    _apply();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_modeKey, mode.name);
    } catch (_) {}
  }

  /// Short label for settings and notices.
  String get modeLabel => switch (_mode) {
    PlusChannelCountries.matchVpn => 'Match my VPN',
    PlusChannelCountries.ukUs => 'UK and US',
    PlusChannelCountries.all => 'All countries',
  };

  /// "UK", "US" and so on, for notices.
  static String countryName(String code) => switch (code.toUpperCase()) {
    'GB' => 'UK',
    final other => other,
  };

  void _apply() {
    final code = country.value?.toLowerCase();
    plexIptvCountries = switch (_mode) {
      PlusChannelCountries.all => null,
      PlusChannelCountries.ukUs => const {'gb', 'uk', 'us'},
      PlusChannelCountries.matchVpn => code == null
          ? const {'gb', 'uk', 'us'}
          : {code, if (code == 'gb') 'uk'},
    };
  }

  /// Looks the country up again if it hasn't been checked in the last
  /// [maxAge]. Returns true if it changed.
  Future<bool> checkIfStale({Duration maxAge = const Duration(minutes: 1)}) async {
    if (DateTime.now().difference(_checkedAt) < maxAge) return false;
    final before = country.value;
    await checkNow();
    return country.value != before;
  }

  /// Looks the connection's country up now.
  Future<String?> checkNow() {
    // The VPN button in the top bar shows the same thing.
    unawaited(PlusVpn.instance.refresh(force: true));
    return _checking ??= () async {
      try {
        final r = await _dio.get<String>(
          'https://www.cloudflare.com/cdn-cgi/trace',
        );
        final loc = RegExp(r'^loc=([A-Z]{2})$', multiLine: true)
            .firstMatch(r.data ?? '')
            ?.group(1);
        _checkedAt = DateTime.now();
        if (loc != null && loc != country.value) {
          country.value = loc;
          _apply();
        }
      } catch (e) {
        debugPrint('[PlusCountry] $e');
      } finally {
        _checking = null;
      }
      return country.value;
    }();
  }
}
