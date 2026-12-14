import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Lenny: the studio and network logos on a details screen, cut out and laid
/// straight onto the picture, like the rating logos on a streaming app. A
/// logo that's too dark to see on a dark backdrop is drawn in white.
class PlusStudioLogos extends StatelessWidget {
  const PlusStudioLogos({super.key, required this.urls, this.height = 18});

  final List<String> urls;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, url) in urls.indexed) ...[
          if (i > 0) SizedBox(width: height * 0.9),
          _CutoutLogo(url: url, height: height * 1.15),
        ],
      ],
    );
  }
}

class _CutoutLogo extends StatefulWidget {
  const _CutoutLogo({required this.url, required this.height});

  final String url;
  final double height;

  @override
  State<_CutoutLogo> createState() => _CutoutLogoState();
}

class _CutoutLogoState extends State<_CutoutLogo> {
  // Whether each logo is dark, worked out once per address.
  static final _dark = <String, bool>{};

  bool? _isDark;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void initState() {
    super.initState();
    _isDark = _dark[widget.url];
    if (_isDark == null) _measure();
  }

  void _measure() {
    final stream = NetworkImage(widget.url).resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (info, _) => unawaited(_judge(info.image)),
      onError: (_, _) => _settle(false),
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  Future<void> _judge(ui.Image image) async {
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) {
      _settle(false);
      return;
    }
    // Average brightness of the parts of the logo you can actually see.
    var sum = 0.0, count = 0;
    final step = (data.lengthInBytes ~/ 4 ~/ 4000).clamp(1, 1 << 20) * 4;
    for (var i = 0; i + 3 < data.lengthInBytes; i += step) {
      final a = data.getUint8(i + 3);
      if (a < 96) continue;
      sum += 0.2126 * data.getUint8(i) +
          0.7152 * data.getUint8(i + 1) +
          0.0722 * data.getUint8(i + 2);
      count++;
    }
    _settle(count > 0 && sum / count < 90);
  }

  void _settle(bool dark) {
    _dark[widget.url] = dark;
    if (mounted && _isDark != dark) setState(() => _isDark = dark);
  }

  @override
  void dispose() {
    final l = _listener;
    if (l != null) _stream?.removeListener(l);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget logo = Image.network(
      widget.url,
      height: widget.height,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    if (_isDark ?? false) {
      logo = ColorFiltered(
        colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn),
        child: logo,
      );
    }
    return Opacity(opacity: _isDark == null ? 0.0 : 1.0, child: logo);
  }
}
