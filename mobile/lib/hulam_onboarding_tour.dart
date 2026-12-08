import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'resident_theme.dart';

String _tourPrefKey(String userId) => 'hulam_onboarding_tour_v1_seen_$userId';

/// Returns whether [userId] has already seen or skipped the first-time app tour.
///
/// Defaults to `true` when [SharedPreferences] is unavailable (such as in
/// headless widget tests without mocked preferences) so existing tests do not
/// unexpectedly open the overlay.
Future<bool> hasCompletedHulamOnboardingTour(String userId) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_tourPrefKey(userId)) ?? false;
  } catch (_) {
    return true;
  }
}

/// Persists that [userId] has completed or skipped the onboarding tour.
Future<void> markHulamOnboardingTourCompleted(String userId) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_tourPrefKey(userId), true);
  } catch (_) {
    // Ignore when platform channels are unavailable.
  }
}

/// Clears the onboarding tour completion flag for [userId].
Future<void> resetHulamOnboardingTour(String userId) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tourPrefKey(userId));
  } catch (_) {
    // Ignore when platform channels are unavailable.
  }
}

/// A single highlighted step in [HulamSpotlightTourOverlay].
@immutable
class HulamTourStep {
  const HulamTourStep({
    required this.targetKey,
    required this.title,
    required this.description,
    required this.icon,
    this.spotlightPadding = const EdgeInsets.all(6),
    this.spotlightRadius = HulamRadius.lg,
  });

  final GlobalKey targetKey;
  final String title;
  final String description;
  final IconData icon;
  final EdgeInsets spotlightPadding;
  final double spotlightRadius;
}

/// Interactive spotlight coach-mark overlay that highlights key UI controls
/// one step at a time with Skip, Back, Next, and Get started actions.
class HulamSpotlightTourOverlay extends StatefulWidget {
  const HulamSpotlightTourOverlay({
    super.key,
    required this.steps,
    required this.onComplete,
    required this.onSkip,
  });

  final List<HulamTourStep> steps;
  final VoidCallback onComplete;
  final VoidCallback onSkip;

  @override
  State<HulamSpotlightTourOverlay> createState() =>
      _HulamSpotlightTourOverlayState();
}

