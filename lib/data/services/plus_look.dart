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
  static Future<void> applyCinemaLayout(
    UserPreferences prefs, {
    VisualThemeId theme = VisualThemeId.lennyCinema,
  }) async {
    await prefs.set(UserPreferences.visualTheme, theme);
    await prefs.set(UserPreferences.customThemeId, '');
    await prefs.set(UserPreferences.focusColor, AppTheme.lennyOrange);
    await prefs.set(UserPreferences.navbarPosition, NavbarPosition.top);
    await prefs.set(UserPreferences.mediaBarEnabled, true);
    await prefs.set(UserPreferences.mediaBarAutoAdvance, true);
    // A slowly moving backdrop instead of a trailer: much lighter on a TV.
    await prefs.set(UserPreferences.mediaBarTrailerPreview, false);
    await prefs.set(UserPreferences.detailScreenStyle, DetailScreenStyle.modern);
  }

  /// Lenny Hub: the same layout with the warm theme, the rounded cards and
  /// the services bar on Home.
  static Future<void> applyHubLayout(UserPreferences prefs) =>
      applyCinemaLayout(prefs, theme: VisualThemeId.lennyHub);

  /// Lenny Glass: deep teal, frosted pills and white focus, the services
  /// panel on Home and the "On now" Live TV guide.
  static Future<void> applyGlassLayout(UserPreferences prefs) async {
    await applyCinemaLayout(prefs, theme: VisualThemeId.lennyGlass);
    await prefs.set(UserPreferences.focusColor, AppTheme.white);
  }

  /// Frame-rate matching: films switch the TV to 24Hz and UK channels to
  /// 50Hz while they play.
  static Future<void> applyFrameRateMatching(UserPreferences prefs) async {
    await prefs.set(
      UserPreferences.refreshRateSwitchingBehavior,
      RefreshRateSwitchingBehavior.scaleOnTv,
    );
  }

  /// The first time this version runs on a TV: Snappy mode and Lenny Cinema
  /// on, before the theme is read, so it shows from the first screen.
  static Future<void> applyOnceBeforeStart(UserPreferences prefs) async {
    // Lenny has no Kids Mode: it's always off, on every device.
    if (prefs.get(UserPreferences.kidsModeEnabled)) {
      await prefs.set(UserPreferences.kidsModeEnabled, false);
    }
    if (!PlatformDetection.isTV) return;
    final shared = await SharedPreferences.getInstance();
    const flag = 'plus_look_applied_v1';
    if (shared.getBool(flag) != true) {
      await applySnappy(prefs, true);
      await applyCinemaLayout(prefs);
      await shared.setBool(flag, true);
    }
    // This update: Lenny Hub becomes the look and frame-rate matching goes
    // on, once. Either can be changed back in Settings afterwards.
    const flag2 = 'plus_look_applied_v2';
    if (shared.getBool(flag2) != true) {
      await applyHubLayout(prefs);
      await applyFrameRateMatching(prefs);
      await shared.setBool(flag2, true);
    }
  }
}
