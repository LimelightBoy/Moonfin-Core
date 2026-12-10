import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Lenny: generic artwork for a genre tile, drawn by the app instead of a
/// picture from the library, so each genre always looks the same: its own
/// colours, a large symbol and a faint pattern of the same symbol.
class PlusGenreArt extends StatelessWidget {
  const PlusGenreArt({super.key, required this.genre});

  final String genre;

  static const _styles = <String, (IconData, Color, Color)>{
    'action': (Icons.local_fire_department_rounded, Color(0xFFB3261E), Color(0xFF2B0A0A)),
    'adventure': (Icons.explore_rounded, Color(0xFF2E7D5B), Color(0xFF0B2219)),
    'animation': (Icons.animation_rounded, Color(0xFFF29E38), Color(0xFF4A1E5E)),
    'anime': (Icons.auto_awesome_rounded, Color(0xFFE5488F), Color(0xFF221046)),
    'biography': (Icons.person_search_rounded, Color(0xFF9C7B52), Color(0xFF22190F)),
    'comedy': (Icons.theater_comedy_rounded, Color(0xFFF2C230), Color(0xFF6A2C0A)),
    'crime': (Icons.local_police_rounded, Color(0xFF4A5A73), Color(0xFF0C0F16)),
    'documentary': (Icons.videocam_rounded, Color(0xFF3F8FB0), Color(0xFF0A1D27)),
    'drama': (Icons.masks_rounded, Color(0xFF7A3FA0), Color(0xFF1A0B24)),
    'family': (Icons.family_restroom_rounded, Color(0xFF4DB6AC), Color(0xFF0F3A55)),
    'fantasy': (Icons.castle_rounded, Color(0xFF8E5BD6), Color(0xFF14123A)),
    'history': (Icons.account_balance_rounded, Color(0xFFB58A45), Color(0xFF2A1A08)),
    'horror': (Icons.visibility_rounded, Color(0xFF6E0F12), Color(0xFF050505)),
    'music': (Icons.music_note_rounded, Color(0xFFE0417A), Color(0xFF1B0B2E)),
    'musical': (Icons.queue_music_rounded, Color(0xFFE0417A), Color(0xFF2A0B3E)),
    'mystery': (Icons.search_rounded, Color(0xFF3E4F8A), Color(0xFF080B1C)),
    'romance': (Icons.favorite_rounded, Color(0xFFE35D7A), Color(0xFF3A0A1C)),
    'science fiction': (Icons.rocket_launch_rounded, Color(0xFF2F9BD6), Color(0xFF06102A)),
    'sci-fi': (Icons.rocket_launch_rounded, Color(0xFF2F9BD6), Color(0xFF06102A)),
    'sci-fi & fantasy': (Icons.rocket_launch_rounded, Color(0xFF5B7BE0), Color(0xFF0E0B2E)),
    'thriller': (Icons.bolt_rounded, Color(0xFF5E6B2E), Color(0xFF0B0D05)),
    'suspense': (Icons.hourglass_bottom_rounded, Color(0xFF55606E), Color(0xFF0B0D10)),
    'war': (Icons.military_tech_rounded, Color(0xFF6B6B3A), Color(0xFF15150A)),
    'war & politics': (Icons.military_tech_rounded, Color(0xFF6B6B3A), Color(0xFF15150A)),
    'western': (Icons.landscape_rounded, Color(0xFFC9762E), Color(0xFF341A08)),
    'sport': (Icons.sports_soccer_rounded, Color(0xFF3FA34D), Color(0xFF0A2410)),
    'sports': (Icons.sports_soccer_rounded, Color(0xFF3FA34D), Color(0xFF0A2410)),
    'kids': (Icons.child_care_rounded, Color(0xFF42A5F5), Color(0xFF7E3FB0)),
    'children': (Icons.child_care_rounded, Color(0xFF42A5F5), Color(0xFF7E3FB0)),
    'reality': (Icons.live_tv_rounded, Color(0xFFEF6C3A), Color(0xFF2A0F06)),
    'reality-tv': (Icons.live_tv_rounded, Color(0xFFEF6C3A), Color(0xFF2A0F06)),
    'talk': (Icons.mic_rounded, Color(0xFF8D6E63), Color(0xFF1B1210)),
    'talk show': (Icons.mic_rounded, Color(0xFF8D6E63), Color(0xFF1B1210)),
    'news': (Icons.newspaper_rounded, Color(0xFF607D8B), Color(0xFF0E1418)),
    'game show': (Icons.emoji_events_rounded, Color(0xFFF2B630), Color(0xFF3A1A06)),
    'soap': (Icons.local_florist_rounded, Color(0xFFD48FB8), Color(0xFF2A1022)),
    'short': (Icons.timer_rounded, Color(0xFF26A69A), Color(0xFF07211F)),
    'film-noir': (Icons.nightlight_rounded, Color(0xFF8A8A8A), Color(0xFF050505)),
    'holiday': (Icons.celebration_rounded, Color(0xFFD32F2F), Color(0xFF0D3B1E)),
    'christmas': (Icons.ac_unit_rounded, Color(0xFFD32F2F), Color(0xFF0D3B1E)),
    'martial arts': (Icons.sports_martial_arts_rounded, Color(0xFFC62828), Color(0xFF1A0505)),
    'disaster': (Icons.tsunami_rounded, Color(0xFF1E88E5), Color(0xFF041322)),
    'superhero': (Icons.shield_rounded, Color(0xFF1565C0), Color(0xFF3A0A0A)),
    'tv movie': (Icons.tv_rounded, Color(0xFF5C6BC0), Color(0xFF0E1030)),
    'mini-series': (Icons.view_carousel_rounded, Color(0xFF5C6BC0), Color(0xFF0E1030)),
  };