class _HulamSpotlightTourOverlayState extends State<HulamSpotlightTourOverlay>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  Animation<Rect?>? _rectAnimation;
  Rect? _currentRect;
  Rect? _targetRect;
  int _stepIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AnimationController(vsync: this, duration: HulamMotion.slow);
    _controller.addListener(() {
      if (!mounted) return;
      setState(() {
        _currentRect = _rectAnimation?.value ?? _targetRect;
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _measureCurrentStep(animate: false);
    });
  }

  @override
  void didUpdateWidget(covariant HulamSpotlightTourOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.steps.isEmpty) return;
    if (_stepIndex >= widget.steps.length) {
      _stepIndex = widget.steps.length - 1;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _measureCurrentStep(animate: false);
    });
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _measureCurrentStep(animate: false);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  Rect? _computeTargetRect(HulamTourStep step) {
    final overlayBox = context.findRenderObject() as RenderBox?;
    final targetContext = step.targetKey.currentContext;
    final targetBox = targetContext?.findRenderObject() as RenderBox?;
    if (overlayBox == null ||
        !overlayBox.hasSize ||
        targetBox == null ||
        !targetBox.attached ||
        !targetBox.hasSize) {
      return null;
    }

    final topLeft = targetBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    final rawRect = topLeft & targetBox.size;
    final padded = step.spotlightPadding.inflateRect(rawRect);
    final bounds = Offset.zero & overlayBox.size;
    final clamped = Rect.fromLTRB(
      padded.left.clamp(bounds.left, bounds.right),
      padded.top.clamp(bounds.top, bounds.bottom),
      padded.right.clamp(bounds.left, bounds.right),
      padded.bottom.clamp(bounds.top, bounds.bottom),
    );
    if (clamped.width <= 0 || clamped.height <= 0) return null;
    return clamped;
  }

  void _measureCurrentStep({required bool animate}) {
    if (widget.steps.isEmpty) return;
    final step = widget.steps[_stepIndex];
    final nextRect = _computeTargetRect(step);
    final duration = HulamMotion.of(context, HulamMotion.slow);

    if (!animate ||
        duration == Duration.zero ||
        _currentRect == null ||
        nextRect == null) {
      _controller.stop();
      setState(() {
        _targetRect = nextRect;
        _currentRect = nextRect;
        _rectAnimation = null;
      });
      return;
    }

    _controller.duration = duration;
    _rectAnimation = RectTween(
      begin: _currentRect,
      end: nextRect,
    ).animate(CurvedAnimation(parent: _controller, curve: HulamMotion.smooth));
    _targetRect = nextRect;
    _controller.forward(from: 0);
  }

  void _goToStep(int nextIndex) {
    if (nextIndex < 0 || nextIndex >= widget.steps.length) return;
    setState(() => _stepIndex = nextIndex);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _measureCurrentStep(animate: true);
    });
  }

  void _handleNext() {
    if (_stepIndex + 1 >= widget.steps.length) {
      widget.onComplete();
    } else {
      _goToStep(_stepIndex + 1);
    }
  }

  void _handleBack() {
    if (_stepIndex > 0) {
      _goToStep(_stepIndex - 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.steps.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final safePadding = media.padding;
    final step = widget.steps[_stepIndex];
    final spotlight = _currentRect;
    final scrimColor = Colors.black.withValues(alpha: isDark ? 0.72 : 0.62);
    final ringColor = isDark
        ? hulamEmeraldDark
        : Colors.white.withValues(alpha: 0.9);

    return BlockSemantics(
      blocking: true,
      child: Semantics(
        scopesRoute: true,
        explicitChildNodes: true,
        container: true,
        label:
            'HULAM app guide, step ${_stepIndex + 1} of ${widget.steps.length}',
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            final horizontalMargin = HulamSpace.lg;
            final maxCardWidth = (size.width - horizontalMargin * 2).clamp(
              200.0,
              420.0,
            );
            final cardLeft = ((size.width - maxCardWidth) / 2).clamp(
              horizontalMargin,
              (size.width - horizontalMargin - maxCardWidth).clamp(
                horizontalMargin,
                size.width,
              ),
            );

            final safeTop = safePadding.top + HulamSpace.lg;
            final safeBottom = size.height - safePadding.bottom - HulamSpace.lg;
            const caretHeight = 10.0;
            const cardGap = HulamSpace.md;
            final textScale = media.textScaler.scale(1);
            final neededSpace = (260.0 * textScale.clamp(1.0, 1.5)).clamp(
              260.0,
              420.0,
            );

            bool? placeBelow;
            if (spotlight != null) {
              final spaceBelow = safeBottom - spotlight.bottom - cardGap;
              final spaceAbove = spotlight.top - safeTop - cardGap;
              if (spaceBelow >= neededSpace) {
                placeBelow = true;
              } else if (spaceAbove >= neededSpace) {
                placeBelow = false;
              } else {
                placeBelow = null;
              }
            }

            double maxCardHeight;
            if (spotlight == null || placeBelow == null) {
              maxCardHeight = (safeBottom - safeTop).clamp(160.0, size.height);
            } else if (placeBelow) {
              maxCardHeight =
                  (safeBottom - (spotlight.bottom + cardGap) - caretHeight)
                      .clamp(160.0, size.height);
            } else {
              maxCardHeight =
                  ((spotlight.top - cardGap) - safeTop - caretHeight).clamp(
                    160.0,
                    size.height,
                  );
            }

            double? caretOffsetInCard;
            if (spotlight != null) {
              final targetCenterX = spotlight.center.dx;
              caretOffsetInCard = (targetCenterX - cardLeft).clamp(
                28.0,
                maxCardWidth - 28.0,
              );
            }

            final cardWidget = _TourTooltipCard(
              step: step,
              stepIndex: _stepIndex,
              totalSteps: widget.steps.length,
              maxWidth: maxCardWidth,
              maxHeight: maxCardHeight,
              caretDirection: spotlight == null || placeBelow == null
                  ? _CaretDirection.none
                  : (placeBelow ? _CaretDirection.up : _CaretDirection.down),
              caretCenterX: caretOffsetInCard,
              onSkip: widget.onSkip,
              onBack: _stepIndex > 0 ? _handleBack : null,
              onNext: _handleNext,
            );

            Widget positionedCard;
            if (spotlight == null || placeBelow == null) {
              positionedCard = Positioned.fill(
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(HulamSpace.lg),
                    child: Center(child: cardWidget),
                  ),
                ),
              );
            } else if (placeBelow) {
              final top = (spotlight.bottom + cardGap).clamp(
                safeTop,
                (safeBottom - 160.0).clamp(safeTop, safeBottom),
              );
              positionedCard = Positioned(
                left: cardLeft,
                top: top,
                width: maxCardWidth,
                child: cardWidget,
              );
            } else {
              final bottom = (size.height - spotlight.top + cardGap).clamp(
                safePadding.bottom + HulamSpace.lg,
                (size.height - safeTop - 160.0).clamp(
                  safePadding.bottom + HulamSpace.lg,
                  size.height,
                ),
              );
              positionedCard = Positioned(
                left: cardLeft,
                bottom: bottom,
                width: maxCardWidth,
                child: cardWidget,
              );
            }

            return Stack(
              children: [
                Positioned.fill(
                  child: ExcludeSemantics(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {},
                      child: CustomPaint(
                        painter: _SpotlightScrimPainter(
                          spotlightRect: spotlight,
                          spotlightRadius: step.spotlightRadius,
                          scrimColor: scrimColor,
                          ringColor: ringColor,
                        ),
                      ),
                    ),
                  ),
                ),
                positionedCard,
              ],
            );
          },
        ),
      ),
    );
  }
}

