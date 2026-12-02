import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Lenny: a channel that keeps playing in a small window in the corner after
/// leaving Live TV. Stop on the remote, or opening anything else to play,
/// closes it.
class PlusLiveWindow extends ChangeNotifier {
  PlusLiveWindow._() {
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  static final instance = PlusLiveWindow._();

  Player? _player;
  VideoController? _video;
  String? title;

  VideoController? get video => _video;
  bool get showing => _player != null;

  Future<void> show(String url, String name) async {
    await close();
    final player = Player();
    _player = player;
    _video = VideoController(player);
    title = name;
    notifyListeners();
    _watch(player);
    await player.open(Media(url));
  }

  final _subs = <StreamSubscription<Object?>>[];
  Timer? _deadline;

  /// Closes the window by itself if the channel doesn't start within 15
  /// seconds, stops with an error, ends, or stalls for 20 seconds.
  void _watch(Player player) {
    var started = false;
    void fail() {
      if (identical(_player, player)) unawaited(close());
    }

    _deadline = Timer(const Duration(seconds: 15), () {
      if (!started) fail();
    });
    Timer? stall;
    _subs
      ..add(player.stream.position.listen((p) {
        if (p > const Duration(milliseconds: 500)) started = true;
      }))
      ..add(player.stream.error.listen((_) => fail()))
      ..add(player.stream.completed.listen((done) {
        if (done) fail();
      }))
      ..add(player.stream.buffering.listen((buffering) {
        stall?.cancel();
        if (buffering && started) {
          stall = Timer(const Duration(seconds: 20), fail);
        }
      }));
  }

  Future<void> close() async {
    final p = _player;
    if (p == null) return;
    _player = null;
    _video = null;
    title = null;
    _deadline?.cancel();
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    _subs.clear();
    notifyListeners();
    await p.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (!showing) return false;
    // Holding Back closes it too, for remotes with no Stop button.
    if (event is KeyRepeatEvent &&
        (event.logicalKey == LogicalKeyboardKey.goBack ||
            event.logicalKey == LogicalKeyboardKey.escape ||
            event.logicalKey == LogicalKeyboardKey.browserBack)) {
      unawaited(close());
      return true;
    }
    if (event is! KeyDownEvent) return false;
    if (event.logicalKey == LogicalKeyboardKey.mediaStop) {
      unawaited(close());
      return true;
    }
    return false;
  }
}

/// The window itself, drawn over the app.
class PlusLiveWindowView extends StatelessWidget {
  const PlusLiveWindowView({super.key});

  @override
  Widget build(BuildContext context) {
    final window = PlusLiveWindow.instance;
    return ListenableBuilder(
      listenable: window,
      builder: (context, _) {
        final video = window.video;
        if (video == null) return const SizedBox.shrink();
        final width = (MediaQuery.sizeOf(context).width * 0.28).clamp(240.0, 520.0);
        return Positioned(
          right: 28,
          top: 28,
          width: width,
          height: width * 9 / 16,
          child: IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFF4A259), width: 2),
                boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 18)],
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Video(controller: video, controls: NoVideoControls),
                  Positioned(
                    left: 8,
                    bottom: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${window.title ?? 'Live'} · Stop or hold Back closes',
                        style: const TextStyle(color: Colors.white, fontSize: 11),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
