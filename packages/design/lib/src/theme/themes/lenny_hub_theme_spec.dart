import 'package:flutter/material.dart';

import '../theme_spec.dart';

/// Lenny Hub: warm near-black, frosted pill controls, rounded cards and
/// orange highlights. Every service in one place.
const lennyHubThemeSpec = ThemeSpec(
  id: 'lenny_hub',
  displayName: 'Lenny Hub',
  description: 'Warm and dark, with rounded cards and your services up top.',
  colors: ThemeColorTokens(
    background: Color(0xFF14110F),
    onBackground: Color(0xFFFFFFFF),
    surface: Color(0xFF1E1A17),
    onSurface: Color(0xFFFFFFFF),
    surfaceVariant: Color(0xFF28221F),
    scrim: Color(0xD914110F),
    accent: Color(0xFFA06CF0),
    onAccent: Color(0xFFFFFFFF),
    buttonNormal: Color(0xFF3C3430),
    buttonFocused: Color(0xFFFFFFFF),
    buttonDisabled: Color(0xFF241F1C),
    buttonActive: Color(0xFF4A403B),
    onButtonNormal: Color(0xFFFFFFFF),
    onButtonFocused: Color(0xFF14110F),
    onButtonDisabled: Color(0xFF7A716B),
    inputBackground: Color(0xFF28221F),
    inputFocused: Color(0xFF3C3430),
    inputBorder: Color(0xFF4A403B),
    inputBorderFocused: Color(0xFFA06CF0),
    rangeTrack: Color(0xFF4A403B),
    rangeProgress: Color(0xFFA06CF0),
    rangeThumb: Color(0xFFA06CF0),
    seekbarBuffered: Color(0x80FFFFFF),
    badgeBackground: Color(0xCC000000),
    onBadge: Color(0xFFFFFFFF),
    badgeUnplayed: Color(0xFFA06CF0),
    badgeWatched: Color(0xFF7ED98F),
    recordingActive: Color(0xFFE5484D),
    recordingScheduled: Color(0xFFA06CF0),
  ),
  borders: ThemeBorderTokens(
    cardBorder: BorderSide(color: Color(0x14FFFFFF)),
    chipBorder: BorderSide(color: Color(0x24FFFFFF)),
    focusBorder: BorderSide(color: Color(0xFFA06CF0), width: 3),
    cardRadius: BorderRadius.all(Radius.circular(10)),
    chipRadius: BorderRadius.all(Radius.circular(999)),
    chipBackground: Color(0x14FFFFFF),
    focusGlow: [
      BoxShadow(color: Color(0x55A06CF0), blurRadius: 18, spreadRadius: 1),
    ],
  ),
);