enum _CaretDirection { none, up, down }

class _SpotlightScrimPainter extends CustomPainter {
  const _SpotlightScrimPainter({
    required this.spotlightRect,
    required this.spotlightRadius,
    required this.scrimColor,
    required this.ringColor,
  });

  final Rect? spotlightRect;
  final double spotlightRadius;
  final Color scrimColor;
  final Color ringColor;

  @override
  void paint(Canvas canvas, Size size) {
    final fullRect = Offset.zero & size;
    final path = Path()..addRect(fullRect);

    final target = spotlightRect;
    if (target != null) {
      final rrect = RRect.fromRectAndRadius(
        target,
        Radius.circular(spotlightRadius),
      );
      path.addRRect(rrect);
      path.fillType = PathFillType.evenOdd;
      canvas.drawPath(path, Paint()..color = scrimColor);

      final ringPaint = Paint()
        ..color = ringColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.drawRRect(rrect, ringPaint);
    } else {
      canvas.drawPath(path, Paint()..color = scrimColor);
    }
  }

  @override
  bool shouldRepaint(covariant _SpotlightScrimPainter oldDelegate) =>
      oldDelegate.spotlightRect != spotlightRect ||
      oldDelegate.spotlightRadius != spotlightRadius ||
      oldDelegate.scrimColor != scrimColor ||
      oldDelegate.ringColor != ringColor;
}

class _TourTooltipCard extends StatelessWidget {
  const _TourTooltipCard({
    required this.step,
    required this.stepIndex,
    required this.totalSteps,
    required this.maxWidth,
    required this.maxHeight,
    required this.caretDirection,
    required this.caretCenterX,
    required this.onSkip,
    required this.onBack,
    required this.onNext,
  });

  final HulamTourStep step;
  final int stepIndex;
  final int totalSteps;
  final double maxWidth;
  final double maxHeight;
  final _CaretDirection caretDirection;
  final double? caretCenterX;
  final VoidCallback onSkip;
  final VoidCallback? onBack;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isLast = stepIndex + 1 >= totalSteps;
    final cardBg = colors.surface;
    final cardBorder = colors.outlineVariant.withValues(
      alpha: isDark ? 0.9 : 0.85,
    );
    final motionDuration = HulamMotion.of(context, HulamMotion.quick);

    final caret = caretDirection != _CaretDirection.none && caretCenterX != null
        ? SizedBox(
            width: maxWidth,
            height: 10,
            child: CustomPaint(
              painter: _CaretPainter(
                direction: caretDirection,
                centerX: caretCenterX!,
                fillColor: cardBg,
                borderColor: cardBorder,
              ),
            ),
          )
        : null;

