import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'resident_app_bar.dart';
import 'resident_theme.dart';

/// Minimal choreographed splash overlay inspired by modern motion-first apps:
/// theme-aware canvas, rotating spring-in brand mark, horizontal wordmark
/// slide-in beside the mark, and a crisp fade-reveal into the workspace.
class HulamSplashOverlay extends StatefulWidget {
  const HulamSplashOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<HulamSplashOverlay> createState() => _HulamSplashOverlayState();
}

class _HulamSplashOverlayState extends State<HulamSplashOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _done = false;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1750),
    );
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _done = true);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      _done = true;
      return;
    }
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _interval(double start, double end, [Curve curve = Curves.easeOut]) {
    final t = ((_controller.value - start) / (end - start)).clamp(0.0, 1.0);
    return curve.transform(t);
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return widget.child;

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xff0e0e11) : Colors.white;
    final inkColor = isDark ? const Color(0xfff4f4f6) : const Color(0xff121c17);
    final mutedColor = isDark
        ? const Color(0xffa1a1aa)
        : const Color(0xff526058);

    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final markScale = _interval(0.0, 0.30, Curves.easeOutBack);
              final markOpacity = _interval(0.0, 0.16, Curves.easeOut);
              final markSpin = _interval(0.04, 0.36, Curves.easeOutCubic);

              final wordmarkReveal = _interval(0.32, 0.62, Curves.easeOutCubic);
              final subtitleOpacity = _interval(0.50, 0.70, Curves.easeOut);

              final exitT = _interval(0.80, 1.0, Curves.easeInOutCubic);
              final overlayOpacity = (1.0 - exitT).clamp(0.0, 1.0);
              final overlayScale = 1.0 + (exitT * 0.04);

              return BlockSemantics(
                blocking: exitT <= 0.4,
                child: IgnorePointer(
                  ignoring: exitT > 0.4,
                  child: Opacity(
                    opacity: overlayOpacity,
                    child: Transform.scale(
                      scale: overlayScale,
                      child: ColoredBox(
                        color: bgColor,
                        child: SafeArea(
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Opacity(
                                      opacity: markOpacity,
                                      child: Transform.scale(
                                        scale: 0.7 + (markScale * 0.3),
                                        child: Transform.rotate(
                                          angle:
                                              (1.0 - markSpin) * -math.pi * 0.5,
                                          child: const ResidentBrandMark(
                                            size: 54,
                                          ),
                                        ),
                                      ),
                                    ),
                                    ClipRect(
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        widthFactor: wordmarkReveal,
                                        child: Padding(
                                          padding: const EdgeInsets.only(
                                            left: HulamSpace.md,
                                          ),
                                          child: Opacity(
                                            opacity: wordmarkReveal,
                                            child: Transform.translate(
                                              offset: Offset(
                                                (1.0 - wordmarkReveal) * -12,
                                                0,
                                              ),
                                              child: Text(
                                                'HULAM',
                                                style: TextStyle(
                                                  color: inkColor,
                                                  fontSize: 32,
                                                  fontWeight: FontWeight.w900,
                                                  letterSpacing: 3.2,
                                                  height: 1.0,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: HulamSpace.md),
                                Opacity(
                                  opacity: subtitleOpacity,
                                  child: Text(
                                    'Barangay 10 · Tool Sharing',
                                    style: TextStyle(
                                      color: mutedColor,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      letterSpacing: 0.4,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
