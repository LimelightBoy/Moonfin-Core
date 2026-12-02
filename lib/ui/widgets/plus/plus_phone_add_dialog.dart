import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../data/services/plus_phone_keyboard.dart';

/// Lenny: a QR code for adding a playlist or website from a phone. Closes
/// with what was sent, or null if the viewer backs out.
class PlusPhoneAddDialog extends StatefulWidget {
  const PlusPhoneAddDialog({super.key, required this.kind});

  /// `playlist` or `website`.
  final String kind;

  static Future<Map<String, String>?> show(BuildContext context, String kind) async {
    await PlusPhoneKeyboard.instance.start();
    if (!context.mounted) return null;
    return showDialog<Map<String, String>>(
      context: context,
      builder: (_) => PlusPhoneAddDialog(kind: kind),
    );
  }

  @override
  State<PlusPhoneAddDialog> createState() => _PlusPhoneAddDialogState();
}

class _PlusPhoneAddDialogState extends State<PlusPhoneAddDialog> {
  StreamSubscription<Map<String, String>>? _sub;

  @override
  void initState() {
    super.initState();
    unawaited(PlusPhoneKeyboard.instance.refreshAddress());
    _sub = PlusPhoneKeyboard.instance.added.stream.listen((added) {
      if (added['kind'] == widget.kind && mounted) {
        Navigator.of(context).pop(added);
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final what = widget.kind == 'website' ? 'a website' : 'a playlist';
    final tmdb = widget.kind == 'tmdb';
    return AlertDialog(
      title: Text(tmdb ? 'Enter your TMDB key from your phone' : 'Add $what from your phone'),
      content: ValueListenableBuilder<String?>(
        valueListenable: PlusPhoneKeyboard.instance.url,
        builder: (context, _, _) {
          final link = PlusPhoneKeyboard.instance.addUrl(widget.kind);
          if (link == null) {
            return const Text(
              "Lenny can't find its address on your home network. Check the "
              'TV is on Wi-Fi or Ethernet and try again.',
            );
          }
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                color: Colors.white,
                padding: const EdgeInsets.all(8),
                child: QrImageView(data: link, size: 180),
              ),
              const SizedBox(width: 20),
              Flexible(
                child: Text(
                  tmdb
                      ? 'Scan this with your phone, paste your TMDB API key '
                            'there and press Save key. Your phone needs to be '
                            'on the same Wi-Fi.\n\n$link'
                      : 'Scan this with your phone, paste the link there and press '
                            'Add to Lenny. Your phone needs to be on the same Wi-Fi.\n\n$link',
                ),
              ),
            ],
          );
        },
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
