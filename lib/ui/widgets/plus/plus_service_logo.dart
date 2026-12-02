import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/services/plus_streaming.dart';
import '../../../data/services/plus_tmdb.dart';

/// Lenny: the logo on a "Your services" tile. Uses the TV's own copy of the
/// app's banner (or its icon), so it's always the real, current artwork.
/// If the app isn't installed, falls back to the service's logo from TMDB,
/// then to its name.
class PlusServiceLogo extends StatefulWidget {
  const PlusServiceLogo({
    super.key,
    required this.serviceName,
    this.showLabel = false,
  });

  final String serviceName;

  /// The whole logo with the service's name underneath, for Home's tiles.
  final bool showLabel;

  @override
  State<PlusServiceLogo> createState() => _PlusServiceLogoState();
}

class _Art {
  const _Art({this.png, this.url, this.banner = false});
  final Uint8List? png;
  final String? url;
  final bool banner;
}

class _PlusServiceLogoState extends State<PlusServiceLogo> {
  static const _channel = MethodChannel('org.moonfin.androidtv/platform');
  static final _cache = <String, Future<_Art?>>{};
  static Future<Map<int, String>>? _tmdbLogos;

  late Future<_Art?> _art;

  @override
  void initState() {
    super.initState();
    _art = _cache.putIfAbsent(widget.serviceName, () => _load(widget.serviceName));
  }

  static Future<_Art?> _load(String name) async {
    final service = plusStreamingServiceNamed(name);
    if (service == null) return null;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final r = await _channel.invokeMethod<Map<dynamic, dynamic>>(
          'lennyAppArt',
          {'packages': service.packages},
        );
        final png = r?['png'];
        if (png is Uint8List && png.isNotEmpty) {
          return _Art(png: png, banner: r?['kind'] == 'banner');
        }
      } catch (_) {}
    }
    try {
      _tmdbLogos ??= PlusTmdb.instance.providerLogos();
      final url = (await _tmdbLogos!)[service.tmdbProvider];
      if (url != null) return _Art(url: url);
    } catch (_) {
      _tmdbLogos = null;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Art?>(
      future: _art,
      builder: (context, snap) {
        final art = snap.data;
        if (art == null) {
          if (snap.connectionState != ConnectionState.done) {
            return const SizedBox.shrink();
          }
          final service = plusStreamingServiceNamed(widget.serviceName);
          return Center(
            child: Text(
              service == null ? widget.serviceName : plusServiceLabel(service),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
          );
        }
        final image = art.png != null
            ? Image.memory(
                art.png!,
                fit: !widget.showLabel && art.banner ? BoxFit.cover : BoxFit.contain,
                filterQuality: FilterQuality.medium,
                gaplessPlayback: true,
              )
            : Image.network(
                art.url!,
                fit: BoxFit.contain,
                errorBuilder: (c, e, s) => const SizedBox.shrink(),
              );
        if (widget.showLabel) {
          // Lenny: the full logo, never cropped, with the name underneath.
          final service = plusStreamingServiceNamed(widget.serviceName);
          return Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF2A2230), Color(0xFF1A1520)],
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Column(
              children: [
                Expanded(
                  child: Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(art.banner ? 6 : 12),
                      child: image,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  service == null ? widget.serviceName : plusServiceLabel(service),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          );
        }
        // A TV banner fills the tile like a launcher card; a square icon or
        // logo sits in the middle with room around it.
        if (art.banner) return SizedBox.expand(child: image);
        return Padding(
          padding: const EdgeInsets.all(18),
          child: Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: AspectRatio(aspectRatio: 1, child: image),
            ),
          ),
        );
      },
    );
  }
}
