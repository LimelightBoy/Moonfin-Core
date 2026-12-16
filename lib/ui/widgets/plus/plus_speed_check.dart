import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';

import '../../../data/services/plus_plex.dart';
import '../../../preference/user_preferences.dart';
import 'lenny_glass.dart';

/// Lenny: times Plex, the internet and TMDB from the TV, and says in plain
/// words which one is slow.
class PlusSpeedCheck {
  PlusSpeedCheck._();

  static bool _local(String host) {
    final h = host.toLowerCase();
    if (h.endsWith('.local') || h == 'localhost') return true;
    // Plex's own addresses carry the IP: 192-168-0-228.abc.plex.direct.
    final ip = h.endsWith('.plex.direct') ? h.split('.').first.replaceAll('-', '.') : h;
    return ip.startsWith('192.168.') ||
        ip.startsWith('10.') ||
        RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(ip);
  }

  static Future<int?> _time(Future<void> Function() job) async {
    final watch = Stopwatch()..start();
    try {
      await job();
      return watch.elapsedMilliseconds;
    } catch (_) {
      return null;
    }
  }

  static Future<void> run(BuildContext context) async {
    final lines = ValueNotifier<List<String>>(['Checking…']);
    final done = ValueNotifier<bool>(false);
    unawaited(
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: LennyGlass.solidTint,
          title: const Text('Speed check'),
          content: SizedBox(
            width: 560,
            child: ValueListenableBuilder<List<String>>(
              valueListenable: lines,
              builder: (_, list, _) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final l in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(l, style: const TextStyle(fontSize: 17, height: 1.35)),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            ValueListenableBuilder<bool>(
              valueListenable: done,
              builder: (_, finished, _) => TextButton(
                autofocus: true,
                style: LennyGlass.button(),
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(finished ? 'Done' : 'Close'),
              ),
            ),
          ],
        ),
      ),
    );

    final out = <String>[];
    void show() => lines.value = [...out, if (!done.value) 'Checking…'];

    final client = plusPlex();
    int? plexMs;
    int? listMs;
    if (client == null) {
      out.add('Plex: not signed in.');
    } else {
      final base = client.baseUrl;
      final host = Uri.tryParse(base)?.host ?? base;
      final local = _local(host);
      out.add(
        local
            ? 'Plex address: on your home network ($host). Good.'
            : 'Plex address: going over the internet ($host). This makes everything from Plex slow.',
      );
      show();
      final dio = Dio(
        BaseOptions(
          baseUrl: base,
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 30),
          headers: {
            'Accept': 'application/json',
            if (client.accessToken != null) 'X-Plex-Token': client.accessToken,
          },
        ),
      );
      plexMs = await _time(() => dio.get<dynamic>('/identity'));
      out.add(plexMs == null ? 'Plex reply: no answer.' : 'Plex reply: ${plexMs}ms${plexMs < 300 ? ' (good)' : plexMs < 1500 ? ' (a bit slow)' : ' (slow)'}.');
      show();
      String? section;
      try {
        final r = await dio.get<dynamic>('/library/sections');
        final dirs = (r.data?['MediaContainer']?['Directory'] as List?) ?? const [];
        for (final d in dirs) {
          if (d is Map && d['type'] == 'movie') {
            section = '${d['key']}';
            break;
          }
        }
      } catch (_) {}
      if (section != null) {
        listMs = await _time(
          () => dio.get<dynamic>(
            '/library/sections/$section/all',
            queryParameters: {'X-Plex-Container-Start': 0, 'X-Plex-Container-Size': 60},
          ),
        );
        out.add(listMs == null ? 'Plex films list: no answer.' : 'Plex films list (60 films): ${listMs}ms${listMs < 1000 ? ' (good)' : listMs < 4000 ? ' (a bit slow)' : ' (slow)'}.');
        show();
      }
    }

    double? mbps;
    final netMs = await _time(() async {
      final r = await Dio().get<List<int>>(
        'https://raw.githubusercontent.com/LimelightBoy/Moonfin-Core/lenny-guide/guide.json.gz',
        options: Options(responseType: ResponseType.bytes, receiveTimeout: const Duration(seconds: 40)),
      );
      final bytes = r.data?.length ?? 0;
      mbps = bytes * 8 / 1e6;
    });
    if (netMs == null || mbps == null) {
      out.add('Internet: no answer.');
    } else {
      final speed = mbps! / (netMs / 1000);
      out.add('Internet: about ${speed.toStringAsFixed(speed < 10 ? 1 : 0)} Mbps${speed > 10 ? ' (good)' : speed > 3 ? ' (a bit slow)' : ' (slow)'}.');
    }
    show();

    final key = GetIt.instance.isRegistered<UserPreferences>()
        ? GetIt.instance<UserPreferences>().get(UserPreferences.tmdbApiKey).trim()
        : '';
    if (key.isNotEmpty) {
      final tmdbMs = await _time(
        () => Dio().get<dynamic>('https://api.themoviedb.org/3/configuration', queryParameters: {'api_key': key}),
      );
      out.add(tmdbMs == null ? 'Film details (TMDB): no answer.' : 'Film details (TMDB): ${tmdbMs}ms${tmdbMs < 800 ? ' (good)' : ' (slow)'}.');
    }

    final plexSlow = plexMs == null || plexMs > 1500 || listMs == null || listMs > 4000;
    out.add(
      plexSlow
          ? 'So: Plex on the NAS is slow to answer. Restarting Plex in DSM Package Center usually fixes it.'
          : 'So: Plex is answering quickly. If pages are still slow, tell Claude what this check showed.',
    );
    done.value = true;
    show();
  }
}