    final cardBody = Container(
      width: maxWidth,
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(HulamRadius.lg),
        border: Border.all(color: cardBorder),
        boxShadow: HulamShadows.floating(colors),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          HulamSpace.lg,
          HulamSpace.md,
          HulamSpace.md,
          HulamSpace.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(HulamRadius.md),
                  ),
                  child: Icon(step.icon, size: 20, color: colors.primary),
                ),
                const SizedBox(width: HulamSpace.sm),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: HulamSpace.sm + 2,
                      vertical: HulamSpace.xs,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(HulamRadius.pill),
                    ),
                    child: Text(
                      'Step ${stepIndex + 1} of $totalSteps',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onPrimaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: onSkip,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: HulamSpace.md,
                    ),
                  ),
                  child: const Text('Skip'),
                ),
              ],
            ),
            const SizedBox(height: HulamSpace.sm),
            Text(
              step.title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: colors.onSurface,
              ),
            ),
            const SizedBox(height: HulamSpace.xs),
            Text(
              step.description,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: HulamSpace.md),
            LayoutBuilder(
              builder: (context, footerConstraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(1);
                final dots = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < totalSteps; i++)
                      AnimatedContainer(
                        duration: motionDuration,
                        curve: Curves.easeOutCubic,
                        margin: const EdgeInsets.only(right: 6),
                        width: i == stepIndex ? 18 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: i == stepIndex
                              ? colors.primary
                              : colors.outlineVariant,
                          borderRadius: BorderRadius.circular(HulamRadius.pill),
                        ),
                      ),
                  ],
                );
                final actions = Wrap(
                  spacing: HulamSpace.xs,
                  runSpacing: HulamSpace.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (onBack != null)
                      TextButton(
                        onPressed: onBack,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(
                            horizontal: HulamSpace.md,
                          ),
                        ),
                        child: const Text('Back'),
                      ),
                    FilledButton(
                      onPressed: onNext,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: HulamSpace.lg,
                        ),
                      ),
                      child: Text(isLast ? 'Get started' : 'Next'),
                    ),
                  ],
                );

                if (textScale >= 1.25 || footerConstraints.maxWidth < 260) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      dots,
                      const SizedBox(height: HulamSpace.sm),
                      Align(alignment: Alignment.centerRight, child: actions),
                    ],
                  );
                }

                return Row(children: [dots, const Spacer(), actions]);
              },
            ),
          ],
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (caret != null && caretDirection == _CaretDirection.up) caret,
        cardBody,
        if (caret != null && caretDirection == _CaretDirection.down) caret,
      ],
    );
  }
}

class _CaretPainter extends CustomPainter {
  const _CaretPainter({
    required this.direction,
    required this.centerX,
    required this.fillColor,
    required this.borderColor,
  });

  final _CaretDirection direction;
  final double centerX;
  final Color fillColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    const halfBase = 9.0;
    final path = Path();
    if (direction == _CaretDirection.up) {
      path.moveTo(centerX - halfBase, size.height + 1);
      path.lineTo(centerX, 0);
      path.lineTo(centerX + halfBase, size.height + 1);
    } else {
      path.moveTo(centerX - halfBase, -1);
      path.lineTo(centerX, size.height);
      path.lineTo(centerX + halfBase, -1);
    }
    path.close();

    canvas.drawPath(path, Paint()..color = fillColor);

    final edgePath = Path();
    if (direction == _CaretDirection.up) {
      edgePath.moveTo(centerX - halfBase, size.height);
      edgePath.lineTo(centerX, 0);
      edgePath.lineTo(centerX + halfBase, size.height);
    } else {
      edgePath.moveTo(centerX - halfBase, 0);
      edgePath.lineTo(centerX, size.height);
      edgePath.lineTo(centerX + halfBase, 0);
    }
    canvas.drawPath(
      edgePath,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant _CaretPainter oldDelegate) =>
      oldDelegate.direction != direction ||
      oldDelegate.centerX != centerX ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.borderColor != borderColor;
}
