import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'resident_app_bar.dart';
import 'resident_theme.dart';

/// Choreographed opening animation portraying HULAM's community tool-sharing
/// story: radiating Barangay 10 community ripples, spring-in brand mark,
/// staggered wordmark, and the 3-pillar Share · Handover · Trust strip.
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

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2100),
    );
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _done = true);
      }
    });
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

    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final exitT = _interval(0.82, 1.0, Curves.easeInOutCubic);
              final overlayOpacity = 1.0 - exitT;
              final overlayScale = 1.0 + (exitT * 0.05);

              final logoScale = _interval(0.05, 0.36, Curves.easeOutBack);
              final logoOpacity = _interval(0.04, 0.22, Curves.easeOut);
              final wordmarkT = _interval(0.24, 0.50, Curves.easeOutCubic);
              final subtitleT = _interval(0.36, 0.58, Curves.easeOutCubic);

              final pillar1 = _interval(0.44, 0.64, Curves.easeOutBack);
              final pillar2 = _interval(0.52, 0.72, Curves.easeOutBack);
              final pillar3 = _interval(0.60, 0.80, Curves.easeOutBack);

              final progressT = _interval(0.18, 0.80, Curves.easeInOut);

              return IgnorePointer(
                ignoring: exitT > 0.5,
                child: Opacity(
                  opacity: overlayOpacity.clamp(0.0, 1.0),
                  child: Transform.scale(
                    scale: overlayScale,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xff0d231b),
                            Color(0xff193e31),
                            Color(0xff112b22),
                          ],
                        ),
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _CommunityRipplePainter(
                                progress: _controller.value,
                              ),
                            ),
                          ),
                          SafeArea(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: HulamSpace.xl,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Spacer(flex: 3),
                                  // Glowing Brand Mark
                                  Opacity(
                                    opacity: logoOpacity,
                                    child: Transform.scale(
                                      scale: 0.65 + (logoScale * 0.35),
                                      child: Container(
                                        padding: const EdgeInsets.all(14),
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          boxShadow: [
                                            BoxShadow(
                                              color: const Color(0xff5cd6a9)
                                                  .withValues(alpha: 0.24),
                                              blurRadius: 36,
                                              spreadRadius: 6,
                                            ),
                                          ],
                                        ),
                                        child: const ResidentBrandMark(
                                          size: 84,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: HulamSpace.lg),
                                  // Wordmark
                                  Opacity(
                                    opacity: wordmarkT,
                                    child: Transform.translate(
                                      offset: Offset(0, (1 - wordmarkT) * 18),
                                      child: const Text(
                                        'HULAM',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 34,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 4.5,
                                          decoration: TextDecoration.none,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Opacity(
                                    opacity: subtitleT,
                                    child: Transform.translate(
                                      offset: Offset(0, (1 - subtitleT) * 12),
                                      child: const Text(
                                        'BARANGAY 10 · COMMUNITY TOOL SHARING',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: Color(0xffb7d8c9),
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 1.8,
                                          decoration: TextDecoration.none,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: HulamSpace.xxl),
                                  // 3-Pillar Story Strip: Share · Handover · Trust
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      _PillarBadge(
                                        icon: Icons.handyman_rounded,
                                        label: 'Share',
                                        t: pillar1,
                                      ),
                                      const SizedBox(width: 12),
                                      _PillarBadge(
                                        icon: Icons.handshake_rounded,
                                        label: 'Handover',
                                        t: pillar2,
                                      ),
                                      const SizedBox(width: 12),
                                      _PillarBadge(
                                        icon: Icons.verified_user_rounded,
                                        label: 'Trust',
                                        t: pillar3,
                                      ),
                                    ],
                                  ),
                                  const Spacer(flex: 3),
                                  // Sleek progress bar
                                  SizedBox(
                                    width: 150,
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(999),
                                      child: LinearProgressIndicator(
                                        value: progressT,
                                        minHeight: 3.5,
                                        backgroundColor: Colors.white
                                            .withValues(alpha: 0.14),
                                        valueColor:
                                            const AlwaysStoppedAnimation<Color>(
                                              Color(0xff7ce3bc),
                                            ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: HulamSpace.xl),
                                ],
                              ),
                            ),
                          ),
                        ],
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

class _PillarBadge extends StatelessWidget {
  const _PillarBadge({
    required this.icon,
    required this.label,
    required this.t,
  });

  final IconData icon;
  final String label;
  final double t;

  @override
  Widget build(BuildContext context) {
    final clamped = t.clamp(0.0, 1.0);
    return Opacity(
      opacity: clamped,
      child: Transform.translate(
        offset: Offset(0, (1 - clamped) * 16),
        child: Transform.scale(
          scale: 0.8 + (t * 0.2),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: const Color(0xff8be8c5)),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                    decoration: TextDecoration.none,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CommunityRipplePainter extends CustomPainter {
  const _CommunityRipplePainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.43);
    final maxRadius = math.max(size.width, size.height) * 0.58;

    for (var i = 0; i < 3; i++) {
      final ringProgress = ((progress * 1.15) - (i * 0.22)).clamp(0.0, 1.0);
      if (ringProgress <= 0) continue;
      final radius =
          44 + (Curves.easeOutCubic.transform(ringProgress) * maxRadius);
      final opacity = (1.0 - ringProgress) * 0.16;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = const Color(0xff7ce3bc).withValues(alpha: opacity);
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(_CommunityRipplePainter oldDelegate) =>
      oldDelegate.progress != progress;
}
