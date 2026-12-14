import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';

import '../../../preference/user_preferences.dart';

/// Lenny's one look for tags, prompts and cards that sit over pictures:
/// frosted dark glass, a thin light edge and white text, with white as the
/// "chosen" colour (like a streaming app's white "View Details" button)
/// instead of the theme's purple.
abstract final class LennyGlass {
  static const tint = Color(0x8C000000);
  // The same glass without the blur behind it: a little darker, so text on
  // it reads as well.
  static const solidTint = Color(0xA6101216);
  static const edge = Color(0x2EFFFFFF);
  static const chosen = Colors.white;
  static const onChosen = Colors.black;
  static const idle = Color(0x1FFFFFFF);
  static const text = Colors.white;
  static const softText = Color(0xD9FFFFFF);

  /// A see-through panel with no live blur behind it, for prompts over a
  /// playing video (Skip, Up next): the same look as the tags, and nothing
  /// for the TV to redraw every frame. Takes the same settings as the old
  /// frosted panel so it drops straight in.
  static Widget panel({
    BuildContext? context,
    required double cornerRadius,
    double blur = 0,
    required Color fallbackColor,
    Color? tint,
    required Widget child,
  }) {
    final colour = tint ?? fallbackColor;
    return ClipRRect(
      borderRadius: BorderRadius.circular(cornerRadius),
      child: DecoratedBox(
        decoration: BoxDecoration(color: colour == LennyGlass.tint ? solidTint : colour),
        child: child,
      ),
    );
  }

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
///
/// Real frosting (blurring what's behind) costs a lot on a TV's graphics
/// chip, so it's only used for the odd big card, never for the many small
/// tags on scrolling rows, and not at all in Snappy mode. Without it the
/// glass is a slightly deeper see-through dark, which looks the same at a
/// glance.
class LennyGlassBox extends StatelessWidget {
  const LennyGlassBox({
    super.key,
    required this.child,
    this.radius = 12,
    this.padding = EdgeInsets.zero,
    this.blur = 14,
    this.frosted = true,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final double blur;
  final bool frosted;

  static bool get _snappy => GetIt.instance.isRegistered<UserPreferences>() &&
      GetIt.instance<UserPreferences>().get(UserPreferences.plusSnappy);

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    final blurNow = frosted && blur > 0 && !_snappy;
    final box = DecoratedBox(
      decoration: BoxDecoration(
        color: blurNow ? LennyGlass.tint : LennyGlass.solidTint,
        borderRadius: r,
        border: Border.all(color: LennyGlass.edge, width: 1),
      ),
      child: Padding(padding: padding, child: child),
    );
    if (!blurNow) return box;
    return ClipRRect(
      borderRadius: r,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: box,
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
    frosted: false,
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
