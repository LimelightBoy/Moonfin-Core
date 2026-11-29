import 'package:shared_preferences/shared_preferences.dart';

import '../../preference/preference_constants.dart';
import '../../preference/user_preferences.dart';
import '../../util/platform_detection.dart';

/// Lenny: two one-switch looks built from the app's own settings.
///
/// Snappy mode trades the frosted glass and long animations for solid panels
/// and quick ones, and turns off the settings live preview, which is what
/// makes menus slow on a TV. Lenny Cinema is the dark, flat, streaming-app
/// look: the Lenny Cinema theme, the menu along the top, the big banner on
/// Home and the cinematic details page.
class PlusLook {
  PlusLook._();

  static Future<void> applySnappy(UserPreferences prefs, bool on) async {
    await prefs.set(UserPreferences.plusSnappy, on);
    await prefs.set(
      UserPreferences.glassQuality,
      on ? GlassQualityMode.reduced : GlassQualityMode.auto,
    );
    await prefs.set(
      UserPreferences.performanceMode,
      on ? DevicePerformanceMode.reduced : DevicePerformanceMode.auto,
    );
    await prefs.set(
      UserPreferences.pageTransitionSpeed,
      on ? PageTransitionSpeed.fast : PageTransitionSpeed.medium,
    );
    await prefs.set(UserPreferences.settingsPreviewHidden, on);
  }

  /// Settings for the Lenny Cinema look, apart from the theme itself, which
  /// the theme controller applies.
  static Future<void> applyCinemaLayout(UserPreferences prefs) async {
    await prefs.set(UserPreferences.visualTheme, VisualThemeId.lennyCinema);
    await prefs.set(UserPreferences.customThemeId, '');
    await prefs.set(UserPreferences.focusColor, AppTheme.lennyOrange);
    await prefs.set(UserPreferences.navbarPosition, NavbarPosition.top);
    await prefs.set(UserPreferences.mediaBarEnabled, true);
    await prefs.set(UserPreferences.mediaBarAutoAdvance, true);
    // A slowly moving backdrop instead of a trailer: much lighter on a TV.
    await prefs.set(UserPreferences.mediaBarTrailerPreview, false);
    await prefs.set(UserPreferences.detailScreenStyle, DetailScreenStyle.modern);
  }

  /// The first time this version runs on a TV: Snappy mode and Lenny Cinema
  /// on, before the theme is read, so it shows from the first screen.
  static Future<void> applyOnceBeforeStart(UserPreferences prefs) async {
    if (!PlatformDetection.isTV) return;
    final shared = await SharedPreferences.getInstance();
    const flag = 'plus_look_applied_v1';
    if (shared.getBool(flag) == true) return;
    await applySnappy(prefs, true);
    await applyCinemaLayout(prefs);
    await shared.setBool(flag, true);
  }
}
