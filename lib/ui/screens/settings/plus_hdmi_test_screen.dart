import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../../widgets/plus/plus_tv_field.dart';

/// Lenny: checks whether this TV lets an app show one of its HDMI inputs,
/// next to a video playing in Lenny, before building full split screen.
class PlusHdmiTestScreen extends StatefulWidget {
  const PlusHdmiTestScreen({super.key});

  @override
  State<PlusHdmiTestScreen> createState() => _PlusHdmiTestScreenState();
}

class _PlusHdmiTestScreenState extends State<PlusHdmiTestScreen> {
  static const _platform = MethodChannel('org.moonfin.androidtv/platform');
  static const _hdmi = MethodChannel('lenny/hdmi');

  /// A short clip that's free to use, for the Lenny half of the screen.
  static const _testClip =
      'https://test-videos.co.uk/vids/bigbuckbunny/mp4/h264/720/Big_Buck_Bunny_720_10s_1MB.mp4';

  List<Map<String, dynamic>>? _inputs;
  String? _error;
  Map<String, dynamic>? _picked;
  final List<String> _log = [];
  bool _sawVideo = false;
  Player? _player;
  VideoController? _video;

  @override
  void initState() {
    super.initState();
    _hdmi.setMethodCallHandler((call) async {
      if (call.method != 'status' || !mounted) return;
      final args = (call.arguments as Map).cast<String, dynamic>();
      final state = '${args['state']}';
      final detail = args['detail'];
      setState(() {
        if (state == 'videoAvailable') _sawVideo = true;
        _log.insert(0, '${_describe(state)}${detail == null ? '' : ' ($detail)'}');
      });
    });
    _load();
  }

  String _describe(String state) => switch (state) {
    'tuning' => 'Asked the TV for the input',
    'videoAvailable' => 'Picture is showing',
    'videoUnavailable' => 'No picture yet',
    'connectionFailed' => 'The TV refused the connection',
    'disconnected' => 'The TV disconnected the input',
    'blocked' => 'Blocked by parental controls',
    'error' => 'The TV would not let Lenny open it',
    _ => state,
  };

  Future<void> _load() async {
    try {
      final raw = await _platform.invokeMethod<List<dynamic>>('listTvInputs');
      setState(() {
        _inputs = [
          for (final i in raw ?? const [])
            if (i is Map) i.cast<String, dynamic>(),
        ];
      });
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  void _start(Map<String, dynamic> input) {
    _player?.dispose();
    final player = Player();
    _player = player;
    _video = VideoController(player);
    unawaited(player.setPlaylistMode(PlaylistMode.single));
    unawaited(player.open(Media(_testClip)));
    setState(() {
      _picked = input;
      _sawVideo = false;
      _log
        ..clear()
        ..add('Started ${input['label']}');
    });
  }

  @override
  void dispose() {
    _hdmi.setMethodCallHandler(null);
    _player?.dispose();
    super.dispose();
  }

  Widget _hdmiView(String inputId) {
    // Hybrid composition, so the TV's own video layer for the input sits in
    // the real view tree instead of a texture copy it can't be drawn into.
    return PlatformViewLink(
      key: ValueKey(inputId),
      viewType: 'lenny/hdmi_view',
      surfaceFactory: (context, controller) => AndroidViewSurface(
        controller: controller as AndroidViewController,
        gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
        hitTestBehavior: PlatformViewHitTestBehavior.transparent,
      ),
      onCreatePlatformView: (params) {
        return PlatformViewsService.initExpensiveAndroidView(
            id: params.id,
            viewType: 'lenny/hdmi_view',
            layoutDirection: TextDirection.ltr,
            creationParams: {'inputId': inputId},
            creationParamsCodec: const StandardMessageCodec(),
            onFocus: () => params.onFocusChanged(true),
          )
          ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
          ..create();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final picked = _picked;
    // Lenny: the orange highlight, so the remote's position shows.
    return Theme(
      data: plusFocusTheme(context),
      child: Scaffold(
        appBar: AppBar(title: const Text('Split screen')),
        body: picked == null ? _picker() : _test(picked),
      ),
    );
  }

  Widget _picker() {
    final inputs = _inputs;
    if (_error != null) {
      return _message("This device couldn't list its inputs: $_error");
    }
    if (inputs == null) return const Center(child: CircularProgressIndicator());
    final hdmi = [
      for (final i in inputs)
        if (i['passthrough'] == true) i,
    ];
    if (hdmi.isEmpty) {
      return _message(
        "This device doesn't share any HDMI inputs with apps. A Fire Stick "
        'has none, and some TVs keep them to their own apps.',
      );
    }
    return ListView(
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            'Turn on your console or PC, then pick the input it\'s plugged '
            'into. Lenny will try to show it on the left with a test video '
            'on the right.',
          ),
        ),
        for (final (i, input) in hdmi.indexed)
          ListTile(
            autofocus: i == 0,
            leading: const Icon(Icons.settings_input_hdmi),
            title: Text('${input['label']}'),
            subtitle: Text('${input['type']}'),
            onTap: () => _start(input),
          ),
      ],
    );
  }

  Widget _message(String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );

  Widget _test(Map<String, dynamic> input) {
    final video = _video;
    return Column(
      children: [
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: Container(
                  color: Colors.black,
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: _hdmiView('${input['id']}'),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  color: Colors.black,
                  child: video == null
                      ? const SizedBox.shrink()
                      : Video(controller: video, controls: NoVideoControls),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  _sawVideo
                      ? 'It works: the TV showed ${input['label']} inside Lenny. '
                            'If both sides are moving, split screen is possible.'
                      : 'Waiting for ${input['label']}… If the left stays black, '
                            'this TV may not let apps show its inputs, or the '
                            'source is copy protected.',
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  _log.take(4).join('\n'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              const SizedBox(width: 16),
              FilledButton(
                autofocus: true,
                onPressed: () {
                  _player?.dispose();
                  setState(() {
                    _player = null;
                    _video = null;
                    _picked = null;
                  });
                },
                child: const Text('Try another input'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
