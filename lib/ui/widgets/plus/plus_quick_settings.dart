import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../data/services/plus_look.dart';
import '../../../data/services/plus_phone_keyboard.dart';
import '../../../data/services/plus_vpn.dart';
import '../../../preference/user_preferences.dart';
import '../../screens/settings/settings_side_panel.dart';
import '../settings/settings_panel.dart';
import 'lenny_glass.dart';
import 'plus_split_screen.dart';

/// Lenny: screens that answer the Menu button themselves (the website
/// browser) hold this so Menu isn't taken by [plusMenuQuickSettings].
int plusQuickSettingsHeld = 0;
bool _quickOpen = false;

/// Lenny: quick settings from the remote's Menu button, on any screen
/// without its own top bar. All settings opens the usual side panel.
Future<void> plusMenuQuickSettings(BuildContext context) async {
  if (_quickOpen) return;
  _quickOpen = true;
  try {
    await showPlusQuickSettings(
      context,
      openAllSettings: () async {
        if (context.mounted) await SettingsPanel.open(context, const SettingsSidePanel());
      },
    );
  } finally {
    _quickOpen = false;
  }
}

/// Lenny: the quick settings panel under the top bar's right-hand button:
/// Wi-Fi, VPN, split screen, Snappy mode and All settings.
Future<void> showPlusQuickSettings(
  BuildContext context, {
  required Future<void> Function() openAllSettings,
}) async {
  final choice = await showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close quick settings',
    barrierColor: const Color(0x59000000),
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (dialogContext, _, _) => const _QuickSettingsPanel(),
  );
  if (!context.mounted) return;
  switch (choice) {
    case 'split':
      await showPlusSplitScreenMenu(context);
    case 'settings':
      await openAllSettings();
    case 'companion':
      await showPlusCompanionCode(context);
  }
}

class _QuickSettingsPanel extends StatefulWidget {
  const _QuickSettingsPanel();

  @override
  State<_QuickSettingsPanel> createState() => _QuickSettingsPanelState();
}

class _QuickSettingsPanelState extends State<_QuickSettingsPanel> {
  static const _platform = MethodChannel('org.moonfin.androidtv/platform');
  String _network = 'Checking…';
  bool _online = true;

  UserPreferences get _prefs => GetIt.instance<UserPreferences>();

  @override
  void initState() {
    super.initState();
    unawaited(_checkNetwork());
    unawaited(PlusVpn.instance.refresh());
  }

  Future<void> _checkNetwork() async {
    try {
      final kinds = await Connectivity().checkConnectivity();
      final text = kinds.contains(ConnectivityResult.ethernet)
          ? 'Connected by cable'
          : kinds.contains(ConnectivityResult.wifi)
          ? 'Connected'
          : kinds.contains(ConnectivityResult.none) || kinds.isEmpty
          ? 'Not connected'
          : 'Connected';
      if (mounted) {
        setState(() {
          _network = text;
          _online = text != 'Not connected';
        });
      }
    } catch (_) {
      if (mounted) setState(() => _network = 'Open Wi-Fi settings');
    }
  }

