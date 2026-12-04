import 'package:flutter/material.dart';


/// Lenny: the studio and network logos on a details screen, drawn in their
/// own colours on a light plate.
class PlusStudioLogos extends StatelessWidget {
  const PlusStudioLogos({super.key, required this.urls, this.height = 18});

  final List<String> urls;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, url) in urls.indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          // Lenny: in their own colours, on a soft light plate so dark
          // logos still show against a dark backdrop.
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: height * 0.4,
              vertical: height * 0.22,
            ),
            decoration: BoxDecoration(
              color: const Color(0xEBFFFFFF),
              borderRadius: BorderRadius.circular(height * 0.35),
            ),
            child: Image.network(
              url,
              height: height,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        ],
      ],
    );
  }
}
