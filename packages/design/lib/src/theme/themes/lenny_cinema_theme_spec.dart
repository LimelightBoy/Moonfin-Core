import 'package:flutter/material.dart';

import '../theme_spec.dart';

/// Lenny Cinema: near-black and flat, with Lenny's orange for focus and
/// progress, in the style of the big streaming apps.
const lennyCinemaThemeSpec = ThemeSpec(
  id: 'lenny_cinema',
  displayName: 'Lenny Cinema',
  description: 'Dark and flat, with orange highlights. Light on the TV.',
  colors: ThemeColorTokens(
    background: Color(0xFF0C0C10),
    onBackground: Color(0xFFFFFFFF),
    surface: Color(0xFF16161D),
    onSurface: Color(0xFFFFFFFF),
    surfaceVariant: Color(0xFF1F1F28),
    scrim: Color(0xD90C0C10),
    accent: Color(0xFFF4A259),
    onAccent: Color(0xFF14213D),
    buttonNormal: Color(0xFF2A2A34),
    buttonFocused: Color(0xFFFFFFFF),
    buttonDisabled: Color(0xFF1E1E26),
    buttonActive: Color(0xFF3A3A46),
    onButtonNormal: Color(0xFFFFFFFF),
    onButtonFocused: Color(0xFF0C0C10),
    onButtonDisabled: Color(0xFF6B6B78),
    inputBackground: Color(0xFF1F1F28),
    inputFocused: Color(0xFF2A2A34),
    inputBorder: Color(0xFF3A3A46),
    inputBorderFocused: Color(0xFFF4A259),
    rangeTrack: Color(0xFF3A3A46),
    rangeProgress: Color(0xFFF4A259),
    rangeThumb: Color(0xFFF4A259),
    seekbarBuffered: Color(0x80FFFFFF),
    badgeBackground: Color(0xFFF4A259),
    onBadge: Color(0xFF14213D),
    badgeUnplayed: Color(0xFFF4A259),
    badgeWatched: Color(0xFF7ED98F),
    recordingActive: Color(0xFFE0313A),
    recordingScheduled: Color(0xFFF4A259),
  ),
  borders: ThemeBorderTokens(
    cardBorder: BorderSide(color: Colors.transparent),
    chipBorder: BorderSide(color: Color(0xFF3A3A46)),
    focusBorder: BorderSide(color: Color(0xFFF4A259), width: 3),
    cardRadius: BorderRadius.all(Radius.circular(6)),
    chipRadius: BorderRadius.all(Radius.circular(999)),
    chipBackground: Color(0x14FFFFFF),
    focusGlow: [],
  ),
);