  static (IconData, Color, Color) styleFor(String genre) {
    final key = genre.trim().toLowerCase();
    final found = _styles[key];
    if (found != null) return found;
    for (final e in _styles.entries) {
      if (key.contains(e.key)) return e.value;
    }
    // Anything else gets steady colours of its own from its name.
    final hue = (key.codeUnits.fold<int>(7, (a, c) => a * 31 + c) % 360).toDouble();
    return (
      Icons.movie_filter_rounded,
      HSLColor.fromAHSL(1, hue, 0.55, 0.45).toColor(),
      HSLColor.fromAHSL(1, (hue + 40) % 360, 0.5, 0.1).toColor(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (icon, light, dark) = styleFor(genre);
    return LayoutBuilder(
      builder: (context, box) {
        final h = box.maxHeight.isFinite ? box.maxHeight : 160.0;
        final w = box.maxWidth.isFinite ? box.maxWidth : h * 16 / 9;
        return Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: [light, Color.lerp(light, dark, 0.55)!, dark],
                  stops: const [0, 0.5, 1],
                ),
              ),
            ),
            // A soft glow behind the symbol.
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0.55, -0.3),
                  radius: 0.8,
                  colors: [Colors.white.withValues(alpha: 0.22), Colors.transparent],
                ),
              ),
            ),
            // A faint pattern of the same symbol.
            ClipRect(
              child: CustomPaint(
                painter: _Pattern(icon, Colors.white.withValues(alpha: 0.06), h * 0.22),
                size: Size(w, h),
              ),
            ),
            Positioned(
              right: -h * 0.12,
              top: -h * 0.05,
              child: Transform.rotate(
                angle: -0.18,
                child: Icon(
                  icon,
                  size: h * 0.95,
                  color: Colors.white.withValues(alpha: 0.85),
                  shadows: [
                    Shadow(
                      color: Colors.black.withValues(alpha: 0.45),
                      blurRadius: h * 0.08,
                      offset: Offset(0, h * 0.03),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Pattern extends CustomPainter {
  _Pattern(this.icon, this.color, this.cell);

  final IconData icon;
  final Color color;
  final double cell;

  @override
  void paint(Canvas canvas, Size size) {
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontSize: cell * 0.6,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final step = math.max(cell, 12.0);
    var row = 0;
    for (var y = -step / 2; y < size.height + step; y += step, row++) {
      final shift = row.isOdd ? step / 2 : 0.0;
      for (var x = -step + shift; x < size.width + step; x += step) {
        tp.paint(canvas, Offset(x, y));
      }
    }
  }

  @override
  bool shouldRepaint(_Pattern old) =>
      old.icon != icon || old.color != color || old.cell != cell;
}
