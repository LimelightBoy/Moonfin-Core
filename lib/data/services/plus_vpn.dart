import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A country code (`GB`, or `UK` for Britain) as its flag emoji, or an empty
/// string when it isn't two letters.
String plusFlag(String? code) {
  if (code == null) return '';
  var c = code.trim().toUpperCase();
  if (c == 'UK') c = 'GB';
  if (!RegExp(r'^[A-Z]{2}$').hasMatch(c)) return '';
  return String.fromCharCodes([
    for (final unit in c.codeUnits) 0x1F1E6 + unit - 0x41,
  ]);
}

/// Where this device's internet connection appears to be, and whether a VPN
/// carries it.
class PlusConnection {
  const PlusConnection({this.countryCode, this.country, this.vpn});

  final String? countryCode;
  final String? country;

  /// Null when the device can't say, as off Android.
  final bool? vpn;

  String get flag => plusFlag(countryCode);
}

/// Moonfin Plus: what country the connection shows up in, so a VPN's server
/// is visible, and a way into ExpressVPN to change it.
class PlusVpn {
  PlusVpn._();

  static final instance = PlusVpn._();

  static const _platform = MethodChannel('org.moonfin.androidtv/platform');

  /// ExpressVPN's Android, Android TV and Fire TV app.
  static const expressVpnPackages = ['com.expressvpn.vpn'];

  final ValueNotifier<PlusConnection?> connection = ValueNotifier(null);
  DateTime? _checkedAt;
  Future<void>? _checking;

  /// Looks again, at most once a minute unless [force] is set.
  Future<void> refresh({bool force = false}) {
    final at = _checkedAt;
    if (!force &&
        at != null &&
        DateTime.now().difference(at) < const Duration(minutes: 1)) {
      return Future.value();
    }
    return _checking ??= _check().whenComplete(() => _checking = null);
  }

  Future<void> _check() async {
    _checkedAt = DateTime.now();
    bool? vpn;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        vpn = await _platform.invokeMethod<bool>('isVpnActive');
      } catch (_) {}
    }
    try {
      final response = await Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 6),
        ),
      ).get<Map<String, dynamic>>('https://ipwho.is/');
      final data = response.data ?? const {};
      connection.value = PlusConnection(
        countryCode: data['country_code'] as String?,
        country: data['country'] as String?,
        vpn: vpn,
      );
    } catch (e) {
      debugPrint('[PlusVpn] $e');
      connection.value = PlusConnection(vpn: vpn);
    }
  }

  /// Opens ExpressVPN to change server. False when it isn't installed.
  Future<bool> openExpressVpn() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    try {
      final result = await _platform.invokeMethod<String>('openStreamingApp', {
        'packages': expressVpnPackages,
        'uris': const <String>[],
      });
      // The country changes once the new server connects.
      Future<void>.delayed(
        const Duration(seconds: 20),
        () => refresh(force: true),
      );
      return result != null && result != 'missing';
    } catch (_) {
      return false;
    }
  }
}
