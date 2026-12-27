import 'package:flutter/material.dart';

import '../viewmodels/search_view_model.dart';
import 'plus_streaming.dart';

/// Lenny: where a live programme can be watched from its start: the
/// broadcaster's own player (BBC iPlayer, ITVX, Channel 4, My5 let you
/// restart a live programme or watch it soon after), then your streaming
/// services if they have it under the same title. Always opened on the
/// website in Lenny's browser.
class PlusStartElsewhere {
  PlusStartElsewhere._();

  static final _kept = <String, (DateTime, Future<List<PlusStreamingService>>)>{};
  static final _known = <String, List<PlusStreamingService>>{};

  /// What [find] has already worked out, without waiting; null if it
  /// hasn't yet (it starts looking).
  static List<PlusStreamingService>? known(String channel, String title) {
    final key = '$channel|$title';
    final k = _known[key];
    if (k == null) find(channel, title);
    return k;
  }

  /// The broadcaster's player for a channel, if it has one.
  static String? ownPlayer(String channel) {
    final c = channel.toLowerCase().replaceFirst(RegExp(r'^[^a-z0-9]+'), '');
    if (c.startsWith('bbc') || c.contains('cbbc') || c.contains('cbeebies')) return 'BBC iPlayer';
    if (c.startsWith('itv')) return 'ITVX';
    if (RegExp(r'^(channel 4|e4|more4|film4|4seven)').hasMatch(c)) return 'Channel 4';
    if (RegExp(r'^(channel 5|5 ?usa|5 ?star|5 ?action|5 ?select|my5)').hasMatch(c)) return 'Channel 5';
    return null;
  }

  static Future<List<PlusStreamingService>> find(String channel, String title) {
    final key = '$channel|$title';
    final now = DateTime.now();
    _kept.removeWhere((_, v) => now.difference(v.$1) > const Duration(minutes: 30));
    final hit = _kept[key];
    if (hit != null) return hit.$2;
    final f = _find(channel, title).then((v) => _known[key] = v);
    _kept[key] = (now, f);
    return f;
  }

  static Future<List<PlusStreamingService>> _find(String channel, String title) async {
    final out = <PlusStreamingService>[];
    final own = ownPlayer(channel);
    if (own != null) {
      final s = plusStreamingServiceNamed(own);
      if (s != null) out.add(s);
    }
    if (title.trim().isEmpty) return out;
    try {
      String norm(String t) => t.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      final want = norm(title);
      final found = await SearchViewModel.lennyServiceSearch(title)
          .timeout(const Duration(seconds: 8));
      for (final it in found) {
        if (norm('${it.rawData['Name'] ?? ''}') != want) continue;
        final s = plusStreamingServiceNamed('${it.rawData['PlusStreamingService'] ?? ''}');
        if (s != null && !out.contains(s) && plusMyServiceNames.contains(s.name)) out.add(s);
        if (out.length >= 3) break;
      }
    } catch (_) {}
    return out;
  }

  /// Asks where to watch [title] from the start, then opens it there in
  /// Lenny's browser. [withLive] adds "Watch live" for the guide's Watch.
  /// Returns false when the person chose to watch live (or there was
  /// nowhere else), true when it opened elsewhere or was cancelled.
  static Future<bool> choose(
    BuildContext context,
    List<PlusStreamingService> places,
    String title, {
    bool withLive = false,
  }) async {
    if (places.isEmpty) return false;
    if (places.length == 1 && !withLive) {
      await openPlusStreamingApp(places.first, title, browser: true);
      return true;
    }
    final pick = await showDialog<Object>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(withLive ? title : 'Watch $title from the start'),
        content: Text(
          withLive
              ? 'This is on catch-up too, so you can watch it from the start.'
              : 'Watch it from the beginning here:',
        ),
        actions: [
          if (withLive)
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.of(c).pop('live'),
              child: const Text('Watch live'),
            )
          else
            TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Not now')),
          for (final (i, s) in places.indexed)
            FilledButton(
              autofocus: !withLive && i == 0,
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2F7DF6)),
              onPressed: () => Navigator.of(c).pop(s),
              child: Text('From the start on ${s.name}'),
            ),
        ],
      ),
    );
    if (pick == 'live') return false;
    if (pick is PlusStreamingService) {
      await openPlusStreamingApp(pick, title, browser: true);
    }
    return true;
  }
}
