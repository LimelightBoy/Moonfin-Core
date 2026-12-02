import 'package:flutter/material.dart';
import '../../../data/services/plus_startup.dart';

/// Lenny: the black loading screen with the title's logo, shown while a film,
/// episode or channel starts. Falls back to the title in big lettering when
/// there's no logo picture.
class PlusLoadingSplash extends StatefulWidget {
  const PlusLoadingSplash({
    super.key,
    required this.title,
    required this.kicker,
    required this.label,
    this.logoUrl,
    this.footer,
  });

  final String title;

  /// The small spaced-out line above, like "FILM · 2000".
  final String kicker;

  /// "Loading video…", or "Matching 24Hz" while the TV switches.
  final String label;
  final String? logoUrl;
  final String? footer;

  @override
  State<PlusLoadingSplash> createState() => _PlusLoadingSplashState();
}

class _PlusLoadingSplashState extends State<PlusLoadingSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  Widget _lettering(double size) {
    return ShaderMask(
      shaderCallback: (rect) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFFE3BF), Color(0xFFA06CF0), Color(0xFF8A4A18)],
      ).createShader(rect),
      child: Text(
        widget.title.toUpperCase(),
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: Colors.white,
          fontSize: size,
          fontWeight: FontWeight.w900,
          letterSpacing: 4,
          height: 1,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final logoWidth = (width * 0.5).clamp(220.0, 760.0);
    final letterSize = (width / 12).clamp(36.0, 120.0);
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 48),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.kicker.toUpperCase(),
                    style: const TextStyle(
                      color: Color(0xFF9A9A9A),
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 6,
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: logoWidth,
                    child: widget.logoUrl == null
                        ? _lettering(letterSize)
                        : Image.network(
                            widget.logoUrl!,
                            height: letterSize * 1.4,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => _lettering(letterSize),
                          ),
                  ),
                  const SizedBox(height: 30),
                  SizedBox(
                    width: (logoWidth * 0.8).clamp(200.0, 520.0),
                    height: 3,
                    child: AnimatedBuilder(
                      animation: _sweep,
                      builder: (context, _) => DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(2),
                          gradient: LinearGradient(
                            begin: Alignment(-3 + _sweep.value * 6 - 1, 0),
                            end: Alignment(-3 + _sweep.value * 6 + 1, 0),
                            colors: const [
                              Color(0x1FFFFFFF),
                              Colors.white,
                              Color(0x1FFFFFFF),
                            ],
                            tileMode: TileMode.clamp,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    widget.label,
                    style: const TextStyle(
                      color: Color(0xFFD6D6D6),
                      fontSize: 18,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (widget.footer != null)
            Positioned(
              left: 40,
              bottom: 30,
              child: Text(
                widget.footer!,
                style: const TextStyle(color: Color(0xFF8A8A8A), fontSize: 13),
              ),
            ),
        ],
      ),
    );
  }
}

/// Lenny: the slim notice at the top while the app first opens, saying what
/// is loading with a progress bar. Gone once Home has fully loaded; never
/// shown when starting a show.
class PlusStartupBar extends StatelessWidget {
  const PlusStartupBar({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([PlusStartup.status, PlusStartup.notice]),
      builder: (context, _) {
        final startup = PlusStartup.status.value;
        final status = startup ?? PlusStartup.notice.value;
        return Positioned(
          top: 14,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0, -0.6),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: status == null
                    ? const SizedBox.shrink(key: ValueKey('none'))
                    : Container(
                        key: const ValueKey('bar'),
                        width: 340,
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                        decoration: BoxDecoration(
                          color: const Color(0xE61B1622),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0x33FFFFFF)),
                          boxShadow: const [
                            BoxShadow(color: Color(0x66000000), blurRadius: 16),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              status.$1,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.none,
                              ),
                            ),
                            if (status.$2 != null) const SizedBox(height: 8),
                            if (status.$2 != null)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: TweenAnimationBuilder<double>(
                                tween: Tween<double>(end: (status.$2 ?? 0).clamp(0, 1).toDouble()),
                                duration: const Duration(milliseconds: 400),
                                builder: (context, v, _) =>
                                    LinearProgressIndicator(
                                      value: v,
                                      minHeight: 4,
                                      color: const Color(0xFFA06CF0),
                                      backgroundColor: const Color(0x33FFFFFF),
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
            ),
          ),
        );
      },
    );
  }
}
