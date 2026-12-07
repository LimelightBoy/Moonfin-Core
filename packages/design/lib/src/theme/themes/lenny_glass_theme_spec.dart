import 'package:flutter/material.dart';

import '../theme_spec.dart';

/// Lenny Glass: deep teal with frosted pill controls, white focus and the
/// DM Sans typeface. Solid panels rather than live blur, so it stays quick on
/// a TV.
const lennyGlassThemeSpec = ThemeSpec(
  id: 'lenny_glass',
  displayName: 'Lenny Glass',
  description: 'Deep teal and frosted, with white highlights and big, clean type.',
  fontFamily: 'DMSans',
  colors: ThemeColorTokens(
    background: Color(0xFF0B1C24),
    onBackground: Color(0xFFFFFFFF),
    surface: Color(0xFF13252E),
    onSurface: Color(0xFFFFFFFF),
    surfaceVariant: Color(0xFF1C2E38),
    scrim: Color(0xD90B1C24),
    accent: Color(0xFFF0B46A),
    onAccent: Color(0xFF0B1C24),
    buttonNormal: Color(0xB8141E26),
    buttonFocused: Color(0xFFF3EFF2),
    buttonDisabled: Color(0x14FFFFFF),
    buttonActive: Color(0x3DFFFFFF),
    onButtonNormal: Color(0xFFFFFFFF),
    onButtonFocused: Color(0xFF0B1C24),
    onButtonDisabled: Color(0x66FFFFFF),
    inputBackground: Color(0xFF1C2E38),
    inputFocused: Color(0xFF26404C),
    inputBorder: Color(0x33FFFFFF),
    inputBorderFocused: Color(0xFFFFFFFF),
    rangeTrack: Color(0xFF2E3E46),
    rangeProgress: Color(0xFFEAEAEA),
    rangeThumb: Color(0xFFFFFFFF),
    seekbarBuffered: Color(0x80FFFFFF),
    badgeBackground: Color(0xCC0B1C24),
    onBadge: Color(0xFFFFFFFF),
    badgeUnplayed: Color(0xFFF0B46A),
    badgeWatched: Color(0xFF7ED98F),
    recordingActive: Color(0xFFFF3B3B),
    recordingScheduled: Color(0xFFF0B46A),
  ),
  borders: ThemeBorderTokens(
    cardBorder: BorderSide(color: Color(0x1FFFFFFF)),
    chipBorder: BorderSide(color: Color(0x24FFFFFF)),
    focusBorder: BorderSide(color: Color(0xFFFFFFFF), width: 3),
    navBorder: BorderSide(color: Color(0x1FFFFFFF)),
    cardRadius: BorderRadius.all(Radius.circular(18)),
    chipRadius: BorderRadius.all(Radius.circular(999)),
    chipBackground: Color(0xB8141E26),
    focusGlow: [
      BoxShadow(color: Color(0x59FFFFFF), blurRadius: 16, spreadRadius: 1),
    ],
  ),
);
