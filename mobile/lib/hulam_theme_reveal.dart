import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'resident_theme.dart';

/// Wraps the root app so theme transitions animate with an expanding circular
/// reveal radiating from the toggle button's screen coordinates.
class HulamThemeRevealHost extends StatefulWidget {
  const HulamThemeRevealHost({super.key, required this.child});

  final Widget child;

  /// Switches the app [ThemeMode] with a circular reveal centered at [origin].
  /// Falls back cleanly to an instant switch when animations are disabled or
  /// when running without an active host.
  static Future<void> switchTheme(
    BuildContext context,
    ThemeMode nextMode, {
    Offset? origin,
  }) async {
    final host = context.findAncestorStateOfType<_HulamThemeRevealHostState>();
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (host == null || disableAnimations) {
      await setHulamThemeMode(nextMode);
      return;
    }
    await host._animateThemeSwitch(nextMode, origin: origin);
  }

  @override
  State<HulamThemeRevealHost> createState() => _HulamThemeRevealHostState();
}

class _HulamThemeRevealHostState extends State<HulamThemeRevealHost>
    with SingleTickerProviderStateMixin {
  final GlobalKey _boundaryKey = GlobalKey();
  late final AnimationController _controller;
  ui.Image? _previousFrame;
  Offset _revealOrigin = Offset.zero;
  bool _animating = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        final frame = _previousFrame;
        setState(() {
          _previousFrame = null;
          _animating = false;
        });
        frame?.dispose();
      }
    });
  }

  @override
  void dispose() {
    _previousFrame?.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _animateThemeSwitch(ThemeMode nextMode, {Offset? origin}) async {
    if (_animating) {
      await setHulamThemeMode(nextMode);
      return;
    }

    ui.Image? snapshot;
    final renderObject = _boundaryKey.currentContext?.findRenderObject();
    if (renderObject is RenderRepaintBoundary && renderObject.hasSize) {
      try {
        final dpr = View.of(context).devicePixelRatio;
        snapshot = await renderObject.toImage(pixelRatio: dpr.clamp(1.0, 2.5));
      } catch (_) {
        snapshot = null;
      }
    }

    if (!mounted) {
      snapshot?.dispose();
      return;
    }

    if (snapshot == null) {
      await setHulamThemeMode(nextMode);
      return;
    }

    final size = MediaQuery.sizeOf(context);
    final resolvedOrigin = origin ?? Offset(size.width - 36, 56);

    setState(() {
      _previousFrame?.dispose();
      _previousFrame = snapshot;
      _revealOrigin = resolvedOrigin;
      _animating = true;
    });

    await setHulamThemeMode(nextMode);
    if (!mounted) return;
    _controller.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final content = RepaintBoundary(key: _boundaryKey, child: widget.child);
    final frame = _previousFrame;
    if (!_animating || frame == null) return content;

    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        content,
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final progress = Curves.easeInOutCubic.transform(
                  _controller.value,
                );
                return ClipPath(
                  clipper: _InvertedCircleClipper(
                    center: _revealOrigin,
                    progress: progress,
                  ),
                  child: RawImage(
                    image: frame,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: double.infinity,
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _InvertedCircleClipper extends CustomClipper<Path> {
  const _InvertedCircleClipper({required this.center, required this.progress});

  final Offset center;
  final double progress;

  @override
  Path getClip(Size size) {
    final maxRadius = _maxDistanceToCorner(center, size);
    final radius = maxRadius * progress;
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: center, radius: radius));
  }

  static double _maxDistanceToCorner(Offset origin, Size size) {
    final dx = math.max(origin.dx, size.width - origin.dx);
    final dy = math.max(origin.dy, size.height - origin.dy);
    return math.sqrt(dx * dx + dy * dy);
  }

  @override
  bool shouldReclip(_InvertedCircleClipper oldClipper) =>
      oldClipper.progress != progress || oldClipper.center != center;
}

/// One-tap moon/sun button that toggles light and dark mode using
/// [HulamThemeRevealHost]'s expanding circular reveal animation.
class HulamThemeToggleButton extends StatelessWidget {
  const HulamThemeToggleButton({super.key});

  void _toggle(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final box = context.findRenderObject();
    Offset? origin;
    if (box is RenderBox && box.hasSize) {
      origin = box.localToGlobal(box.size.center(Offset.zero));
    }
    HulamThemeRevealHost.switchTheme(
      context,
      isDark ? ThemeMode.light : ThemeMode.dark,
      origin: origin,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final label = isDark ? 'Switch to light mode' : 'Switch to dark mode';

    return Tooltip(
      message: label,
      child: IconButton(
        onPressed: () => _toggle(context),
        icon: AnimatedSwitcher(
          duration: HulamMotion.of(context, HulamMotion.medium),
          transitionBuilder: (child, animation) => RotationTransition(
            turns: Tween<double>(begin: 0.75, end: 1.0).animate(animation),
            child: FadeTransition(
              opacity: animation,
              child: ScaleTransition(scale: animation, child: child),
            ),
          ),
          child: Icon(
            isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
            key: ValueKey(isDark),
            color: colors.onSurface,
            size: 22,
          ),
        ),
      ),
    );
  }
}

/// Interactive pull-chain / pull-cord theme switch that hangs from the top
/// edge. Dragging the pendant down stretches the beaded chain, fires a haptic
/// click at the threshold, triggers [HulamThemeRevealHost]'s circular reveal
/// from the knob, and springs back on release. Tapping also performs a quick
/// pull-and-click for accessibility.
class HulamPullCordSwitch extends StatefulWidget {
  const HulamPullCordSwitch({
    super.key,
    this.restLength = 34,
    this.triggerDistance = 34,
    this.maxPull = 76,
  });

  final double restLength;
  final double triggerDistance;
  final double maxPull;

  @override
  State<HulamPullCordSwitch> createState() => _HulamPullCordSwitchState();
}

class _HulamPullCordSwitchState extends State<HulamPullCordSwitch>
    with SingleTickerProviderStateMixin {
  final GlobalKey _knobKey = GlobalKey();
  late final AnimationController _springController;

  double _pullY = 0;
  double _pullX = 0;
  double _startPullY = 0;
  double _startPullX = 0;
  bool _triggeredInGesture = false;

  static const double _knobSize = 30;
  static const double _hitWidth = 56;

  @override
  void initState() {
    super.initState();
    _springController = AnimationController.unbounded(vsync: this)
      ..addListener(() {
        if (!mounted) return;
        final t = _springController.value;
        setState(() {
          _pullY = _startPullY * t;
          _pullX = _startPullX * t;
        });
      });
  }

  @override
  void dispose() {
    _springController.dispose();
    super.dispose();
  }

  Offset? _knobGlobalCenter() {
    final box = _knobKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      return box.localToGlobal(box.size.center(Offset.zero));
    }
    return null;
  }

  void _fireThemeSwitch() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    HapticFeedback.mediumImpact();
    HulamThemeRevealHost.switchTheme(
      context,
      isDark ? ThemeMode.light : ThemeMode.dark,
      origin: _knobGlobalCenter(),
    );
  }

  void _animateSpringBack() {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      setState(() {
        _pullY = 0;
        _pullX = 0;
      });
      return;
    }
    _startPullY = _pullY;
    _startPullX = _pullX;
    const spring = SpringDescription(mass: 1, stiffness: 320, damping: 14);
    final simulation = SpringSimulation(spring, 1.0, 0.0, 0.0);
    _springController.animateWith(simulation);
  }

  void _onPanStart(DragStartDetails details) {
    _springController.stop();
    _triggeredInGesture = false;
  }

  void _onPanUpdate(DragUpdateDetails details) {
    final nextRawY = (_pullY + details.delta.dy).clamp(
      0.0,
      widget.maxPull * 1.35,
    );
    // Gentle rubber-band damping past the trigger threshold.
    final dampedY = nextRawY <= widget.triggerDistance
        ? nextRawY
        : widget.triggerDistance + (nextRawY - widget.triggerDistance) * 0.55;
    final clampedY = dampedY.clamp(0.0, widget.maxPull);
    final clampedX = (_pullX + details.delta.dx * 0.45).clamp(-18.0, 18.0);

    setState(() {
      _pullY = clampedY;
      _pullX = clampedX;
    });

    if (!_triggeredInGesture && _pullY >= widget.triggerDistance) {
      _triggeredInGesture = true;
      _fireThemeSwitch();
    }
  }

  void _onPanEnd(DragEndDetails details) {
    _triggeredInGesture = false;
    _animateSpringBack();
  }

  void _onPanCancel() {
    _triggeredInGesture = false;
    _animateSpringBack();
  }

  Future<void> _onTap() async {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnimations) {
      _fireThemeSwitch();
      return;
    }
    _springController.stop();
    setState(() {
      _pullY = widget.triggerDistance + 6;
      _pullX = 0;
    });
    _fireThemeSwitch();
    await Future<void>.delayed(const Duration(milliseconds: 90));
    if (!mounted) return;
    _animateSpringBack();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final cordLength = widget.restLength + _pullY;
    final totalHeight = widget.restLength + widget.maxPull + _knobSize + 12;
    final armed = _pullY >= widget.triggerDistance * 0.85;

    final chainColor = isDark
        ? Colors.white.withValues(alpha: 0.55)
        : colors.onSurface.withValues(alpha: 0.45);
    final knobBg = isDark ? const Color(0xff26262e) : const Color(0xff18181c);
    final knobBorder = armed
        ? colors.primary
        : (isDark
              ? Colors.white.withValues(alpha: 0.22)
              : Colors.black.withValues(alpha: 0.14));
    final knobIconColor = isDark
        ? const Color(0xfffde68a)
        : const Color(0xfff4f4f6);

    final label = isDark
        ? 'Pull cord to switch to light mode'
        : 'Pull cord to switch to dark mode';

    return Semantics(
      button: true,
      label: label,
      hint: 'Pull down or tap to switch theme',
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: SizedBox(
          width: _hitWidth,
          height: totalHeight,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _onTap,
            onPanStart: _onPanStart,
            onPanUpdate: _onPanUpdate,
            onPanEnd: _onPanEnd,
            onPanCancel: _onPanCancel,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _PullChainPainter(
                      anchorX: _hitWidth / 2,
                      endOffset: Offset(_hitWidth / 2 + _pullX, cordLength),
                      chainColor: chainColor,
                    ),
                  ),
                ),
                Positioned(
                  left: (_hitWidth - _knobSize) / 2 + _pullX,
                  top: cordLength - 2,
                  child: AnimatedScale(
                    scale: armed ? 1.12 : 1.0,
                    duration: HulamMotion.of(context, HulamMotion.quick),
                    curve: Curves.easeOutBack,
                    child: Container(
                      key: _knobKey,
                      width: _knobSize,
                      height: _knobSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: knobBg,
                        border: Border.all(
                          color: knobBorder,
                          width: armed ? 2 : 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: armed
                                ? colors.primary.withValues(alpha: 0.35)
                                : Colors.black.withValues(
                                    alpha: isDark ? 0.45 : 0.22,
                                  ),
                            blurRadius: armed ? 14 : 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Center(
                        child: Icon(
                          isDark
                              ? Icons.light_mode_rounded
                              : Icons.dark_mode_rounded,
                          size: 16,
                          color: knobIconColor,
                        ),
                      ),
                    ),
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

class _PullChainPainter extends CustomPainter {
  const _PullChainPainter({
    required this.anchorX,
    required this.endOffset,
    required this.chainColor,
  });

  final double anchorX;
  final Offset endOffset;
  final Color chainColor;

  @override
  void paint(Canvas canvas, Size size) {
    final anchor = Offset(anchorX, 0);
    final control = Offset(
      anchorX + (endOffset.dx - anchorX) * 0.25,
      endOffset.dy * 0.55,
    );

    // Top mount cap
    final capPaint = Paint()..color = chainColor;
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromCenter(center: Offset(anchorX, 2), width: 14, height: 4),
        bottomLeft: const Radius.circular(3),
        bottomRight: const Radius.circular(3),
      ),
      capPaint,
    );

    // Thin connecting wire
    final linePaint = Paint()
      ..color = chainColor.withValues(alpha: 0.65)
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final path = Path()
      ..moveTo(anchor.dx, anchor.dy + 3)
      ..quadraticBezierTo(control.dx, control.dy, endOffset.dx, endOffset.dy);
    canvas.drawPath(path, linePaint);

    // Evenly spaced pull-chain beads along the curve
    final beadPaint = Paint()..color = chainColor;
    final length = (endOffset - anchor).distance;
    final beadCount = math.max(3, (length / 7.5).floor());
    for (var i = 1; i < beadCount; i++) {
      final t = i / beadCount;
      final inv = 1 - t;
      final x =
          inv * inv * anchor.dx +
          2 * inv * t * control.dx +
          t * t * endOffset.dx;
      final y =
          inv * inv * (anchor.dy + 3) +
          2 * inv * t * control.dy +
          t * t * endOffset.dy;
      canvas.drawCircle(Offset(x, y), 1.9, beadPaint);
    }
  }

  @override
  bool shouldRepaint(_PullChainPainter oldDelegate) =>
      oldDelegate.endOffset != endOffset ||
      oldDelegate.chainColor != chainColor ||
      oldDelegate.anchorX != anchorX;
}
