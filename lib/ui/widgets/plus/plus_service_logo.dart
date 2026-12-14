import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/services/plus_streaming.dart';
import '../../../data/services/plus_tmdb.dart';
import '../../../data/services/plus_websites.dart';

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
          {'packages': await plusServicePackages(service)},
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
          // Lenny: the logo fills the tile, with the name in a strip under it.
          final service = plusStreamingServiceNamed(widget.serviceName);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: art.banner
                    ? SizedBox.expand(
                        child: art.png != null
                            ? Image.memory(
                                art.png!,
                                fit: BoxFit.cover,
                                filterQuality: FilterQuality.medium,
                                gaplessPlayback: true,
                              )
                            : image,
                      )
                    : Padding(
                        padding: const EdgeInsets.all(4),
                        child: SizedBox.expand(
                          child: FittedBox(
                            fit: BoxFit.contain,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: SizedBox(width: 256, height: 256, child: image),
                            ),
                          ),
                        ),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
                child: Text(
                  service == null ? widget.serviceName : plusServiceLabel(service),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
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


/// Lenny: the small square in a card's bottom-right corner that says where a
/// title plays from, like Game Pass on an Xbox. A service's logo; for a title
/// saved from a website (or with no service), the UK service TMDB says it's
/// on, such as Prime Video; and only when there isn't one, the site's own
/// logo or a globe.
class PlusCornerBadge extends StatelessWidget {
  const PlusCornerBadge({
    super.key,
    this.serviceName,
    this.web = false,
    this.siteUrl,
    this.title,
    this.show = false,
    this.year,
  });

  final String? serviceName;
  final bool web;

  /// Lenny: the page a title was saved from, for its site's own logo.
  final String? siteUrl;

  /// The title, to look up which UK service it's on when it has none.
  final String? title;
  final bool show;
  final int? year;

  static final _found = <String, Future<String?>>{};

  @override
  Widget build(BuildContext context) {
    Widget inner;
    if (!web && serviceName != null) {
      inner = _SmallServiceIcon(serviceName: serviceName!);
    } else if (title != null && title!.isNotEmpty) {
      final key = '$show|${title!.toLowerCase()}|$year';
      final lookup = _found.putIfAbsent(
        key,
        () => PlusTmdb.instance
            .ukServiceFor(title!, show: show, year: year)
            .catchError((Object _) => null),
      );
      inner = FutureBuilder<String?>(
        future: lookup,
        builder: (context, snap) {
          final found = snap.data;
          if (found != null) return _SmallServiceIcon(serviceName: found);
          if (snap.connectionState != ConnectionState.done) {
            return const SizedBox.shrink();
          }
          return _siteIcon(siteUrl);
        },
      );
    } else {
      inner = _siteIcon(siteUrl);
    }
    return IgnorePointer(
      child: Container(
        width: 36,
        height: 36,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: const Color(0xE6101418),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: Colors.white24),
          boxShadow: const [
            BoxShadow(color: Colors.black54, blurRadius: 6),
          ],
        ),
        child: inner,
      ),
    );
  }
}


Widget _globe() =>
    const Icon(Icons.public_rounded, color: Colors.white, size: 22);

Widget _siteIcon(String? siteUrl) {
  final logo = siteUrl == null ? null : PlusSiteLogos.logoFor(siteUrl);
  if (logo == null) return _globe();
  return Padding(
    padding: const EdgeInsets.all(4),
    child: Image.network(
      logo,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => _globe(),
    ),
  );
}

/// Lenny: a website's tile on Home, with the site's own logo on a dark
/// panel like the streaming apps'.
class PlusSiteTile extends StatelessWidget {
  const PlusSiteTile({super.key, required this.url, required this.name});

  final String url;
  final String name;

  @override
  Widget build(BuildContext context) {
    final logo = PlusSiteLogos.logoFor(url);
    final fallback = Center(
      child: Text(
        name,
        textAlign: TextAlign.center,
        maxLines: 2,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 22,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
    return ColoredBox(
      color: const Color(0xFF151B21),
      child: logo == null
          ? fallback
          : Center(
              child: FractionallySizedBox(
                widthFactor: 0.5,
                heightFactor: 0.6,
                child: Image.network(
                  logo,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, _, _) => fallback,
                ),
              ),
            ),
    );
  }
}

/// The service's small square icon (Netflix's "N", Prime's compact mark), as
/// TMDB has it, filling the badge; the app's own art when TMDB can't say.
class _SmallServiceIcon extends StatelessWidget {
  const _SmallServiceIcon({required this.serviceName});

  final String serviceName;

  static Future<Map<int, String>>? _logos;

  @override
  Widget build(BuildContext context) {
    final service = plusStreamingServiceNamed(serviceName);
    if (service == null) return PlusServiceLogo(serviceName: serviceName);
    final logos = _logos ??= PlusTmdb.instance
        .providerLogos()
        .then((m) => m.isEmpty ? (throw StateError('none')) : m)
        .catchError((Object _) {
          _logos = null;
          return <int, String>{};
        });
    return FutureBuilder<Map<int, String>>(
      future: logos,
      builder: (context, snap) {
        final url = snap.data?[service.tmdbProvider];
        if (url == null) {
          return snap.connectionState == ConnectionState.done
              ? FittedBox(child: PlusServiceLogo(serviceName: serviceName))
              : const SizedBox.shrink();
        }
        return Image.network(
          url,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) =>
              FittedBox(child: PlusServiceLogo(serviceName: serviceName)),
        );
      },
    );
  }
}


/// Lenny: the Live TV tile's logo, a red "on air" dot beside a bold LIVE
/// and a lighter TV, on a deep teal-to-black panel, so it sits alongside the
/// streaming apps' own logos.
class PlusLiveTvLogo extends StatelessWidget {
  const PlusLiveTvLogo({super.key});

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF14323C), Color(0xFF070C10)],
      ),
    ),
    child: Center(
      child: FractionallySizedBox(
        widthFactor: 0.72,
        heightFactor: 0.5,
        child: FittedBox(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 22,
                height: 22,
                decoration: const BoxDecoration(
                  color: Color(0xFFFF3B3B),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(color: Color(0xAAFF3B3B), blurRadius: 14, spreadRadius: 2),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              const Text(
                'LIVE',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 44,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1,
                  height: 1,
                ),
              ),
              const SizedBox(width: 6),
              const Text(
                'TV',
                style: TextStyle(
                  color: Color(0xFF7FD6E8),
                  fontSize: 44,
                  fontWeight: FontWeight.w300,
                  letterSpacing: 1,
                  height: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
