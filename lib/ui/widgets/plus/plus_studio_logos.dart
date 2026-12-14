import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Lenny: the studio and network logos on a details screen, cut out and laid
/// straight onto the picture, like the rating logos on a streaming app. A
/// logo that's too dark to see on a dark backdrop is brightened, keeping its
/// own colours.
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
  // How bright each logo is (0 dark to 255 light), worked out once per
  // address.
  static final _seen = <String, double>{};

  double? _light;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void initState() {
    super.initState();
    _light = _seen[widget.url];
    if (_light == null) _measure();
  }

  void _measure() {
    final stream = NetworkImage(widget.url).resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (info, _) => unawaited(_judge(info.image)),
      onError: (_, _) => _settle(255),
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  Future<void> _judge(ui.Image image) async {
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) {
      _settle(255);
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
    _settle(count > 0 ? sum / count : 255);
  }

  void _settle(double light) {
    _seen[widget.url] = light;
    if (mounted && _light != light) setState(() => _light = light);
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
    final light = _light;
    if (light != null && light < 110) {
      // Lifted until it reads clearly on a dark picture, its colours kept:
      // a navy logo comes out a brighter blue, a black one a light grey.
      const gain = 1.4;
      final lift = (175 - light * gain).clamp(0.0, 175.0);
      logo = ColorFiltered(
        colorFilter: ColorFilter.matrix([
          gain, 0, 0, 0, lift, //
          0, gain, 0, 0, lift, //
          0, 0, gain, 0, lift, //
          0, 0, 0, 1, 0, //
        ]),
        child: logo,
      );
    }
    return Opacity(opacity: light == null ? 0.0 : 1.0, child: logo);
  }
}
