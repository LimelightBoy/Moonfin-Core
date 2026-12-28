import 'plus_live_window.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:playback_core/playback_core.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../data/services/plus_phone_keyboard.dart';
import 'plus_loading_splash.dart';
import '../../../data/services/plus_quiet.dart';
import '../../../data/services/theme_music_service.dart';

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

  /// Lenny: whose sound plays, and how loud each side is.
  PlusSplitSound _sound = PlusSplitSound.both;
  static const _soundKey = 'lenny_split_sound';
  StreamSubscription<PlaybackBringupState>? _soundWatch;

  /// Whether the input sits on the left instead of the right.
  bool _inputOnLeft = false;

  int? _viewId;

  bool get active => _inputId != null;
  String? get inputId => _inputId;
  String? get label => _label;
  double get share => _share;
  PlusSplitSound get sound => _sound;
  double get inputVolume => _sound.inputVolume;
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
    unawaited(_loadSound());
    // Every video that starts in Lenny gets the chosen level, not just the
    // one playing now.
    _soundWatch ??= _manager?.bringupStateStream.listen((state) {
      if (state.phase == PlaybackBringupPhase.ready) _applyLennyVolume();
    });
    PlusQuiet.set(true);
    // Lenny: no theme music over the input beside Lenny.
    if (GetIt.instance.isRegistered<ThemeMusicService>()) {
      GetIt.instance<ThemeMusicService>().holdForStream(this);
    }
    notifyListeners();
  }

  void stop() {
    _inputId = null;
    _viewId = null;
    unawaited(_soundWatch?.cancel());
    _soundWatch = null;
    // Lenny's sound goes back to full once the console has gone.
    if (_sound.lennyVolume < 100) {
      unawaited(_manager?.backend?.setVolume(100));
    }
    _setTextureMode(false);
    PlusQuiet.set(false);
    if (GetIt.instance.isRegistered<ThemeMusicService>()) {
      GetIt.instance<ThemeMusicService>().releaseStream(this);
    }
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

  static PlaybackManager? get _manager => GetIt.instance.isRegistered<PlaybackManager>()
      ? GetIt.instance<PlaybackManager>()
      : null;

  Future<void> _loadSound() async {
    try {
      final p = await SharedPreferences.getInstance();
      final saved = p.getString(_soundKey);
      _sound = PlusSplitSound.values.firstWhere(
        (s) => s.name == saved,
        orElse: () => PlusSplitSound.both,
      );
    } catch (_) {}
    _applySound();
    notifyListeners();
  }

  void setSound(PlusSplitSound sound) {
    _sound = sound;
    _applySound();
    notifyListeners();
    unawaited(
      SharedPreferences.getInstance()
          .then((p) => p.setString(_soundKey, sound.name))
          .catchError((Object _) => false),
    );
  }

  void _applySound() {
    final id = _viewId;
    if (id != null) {
      unawaited(
        MethodChannel('lenny/hdmi/$id').invokeMethod<void>('setVolume', {
          'volume': _sound.inputVolume,
        }).catchError((Object _) {}),
      );
    }
    _applyLennyVolume();
  }

  void _applyLennyVolume() {
    if (!active) return;
    final backend = _manager?.backend;
    if (backend == null) return;
    unawaited(backend.setVolume(_sound.lennyVolume).catchError((Object _) {}));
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
                  volume: split.inputVolume,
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
Future<void> showPlusSplitScreenMenu(
  BuildContext context, {
  Future<void> Function()? onGuide,
}) async {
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
          // Lenny: the TV guide, for a website channel in split screen.
          if (onGuide != null)
            ListTile(
              onTap: () {
                Navigator.of(context).pop();
                unawaited(onGuide());
              },
              leading: const Icon(Icons.view_list),
              title: const Text('TV guide'),
            ),
          ListTile(
            onTap: split.swapSides,
            leading: const Icon(Icons.swap_horiz),
            title: const Text('Swap sides'),
          ),
          ListTile(
            onTap: () => _pickSplitSound(context, split),
            leading: Icon(
              split.sound == PlusSplitSound.lenny
                  ? Icons.volume_off
                  : Icons.volume_up,
            ),
            title: const Text('Sound'),
            subtitle: Text(split.sound.label(split.label ?? 'HDMI')),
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


/// Lenny: whose sound plays in split screen.
enum PlusSplitSound {
  both,
  lenny,
  input,
  lennyQuiet,
  inputQuiet;

  String label(String inputName) => switch (this) {
    PlusSplitSound.both => 'Both',
    PlusSplitSound.lenny => 'Lenny only',
    PlusSplitSound.input => '$inputName only',
    PlusSplitSound.lennyQuiet => '$inputName louder, Lenny quieter',
    PlusSplitSound.inputQuiet => 'Lenny louder, $inputName quieter',
  };

  /// The console's level, from 0 to 1.
  double get inputVolume => switch (this) {
    PlusSplitSound.lenny => 0,
    PlusSplitSound.inputQuiet => 0.3,
    _ => 1,
  };

  /// Lenny's level, from 0 to 100.
  double get lennyVolume => switch (this) {
    PlusSplitSound.input => 0,
    PlusSplitSound.lennyQuiet => 30,
    _ => 100,
  };
}

Future<void> _pickSplitSound(BuildContext context, PlusSplitScreen split) async {
  final input = split.label ?? 'HDMI';
  final picked = await showDialog<PlusSplitSound>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Sound'),
      children: [
        for (final sound in PlusSplitSound.values)
          ListTile(
            autofocus: sound == split.sound,
            onTap: () => Navigator.of(context).pop(sound),
            leading: Icon(
              sound == split.sound
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
            ),
            title: Text(sound.label(input)),
          ),
      ],
    ),
  );
  if (picked != null) split.setSound(picked);
}
