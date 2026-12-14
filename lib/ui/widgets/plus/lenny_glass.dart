import 'dart:ui';

import 'package:flutter/material.dart';

/// Lenny's one look for tags, prompts and cards that sit over pictures:
/// frosted dark glass, a thin light edge and white text, with white as the
/// "chosen" colour (like a streaming app's white "View Details" button)
/// instead of the theme's purple.
abstract final class LennyGlass {
  static const tint = Color(0x8C000000);
  static const edge = Color(0x2EFFFFFF);
  static const chosen = Colors.white;
  static const onChosen = Colors.black;
  static const idle = Color(0x1FFFFFFF);
  static const text = Colors.white;
  static const softText = Color(0xD9FFFFFF);

  /// A button that turns white with black writing when the remote is on it
  /// (or always, for the main button on a touch screen).
  static ButtonStyle button({bool main = false}) => ButtonStyle(
    backgroundColor: WidgetStateProperty.resolveWith(
      (s) => s.contains(WidgetState.focused) ||
              s.contains(WidgetState.hovered) ||
              (main && !s.contains(WidgetState.disabled))
          ? chosen
          : idle,
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (s) => s.contains(WidgetState.focused) ||
              s.contains(WidgetState.hovered) ||
              main
          ? onChosen
          : text,
    ),
    overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    side: const WidgetStatePropertyAll(BorderSide(color: edge)),
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 18, vertical: 12),
    ),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    textStyle: const WidgetStatePropertyAll(
      TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
    ),
  );
}

/// Frosted dark glass behind [child], rounded by [radius].
class LennyGlassBox extends StatelessWidget {
  const LennyGlassBox({
    super.key,
    required this.child,
    this.radius = 12,
    this.padding = EdgeInsets.zero,
    this.blur = 14,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final double blur;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: r,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: LennyGlass.tint,
            borderRadius: r,
            border: Border.all(color: LennyGlass.edge, width: 1),
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// A small frosted tag, like "Airs in 3 Days" on a card.
class LennyGlassTag extends StatelessWidget {
  const LennyGlassTag({super.key, required this.text, this.fontSize = 12});

  final String text;
  final double fontSize;

  @override
  Widget build(BuildContext context) => LennyGlassBox(
    radius: 10,
    blur: 10,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    child: Text(
      text,
      style: TextStyle(
        color: LennyGlass.text,
        fontSize: fontSize,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.2,
        shadows: const [Shadow(color: Colors.black54, blurRadius: 4)],
      ),
    ),
  );
}
