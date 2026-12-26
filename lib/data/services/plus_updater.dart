import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

/// Lenny: updates Lenny from its own GitHub releases, only when asked. It
/// finds the newest release, downloads Lenny.apk and hands it to Android's
/// installer, which asks before installing. No other app is needed, and the
/// download is deleted the next time Lenny opens.
class PlusUpdater {
  PlusUpdater._();

  static const _channel = MethodChannel('lenny/updater');
  static const _latest =
      'https://api.github.com/repos/LimelightBoy/Moonfin-Core/releases/latest';
  static const _fileName = 'lenny-update.apk';

  static Future<File> _file() async =>
      File('${(await getTemporaryDirectory()).path}/$_fileName');

  /// Deletes a download left from the last update. Call once at start-up.
  static Future<void> tidyUp() async {
    try {
      final f = await _file();
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  /// Lenny: the day this build was made (set by the build), as "26 Dec 2026".
  static const _buildDate = String.fromEnvironment('LENNY_BUILD_DATE');

  static String withBuildDate(String version) {
    final d = DateTime.tryParse(_buildDate);
    if (d == null) return version;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '$version · updated ${d.day} ${months[d.month - 1]} ${d.year}';
  }

  static int? _buildOf(String tag) =>
      int.tryParse(RegExp(r'(\d+)$').firstMatch(tag)?.group(1) ?? '');

  /// Checks, and when there's a newer Lenny offers it, downloads it with a
  /// progress bar and opens Android's installer.
  static Future<void> run(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    void tell(String text) => messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));

    tell('Checking for a new Lenny…');
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 60),
        headers: {'Accept': 'application/vnd.github+json'},
      ),
    );
    Map<String, dynamic>? release;
    try {
      release = (await dio.get<Map<String, dynamic>>(_latest)).data;
    } catch (_) {
      tell("Lenny couldn't reach GitHub. Check the internet and try again.");
      return;
    }
    final tag = '${release?['tag_name'] ?? ''}';
    final latest = _buildOf(tag);
    final info = await PackageInfo.fromPlatform();
    final mine = int.tryParse(info.buildNumber);
    final asset = (release?['assets'] as List? ?? const [])
        .whereType<Map>()
        .where((a) => a['name'] == 'Lenny.apk')
        .firstOrNull;
    final url = asset?['browser_download_url'] as String?;
    if (latest == null || url == null) {
      tell("Lenny couldn't find a release to install.");
      return;
    }
    if (mine != null && latest <= mine) {
      tell("You're up to date: Lenny ${info.version}.");
      return;
    }
    if (!context.mounted) return;
    messenger?.hideCurrentSnackBar();
    final notes = patchNotes('${release?['body'] ?? ''}');
    final go = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (c) => AlertDialog(
        backgroundColor: const Color(0xFF15121C),
        title: Text(
          '${release?['name'] ?? 'Lenny $tag'} is ready',
          style: const TextStyle(color: Colors.white),
        ),
        // Lenny: the patch notes, scrolling if they're long.
        content: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (notes.isNotEmpty) ...[
                const Text(
                  "What's new",
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: _NotesList(notes: notes),
                ),
                const SizedBox(height: 16),
              ],
              Text(
                'You have ${info.version}. Download it and install it now? '
                'Android will ask you to confirm.',
                style: const TextStyle(color: Colors.white70),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Not now')),
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('Update'),
          ),
        ],
      ),
    );
    if (go != true || !context.mounted) return;

    // Android needs a one-off yes before an app can install updates.
    if (await _channel.invokeMethod<bool>('canInstall') != true) {
      if (!context.mounted) return;
      final open = await showDialog<bool>(
        context: context,
        useRootNavigator: true,
        builder: (c) => AlertDialog(
          backgroundColor: const Color(0xFF15121C),
          title: const Text('One-off permission', style: TextStyle(color: Colors.white)),
          content: const Text(
            'Android needs you to allow Lenny to install apps. On the next '
            'screen, turn on "Allow from this source", then press Back and '
            'choose Update again.',
            style: TextStyle(color: Colors.white70),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancel')),
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.of(c).pop(true),
              child: const Text('Open the setting'),
            ),
          ],
        ),
      );
      if (open == true) await _channel.invokeMethod<bool>('openInstallSetting');
      return;
    }
    if (!context.mounted) return;

    final progress = ValueNotifier<double?>(null);
    final cancel = CancelToken();
    final file = await _file();
    var done = false;
    if (!context.mounted) return;
    final dialog = showDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      builder: (c) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && !done) cancel.cancel();
        },
        child: AlertDialog(
          backgroundColor: const Color(0xFF15121C),
          title: const Text('Downloading Lenny', style: TextStyle(color: Colors.white)),
          content: SizedBox(
            width: 420,
            child: ValueListenableBuilder<double?>(
              valueListenable: progress,
              builder: (_, p, _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LinearProgressIndicator(value: p),
                  const SizedBox(height: 12),
                  Text(
                    p == null ? 'Starting…' : '${(p * 100).round()}%',
                    style: const TextStyle(color: Colors.white70),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => cancel.cancel(), child: const Text('Cancel')),
          ],
        ),
      ),
    );
    String? failure;
    try {
      await dio.download(
        url,
        file.path,
        cancelToken: cancel,
        onReceiveProgress: (got, total) {
          if (total > 0) progress.value = got / total;
        },
      );
    } on DioException catch (e) {
      failure = CancelToken.isCancel(e) ? 'Cancelled.' : "The download didn't finish. Try again.";
    } catch (_) {
      failure = "The download didn't finish. Try again.";
    }
    done = true;
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    await dialog;
    progress.dispose();
    if (failure != null) {
      await tidyUp();
      tell(failure);
      return;
    }
    final answer = await _channel.invokeMethod<String>('install', {'path': file.path});
    if (answer != 'started') {
      tell("Android's installer didn't start ($answer).");
    }
  }
}


/// Lenny: the "What's new" lines from a release's notes: everything before
/// the end marker, one change per line, without the channel list check or
/// the commit trailers older releases carried.
List<String> patchNotes(String body) {
  final end = body.indexOf('<!-- lenny-notes-end -->');
  final part = end >= 0 ? body.substring(0, end) : body.split('\n### ').first;
  final lines = <String>[];
  for (var line in part.split('\n')) {
    line = line.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.startsWith('Co-Authored-By') || line.startsWith('Claude-Session')) {
      continue;
    }
    if (line.startsWith('- ')) line = line.substring(2);
    // A change's own explanation stays out: only its first line.
    if (end < 0 && lines.isNotEmpty) break;
    lines.add(line);
  }
  return lines;
}

/// Lenny: a TV remote can scroll this with the arrows.
class _NotesList extends StatelessWidget {
  const _NotesList({required this.notes});
  final List<String> notes;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 300),
      child: Focus(
        canRequestFocus: false,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final n in notes)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('•  ', style: TextStyle(color: Colors.white70)),
                    Expanded(
                      child: Text(n, style: const TextStyle(color: Colors.white70)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
