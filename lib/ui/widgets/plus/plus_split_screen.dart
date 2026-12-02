import 'plus_live_window.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import '../../../data/services/plus_phone_keyboard.dart';
import 'plus_loading_splash.dart';

/// Lenny: split screen with one of the TV's HDMI inputs, such as a console
/// or PC. Lenny keeps one side and the remote; the input fills the other.
class PlusSplitScreen extends ChangeNotifier {
  PlusSplitScreen._();

  static final instance = PlusSplitScreen._();

  static const _platform = MethodChannel('org.moonfin.androidtv/platform');

  String? _inputId;
  String? _label;

  /// How much of the screen the input gets.
  double _share = 0.5;

  /// Whether the input's sound plays alongside Lenny's.
  bool _inputSound = true;

  /// Whether the input sits on the left instead of the right.
  bool _inputOnLeft = false;

  int? _viewId;

  bool get active => _inputId != null;
  String? get inputId => _inputId;
  String? get label => _label;
  double get share => _share;
  bool get inputSound => _inputSound;
  bool get inputOnLeft => _inputOnLeft;

  /// The TV's HDMI inputs that apps may show.
  static Future<List<Map<String, dynamic>>> hdmiInputs() async {
    try {
      final raw = await _platform.invokeMethod<List<dynamic>>('listTvInputs');
      return [
        for (final i in raw ?? const [])
          if (i is Map && i['passthrough'] == true) i.cast<String, dynamic>(),
      ];
    } catch (_) {
      return const [];
    }
  }

  void start(String inputId, String label) {
    _inputId = inputId;
    _label = label;
    _setTextureMode(true);
    notifyListeners();
  }

  void stop() {
    _inputId = null;
    _viewId = null;
    _setTextureMode(false);
    notifyListeners();
  }

  /// Media3 draws inside the app while the input is on screen, so both show.
  static void _setTextureMode(bool on) {
    unawaited(
      _platform
          .invokeMethod<void>('lennySplitTextureMode', {'on': on})
          .catchError((Object _) {}),
    );
  }

  void cycleSize() {
    _share = switch (_share) {
      0.5 => 0.65,
      0.65 => 0.35,
      _ => 0.5,
    };
    notifyListeners();
  }

  void swapSides() {
    _inputOnLeft = !_inputOnLeft;
    notifyListeners();
  }

  void toggleSound() {
    _inputSound = !_inputSound;
    final id = _viewId;
    if (id != null) {
      unawaited(
        MethodChannel('lenny/hdmi/$id').invokeMethod<void>('setVolume', {
          'volume': _inputSound ? 1.0 : 0.0,
        }).catchError((Object _) {}),
      );
    }
    notifyListeners();
  }

  void _attached(int viewId) => _viewId = viewId;
}

/// Wraps the whole app. With split screen on, the app gets its share of the
/// screen and the HDMI input the rest.
class PlusSplitScreenHost extends StatelessWidget {
  const PlusSplitScreenHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final split = PlusSplitScreen.instance;
    return ListenableBuilder(
      listenable: split,
      // The app stays the same widget either way, so nothing in it restarts
      // when split screen comes or goes.
      child: child,
      builder: (context, app) {
        final inputId = split.inputId;
        if (inputId == null) {
          // Lenny: the small live TV window sits over the app.
          return Stack(
            fit: StackFit.expand,
            children: [
              app!,
              const PlusLiveWindowView(),
              const PlusPhoneKeyboardOverlay(),
              const PlusStartupBar(),
            ],
          );
        }
        final size = MediaQuery.sizeOf(context);
        final inputWidth = (size.width * split.share).roundToDouble();
        final appWidth = size.width - inputWidth - 4;
        final appSide = SizedBox(
          width: appWidth,
          child: MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(size: Size(appWidth, size.height)),
            child: ClipRect(child: app),
          ),
        );
        final inputSide = SizedBox(
          width: inputWidth,
          child: ColoredBox(
            color: Colors.black,
            child: Center(
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: PlusHdmiView(
                  key: ValueKey(inputId),
                  inputId: inputId,
                  volume: split.inputSound ? 1 : 0,
                  onCreated: split._attached,
                ),
              ),
            ),
          ),
        );
        return ColoredBox(
          color: Colors.black,
          child: Row(
            children: split.inputOnLeft
                ? [inputSide, const SizedBox(width: 4), appSide]
                : [appSide, const SizedBox(width: 4), inputSide],
          ),
        );
      },
    );
  }
}

/// One of the TV's HDMI inputs, drawn by the TV itself. Hybrid composition
/// puts the TV's own video layer in the real view tree.
class PlusHdmiView extends StatelessWidget {
  const PlusHdmiView({
    super.key,
    required this.inputId,
    this.volume = 1,
    this.onCreated,
  });

  final String inputId;
  final double volume;
  final ValueChanged<int>? onCreated;

  @override
  Widget build(BuildContext context) {
    return ExcludeFocus(
      child: PlatformViewLink(
        viewType: 'lenny/hdmi_view',
        surfaceFactory: (context, controller) => AndroidViewSurface(
          controller: controller as AndroidViewController,
          gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
          hitTestBehavior: PlatformViewHitTestBehavior.transparent,
        ),
        onCreatePlatformView: (params) {
          onCreated?.call(params.id);
          return PlatformViewsService.initExpensiveAndroidView(
              id: params.id,
              viewType: 'lenny/hdmi_view',
              layoutDirection: TextDirection.ltr,
              creationParams: {'inputId': inputId, 'volume': volume},
              creationParamsCodec: const StandardMessageCodec(),
            )
            ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
            ..create();
        },
      ),
    );
  }
}

/// The split screen menu: pick an input to start, or change or end it.
Future<void> showPlusSplitScreenMenu(BuildContext context) async {
  final split = PlusSplitScreen.instance;
  if (!split.active) {
    final inputs = await PlusSplitScreen.hdmiInputs();
    if (!context.mounted) return;
    if (inputs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("This device doesn't share any HDMI inputs with apps."),
        ),
      );
      return;
    }
    final picked = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Split screen with…'),
        children: [
          for (final (i, input) in inputs.indexed)
            ListTile(
              autofocus: i == 0,
              onTap: () => Navigator.of(context).pop(input),
              leading: const Icon(Icons.settings_input_hdmi),
              title: Text('${input['label']}'),
            ),
        ],
      ),
    );
    if (picked != null) {
      split.start('${picked['id']}', '${picked['label']}');
    }
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (context) => ListenableBuilder(
      listenable: split,
      builder: (context, _) => SimpleDialog(
        title: Text('Split screen: ${split.label ?? 'HDMI'}'),
        children: [
          ListTile(
            autofocus: true,
            onTap: split.cycleSize,
            leading: const Icon(Icons.aspect_ratio),
            title: const Text('Change size'),
            subtitle: Text(
              switch (split.share) {
                0.65 => '${split.label} larger',
                0.35 => 'Lenny larger',
                _ => 'Half and half',
              },
            ),
          ),
          ListTile(
            onTap: split.swapSides,
            leading: const Icon(Icons.swap_horiz),
            title: const Text('Swap sides'),
          ),
          ListTile(
            onTap: split.toggleSound,
            leading: Icon(
              split.inputSound ? Icons.volume_up : Icons.volume_off,
            ),
            title: Text(
              split.inputSound
                  ? '${split.label} sound on'
                  : '${split.label} sound off',
            ),
          ),
          ListTile(
            onTap: () {
              split.stop();
              Navigator.of(context).pop();
            },
            leading: const Icon(Icons.close),
            title: const Text('End split screen'),
          ),
        ],
      ),
    ),
  );
}
