import 'package:flutter/material.dart';


/// Lenny: the studio and network logos on a details screen, drawn in white
/// so dark logos still show on the dark backdrop.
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
          ColorFiltered(
            colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn),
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
