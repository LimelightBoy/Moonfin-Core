import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Lenny: a plain full-screen player for a film from a web address, such as
/// an Internet Archive classic. OK pauses, left and right skip 10 seconds,
/// Back leaves.
class PlusDirectPlayerScreen extends StatefulWidget {
  const PlusDirectPlayerScreen({
    super.key,
    required this.url,
    required this.title,
  });

  final String url;
  final String title;

  @override
  State<PlusDirectPlayerScreen> createState() => _PlusDirectPlayerScreenState();
}

class _PlusDirectPlayerScreenState extends State<PlusDirectPlayerScreen> {
  late final Player _player = Player();
  late final VideoController _video = VideoController(_player);
  final _focus = FocusNode();
  bool _showInfo = true;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    unawaited(_player.open(Media(widget.url)));
    _flashInfo();
  }

  void _flashInfo() {
    setState(() => _showInfo = true);
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _showInfo = false);
    });
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.space) {
      unawaited(_player.playOrPause());
      _flashInfo();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.mediaFastForward) {
      unawaited(_player.seek(_player.state.position + const Duration(seconds: 10)));
      _flashInfo();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.mediaRewind) {
      final back = _player.state.position - const Duration(seconds: 10);
      unawaited(_player.seek(back < Duration.zero ? Duration.zero : back));
      _flashInfo();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
      _flashInfo();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _hide?.cancel();
    _focus.dispose();
    unawaited(_player.dispose());
    super.dispose();
  }

  String _clock(Duration d) {
    final h = d.inHours;
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Video(controller: _video, controls: NoVideoControls),
            if (_showInfo)
              Positioned(
                left: 40,
                right: 40,
                bottom: 32,
                child: StreamBuilder<Duration>(
                  stream: _player.stream.position,
                  builder: (context, _) {
                    final pos = _player.state.position;
                    final dur = _player.state.duration;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        LinearProgressIndicator(
                          value: dur.inMilliseconds > 0
                              ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0, 1)
                              : null,
                          color: const Color(0xFFF4A259),
                          backgroundColor: Colors.white24,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${_clock(pos)} / ${_clock(dur)}   ·   OK to pause, left and right to skip',
                          style: const TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                      ],
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
