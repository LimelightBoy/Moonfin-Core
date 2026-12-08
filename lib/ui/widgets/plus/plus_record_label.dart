import 'package:flutter/material.dart';

/// Lenny: the red used for every record button and dot.
const plusRecordRed = Color(0xFFFF3B3B);

/// Lenny: a dialog button's text with a red record dot in front of it.
class PlusRecordLabel extends StatelessWidget {
  const PlusRecordLabel(this.text, {super.key, this.stop = false});

  final String text;

  /// A stop square instead of the dot, for cancelling.
  final bool stop;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        stop ? Icons.stop_rounded : Icons.fiber_manual_record,
        color: plusRecordRed,
        size: 18,
      ),
      const SizedBox(width: 8),
      Flexible(child: Text(text)),
    ],
  );
}
