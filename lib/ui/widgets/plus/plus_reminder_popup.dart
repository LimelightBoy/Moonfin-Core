import 'dart:async';

import 'package:flutter/material.dart';

import '../../../data/services/plus_companion.dart';
import '../../../data/services/plus_recorder.dart';
import 'plus_live_window.dart';
import '../../navigation/app_router.dart';
import '../../navigation/destinations.dart';
import '../../screens/plus/plus_web_screen.dart';

/// Lenny: when a reminder comes due, a pop-up over whatever is on screen.
/// When the programme starts, Lenny switches to its channel by itself after
/// a short countdown, unless Not now (or Back) is pressed.
void plusListenForReminders() {
  PlusRecorder.instance.due.stream.listen((r) {
    _show(r);
    // An early reminder: switch over when the programme actually starts,
    // unless Don't switch was pressed.
    final wait = r.start.difference(DateTime.now());
    if (wait > const Duration(seconds: 2)) {
      Timer(wait, () {
        if (_skipped.remove(r.id)) return;
        _show(r);
      });
    }
  });
}

/// Reminders whose automatic switch was turned down.
final Set<String> _skipped = {};

/// Lenny: whether the reminder's channel is already on, full screen or in
/// the small window, so its pop-up isn't needed.
bool _alreadyOn(PlusReminder r) {
  try {
    final live = PlusCompanion.liveNow?.call();
    if (live != null && live.id == r.channelId) return true;
  } catch (_) {}
  final web = r.webUrl;
  if (web != null && (PlusWebScreen.liveUrl == web || PlusLiveWindow.instance.webUrl == web)) {
    return true;
  }
  final win = PlusLiveWindow.instance;
  if (win.showing && win.webUrl == null &&
      (win.title ?? '').trim().toLowerCase() == r.channelName.trim().toLowerCase()) {
    return true;
  }
  return false;
}

void _show(PlusReminder r) {
  if (_alreadyOn(r)) return;
  final context = appRouter.routerDelegate.navigatorKey.currentContext;
  if (context == null || !context.mounted) return;
  unawaited(
    showDialog<void>(
      context: context,
      builder: (_) => _ReminderDialog(reminder: r),
    ),
  );
}

void _watch(PlusReminder r) {
  final context = appRouter.routerDelegate.navigatorKey.currentContext;
  if (context == null || !context.mounted) return;
  final web = r.webUrl;
  if (web != null) {
    // A channel saved from a website plays in Lenny's browser.
    unawaited(PlusWebScreen.open(context, url: web, title: r.channelName, liveChannel: true));
    return;
  }
  appRouter.push(Destinations.liveTvChannel(r.channelId));
}

class _ReminderDialog extends StatefulWidget {
  const _ReminderDialog({required this.reminder});
  final PlusReminder reminder;

  @override
  State<_ReminderDialog> createState() => _ReminderDialogState();
}

class _ReminderDialogState extends State<_ReminderDialog> {
  static const _countdownFrom = 10;
  Timer? _tick;
  int? _left;

  PlusReminder get r => widget.reminder;

  @override
  void initState() {
    super.initState();
    if (!_early) _left = _countdownFrom;
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  /// Whether this pop-up is the early one, shown before the start.
  late final bool _early = r.start.difference(DateTime.now()) > const Duration(seconds: 2);
  int _shown = 0;

  void _onTick() {
    if (!mounted) return;
    if (_early) {
      // The early pop-up closes itself after half a minute; the switch
      // still happens at the start.
      if (++_shown >= 30) {
        _tick?.cancel();
        Navigator.of(context).pop();
      } else {
        setState(() {});
      }
      return;
    }
    final left = (_left ?? _countdownFrom) - 1;
    if (left <= 0) {
      _tick?.cancel();
      Navigator.of(context).pop();
      _watch(r);
      return;
    }
    setState(() => _left = left);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = (r.start.difference(DateTime.now()).inSeconds / 60).ceil();
    final left = _left ?? _countdownFrom;
    final text = _early
        ? 'Starts in $m minute${m == 1 ? '' : 's'} on ${r.channelName}. '
              'Lenny will switch over when it starts.'
        : 'Starting now on ${r.channelName}. '
              'Switching in $left second${left == 1 ? '' : 's'}.';
    return AlertDialog(
      title: Text(r.title),
      content: Text(text),
      actions: [
        TextButton(
          onPressed: () {
            if (_early) _skipped.add(r.id);
            Navigator.of(context).pop();
          },
          child: Text(_early ? "Don't switch" : 'Not now'),
        ),
        FilledButton(
          autofocus: true,
          onPressed: () {
            if (_early) _skipped.add(r.id);
            Navigator.of(context).pop();
            _watch(r);
          },
          child: const Text('Watch now'),
        ),
      ],
    );
  }
}
