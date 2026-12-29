import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../ui/navigation/app_router.dart';
import '../../util/app_exit.dart';
import 'plus_backup.dart';
import 'plus_phone_keyboard.dart';

/// Lenny: copies every Lenny setting, keys and NAS details included, from a
/// device that has them (the TV) to a new one on the same Wi-Fi. The device
/// that has them asks before it hands anything over. After that the two keep
/// in step through the NAS copy.
class PlusDeviceCopy {
  PlusDeviceCopy._();

  static const _declinedKey = 'lenny_copy_declined';
  static const _helloPath = '/lenny-copy/hello';
  static const _getPath = '/lenny-copy/get';

  static String? _name;

  static Future<String> deviceName() async {
    if (_name != null) return _name!;
    try {
      if (!kIsWeb && Platform.isAndroid) {
        final a = await DeviceInfoPlugin().androidInfo;
        final brand = a.manufacturer.trim();
        final model = a.model.trim();
        _name = model.toLowerCase().startsWith(brand.toLowerCase()) || brand.isEmpty
            ? model
            : '$brand $model';
      }
    } catch (_) {}
    return _name ??= 'another device';
  }

  // ---- The device that has the settings -----------------------------------

  static bool _asking = false;

  /// Handles the copy requests on Lenny's local server. Returns false for any
  /// other address.
  static Future<bool> serve(HttpRequest request) async {
    final path = request.uri.path;
    if (path != _helloPath && path != _getPath) return false;
    final response = request.response;
    response.headers.contentType = ContentType.json;
    if (path == _helloPath) {
      final ready = !(await PlusBackup.looksWiped());
      response.write(jsonEncode({
        'app': 'Lenny',
        'name': await deviceName(),
        'ready': ready,
      }));
      return true;
    }
    final from = (request.uri.queryParameters['from'] ?? 'another device').trim();
    final who = from.length > 40 ? from.substring(0, 40) : from;
    if (_asking || await PlusBackup.looksWiped()) {
      response.statusCode = HttpStatus.conflict;
      return true;
    }
    _asking = true;
    try {
      final ok = await _ask(who);
      if (!ok) {
        response.statusCode = HttpStatus.forbidden;
        return true;
      }
      final p = await SharedPreferences.getInstance();
      final values = PlusBackup.snapshot(p);
      final nas = p.getString('plus_nas');
      response.write(jsonEncode({
        'values': {
          ...values,
          if (nas != null && nas.isNotEmpty) 'plus_nas': {'t': 's', 'v': nas},
        },
      }));
      return true;
    } finally {
      _asking = false;
    }
  }

