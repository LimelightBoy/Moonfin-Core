import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../data/services/plus_recorder.dart';
import '../../navigation/app_router.dart';
import '../../navigation/destinations.dart';
import '../../screens/plus/plus_web_screen.dart';

/// Lenny: when a reminder comes due, a pop-up with Watch now, over whatever
/// is on screen. The reminder is also spoken and sent to the phone.
void plusListenForReminders() {
  PlusRecorder.instance.due.stream.listen((r) {
    final context = appRouter.routerDelegate.navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    unawaited(
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(r.title),
          content: Text(
            r.leadMinutes <= 0
                ? 'Starting now on ${r.channelName}.'
                : 'Starts in ${r.leadMinutes} minute${r.leadMinutes == 1 ? '' : 's'} on ${r.channelName}.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Not now'),
            ),
            FilledButton(
              autofocus: true,
              onPressed: () {
                Navigator.of(dialogContext).pop();
                final web = r.webUrl;
                if (web != null) {
                  // A channel saved from a website plays in Lenny's browser.
                  unawaited(PlusWebScreen.open(context, url: web, title: r.channelName, liveChannel: true));
                  return;
                }
                appRouter.push(Destinations.liveTvChannel(r.channelId));
              },
              child: const Text('Watch now'),
            ),
          ],
        ),
      ),
    );
  });
}