  void _tell(String text) => ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final snappy = _prefs.get(UserPreferences.plusSnappy);
    return Align(
      alignment: Alignment.topRight,
      child: Padding(
        padding: const EdgeInsets.only(top: 76, right: 32),
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: 460,
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: const Color(0xEB101216),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: LennyGlass.edge),
              boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 40, offset: Offset(0, 16))],
            ),
            child: FocusTraversalGroup(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Text(
                          'Quick settings',
                          style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text('Back to close', style: TextStyle(color: Color(0xA6FFFFFF), fontSize: 13)),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: _Tile(
                          autofocus: true,
                          icon: Icon(
                            _online ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                            size: 22,
                          ),
                          title: 'Wi-Fi',
                          subtitle: _network,
                          on: _online,
                          onPressed: () async {
                            Navigator.of(context).pop();
                            try {
                              await _platform.invokeMethod<bool>('lennyOpenWifi');
                            } catch (_) {}
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ValueListenableBuilder<PlusConnection?>(
                          valueListenable: PlusVpn.instance.connection,
                          builder: (context, c, _) {
                            final on = c?.vpn == true;
                            final place = c?.country ?? c?.countryCode;
                            final flag = c?.countryCode == null ? '' : c!.flag;
                            return _Tile(
                              icon: flag.isEmpty
                                  ? const Icon(Icons.public_rounded, size: 22)
                                  : Text(flag, style: const TextStyle(fontSize: 22)),
                              title: 'VPN',
                              subtitle: on
                                  ? 'ExpressVPN · ${place ?? 'On'}'
                                  : place == null
                                  ? 'Off'
                                  : 'Off · $place',
                              on: on,
                              onPressed: () async {
                                final opened = await PlusVpn.instance.openExpressVpn();
                                if (!opened) _tell("ExpressVPN isn't installed on this device");
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ListenableBuilder(
                          listenable: PlusSplitScreen.instance,
                          builder: (context, _) {
                            final split = PlusSplitScreen.instance;
                            return _Tile(
                              icon: Icon(
                                split.active ? Icons.close_fullscreen_rounded : Icons.vertical_split_rounded,
                                size: 22,
                              ),
                              title: 'Split screen',
                              subtitle: split.active ? 'On · ${split.label ?? 'HDMI'}' : 'Off',
                              on: split.active,
                              onPressed: () => Navigator.of(context).pop('split'),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _Tile(
                          icon: const Icon(Icons.bolt_rounded, size: 22),
                          title: 'Snappy mode',
                          subtitle: snappy ? 'On' : 'Off',
                          on: snappy,
                          onPressed: () async {
                            await PlusLook.applySnappy(_prefs, !snappy);
                            if (mounted) setState(() {});
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // Lenny: the phone companion's code.
                  if (defaultTargetPlatform == TargetPlatform.android) ...[
                    _Wide(
                      icon: Icons.phone_iphone_rounded,
                      label: 'Phone companion',
                      onPressed: () => Navigator.of(context).pop('companion'),
                    ),
                    const SizedBox(height: 12),
                  ],
                  _Wide(
                    icon: Icons.settings_rounded,
                    label: 'All settings',
                    onPressed: () => Navigator.of(context).pop('settings'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tile extends StatefulWidget {
  const _Tile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.on,
    required this.onPressed,
    this.autofocus = false,
  });

  final Widget icon;
  final String title;
  final String subtitle;
  final bool on;
  final VoidCallback onPressed;
  final bool autofocus;

  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final fg = _focused ? Colors.black : Colors.white;
    return InkWell(
      autofocus: widget.autofocus,
      onFocusChange: (f) => setState(() => _focused = f),
      onTap: widget.onPressed,
      borderRadius: BorderRadius.circular(16),
      focusColor: Colors.transparent,
      child: Container(
        height: 88,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: _focused
              ? Colors.white
              : widget.on
              ? const Color(0x29FFFFFF)
              : const Color(0x14FFFFFF),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _focused ? const Color(0x14000000) : const Color(0x1FFFFFFF),
                shape: BoxShape.circle,
              ),
              child: IconTheme(data: IconThemeData(color: fg), child: widget.icon),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.title, style: TextStyle(color: fg, fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text(
                    widget.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: _focused ? const Color(0xA6000000) : const Color(0xB3FFFFFF), fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Wide extends StatefulWidget {
  const _Wide({required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  State<_Wide> createState() => _WideState();
}

class _WideState extends State<_Wide> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final fg = _focused ? Colors.black : Colors.white;
    return InkWell(
      onFocusChange: (f) => setState(() => _focused = f),
      onTap: widget.onPressed,
      borderRadius: BorderRadius.circular(12),
      focusColor: Colors.transparent,
      child: Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: _focused ? Colors.white : const Color(0x29FFFFFF),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(widget.icon, color: fg, size: 20),
            const SizedBox(width: 12),
            Text(widget.label, style: TextStyle(color: fg, fontSize: 17, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}


/// Lenny: scan to open the phone companion.
Future<void> showPlusCompanionCode(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Phone companion'),
      content: ValueListenableBuilder<String?>(
        valueListenable: PlusPhoneKeyboard.instance.url,
        builder: (context, _, _) {
          final link = PlusPhoneKeyboard.instance.companionUrl;
          if (link == null) {
            return const Text('Connect the TV to your home Wi-Fi to use the phone companion.');
          }
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                color: Colors.white,
                padding: const EdgeInsets.all(10),
                child: QrImageView(data: link, size: 180, padding: EdgeInsets.zero),
              ),
              // Lenny: the text takes whatever width is left, so it wraps
              // inside the box instead of running past its edge.
              const SizedBox(width: 24),
              const Flexible(
                child: Text(
                  'Scan with your phone\'s camera to browse your films, shows and '
                  'channels, send them to the TV, and use your phone as a remote.\n\n'
                  'Your phone needs to be on the same Wi-Fi. Add the page to your '
                  'home screen to open it like an app.',
                  style: TextStyle(fontSize: 14, height: 1.4),
                ),
              ),
            ],
          );
        },
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}