  static Future<bool> _ask(String who) async {
    final context = appRouter.routerDelegate.navigatorKey.currentContext;
    if (context == null || !context.mounted) return false;
    BuildContext? open;
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Builder(builder: (c) {
          open = c;
          return const Text('Copy your Lenny settings?');
        }),
        content: Text(
          '$who wants a copy of all your Lenny settings, including your keys '
          'and NAS details.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text("Don't allow"),
          ),
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Allow'),
          ),
        ],
      ),
    ).timeout(const Duration(seconds: 60), onTimeout: () {
      final c = open;
      if (c != null && c.mounted) Navigator.of(c).pop(false);
      return false;
    });
    return answer == true;
  }

  // ---- The new device ------------------------------------------------------

  /// Lenny devices with settings on this Wi-Fi.
  static Future<List<({String ip, String name})>> find() async {
    final prefixes = <String>{};
    String? own;
    try {
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in i.addresses) {
          final b = a.rawAddress;
          final private = b[0] == 10 ||
              (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
              (b[0] == 192 && b[1] == 168);
          if (!private) continue;
          own = a.address;
          prefixes.add('${b[0]}.${b[1]}.${b[2]}');
        }
      }
    } catch (_) {}
    final found = <({String ip, String name})>[];
    final client = HttpClient()..connectionTimeout = const Duration(milliseconds: 600);
    try {
      for (final prefix in prefixes) {
        final hosts = [for (var n = 1; n < 255; n++) '$prefix.$n']..remove(own);
        for (var i = 0; i < hosts.length; i += 64) {
          await Future.wait([
            for (final host in hosts.skip(i).take(64))
              _hello(client, host).then((name) {
                if (name != null) found.add((ip: host, name: name));
              }),
          ]);
        }
      }
    } finally {
      client.close(force: true);
    }
    return found;
  }

  static Future<String?> _hello(HttpClient client, String host) async {
    try {
      final req = await client
          .getUrl(Uri.parse('http://$host:${PlusPhoneKeyboard.port}$_helloPath'))
          .timeout(const Duration(milliseconds: 800));
      final res = await req.close().timeout(const Duration(seconds: 2));
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 2));
      final j = jsonDecode(body) as Map<String, dynamic>;
      if (j['app'] != 'Lenny' || j['ready'] != true) return null;
      return (j['name'] as String?) ?? host;
    } catch (_) {
      return null;
    }
  }

  /// Asks [ip] for its settings (it shows Allow on its screen) and writes
  /// them in. Returns how many were copied, or throws with what went wrong.
  static Future<int> copyFrom(String ip) async {
    final client = HttpClient();
    try {
      final me = Uri.encodeQueryComponent(await deviceName());
      final req = await client
          .getUrl(Uri.parse('http://$ip:${PlusPhoneKeyboard.port}$_getPath?from=$me'))
          .timeout(const Duration(seconds: 5));
      final res = await req.close().timeout(const Duration(seconds: 75));
      if (res.statusCode == HttpStatus.forbidden) {
        throw StateError('Not allowed on the other device.');
      }
      if (res.statusCode != 200) throw StateError("The other device couldn't share its settings.");
      final body = await res.transform(utf8.decoder).join();
      final values = ((jsonDecode(body) as Map)['values'] as Map).cast<String, dynamic>();
      return PlusBackup.apply(values, alsoAllow: const {'plus_nas'});
    } on TimeoutException {
      throw StateError('No answer from the other device.');
    } finally {
      client.close(force: true);
    }
  }

  /// On a new device's first start: offers to copy from a device on the
  /// Wi-Fi, once (it can be done later from Settings).
  static Future<void> offer() async {
    final p = await SharedPreferences.getInstance();
    if (p.getBool(_declinedKey) == true) return;
    final devices = await find();
    if (devices.isEmpty) return;
    final context = appRouter.routerDelegate.navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    final d = devices.first;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Copy your Lenny settings?'),
        content: Text(
          'Lenny found ${d.name} on your Wi-Fi. Copy all its Lenny settings, '
          'keys included, to this device? You press Allow on ${d.name} to '
          'finish.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Not now'),
          ),
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Copy'),
          ),
        ],
      ),
    );
    if (yes != true) {
      await p.setBool(_declinedKey, true);
      return;
    }
    final c = appRouter.routerDelegate.navigatorKey.currentContext;
    if (c == null || !c.mounted) return;
    await run(c, d);
  }

  /// Copies from [d], with a note while it waits and what happened after.
  static Future<void> run(BuildContext context, ({String ip, String name}) d) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text('Press Allow on ${d.name}…'),
        duration: const Duration(seconds: 60),
      ),
    );
    try {
      final count = await copyFrom(d.ip);
      messenger.hideCurrentSnackBar();
      if (!context.mounted) return;
      final restart = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Settings copied'),
          content: Text(
            'Copied $count settings from ${d.name}. Close and reopen Lenny to '
            'use them all. From now on, changes on either device reach the '
            'other within a few minutes.',
          ),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Close Lenny'),
            ),
          ],
        ),
      );
      if (restart == true) await AppExit.closeApp();
    } catch (e) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(content: Text('$e'.replaceFirst('Bad state: ', ''))),
      );
    }
  }
}
