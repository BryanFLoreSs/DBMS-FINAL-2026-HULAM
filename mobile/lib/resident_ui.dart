import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'resident_theme.dart';

/// A small status label with an icon, so meaning never depends on color alone.
class HulamStatusChip extends StatelessWidget {
  const HulamStatusChip({
    super.key,
    required this.label,
    this.tone = HulamTone.neutral,
    this.icon,
  });

  final String label;
  final HulamTone tone;
  final IconData? icon;

  static IconData defaultIcon(HulamTone tone) => switch (tone) {
    HulamTone.neutral => Icons.circle_outlined,
    HulamTone.success => Icons.check_circle_outline,
    HulamTone.attention => Icons.schedule,
    HulamTone.danger => Icons.error_outline,
    HulamTone.info => Icons.info_outline,
  };

  @override
  Widget build(BuildContext context) {
    final status = HulamStatusColors.of(context);
    final foreground = status.foreground[tone]!;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: status.background[tone],
        borderRadius: BorderRadius.circular(HulamRadius.pill),
        border: Border.all(color: foreground.withValues(alpha: 0.16)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: HulamSpace.sm + 2,
          vertical: 4,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon ?? defaultIcon(tone), size: 14, color: foreground),
            const SizedBox(width: HulamSpace.xs + 1),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium
                    ?.copyWith(color: foreground, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A centered empty, error, or info state with an optional action.
class HulamStateMessage extends StatelessWidget {
  const HulamStateMessage({
    super.key,
    required this.icon,
    required this.message,
    this.title,
    this.actionLabel,
    this.onAction,
    this.tone = HulamTone.neutral,
  });

  final IconData icon;
  final String? title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final HulamTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = HulamStatusColors.of(context);
    final content = Padding(
      padding: const EdgeInsets.all(HulamSpace.xl),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Semantics(
          liveRegion: tone == HulamTone.danger,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: status.background[tone],
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: status.foreground[tone]!.withValues(alpha: 0.16),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(HulamSpace.lg),
                  child: Icon(icon, size: 32, color: status.foreground[tone]),
                ),
              ),
              const SizedBox(height: HulamSpace.lg),
              if (title case final title?) ...[
                Text(
                  title,
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: HulamSpace.xs),
              ],
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (actionLabel case final label? when onAction != null) ...[
                const SizedBox(height: HulamSpace.lg),
                OutlinedButton(onPressed: onAction, child: Text(label)),
              ],
            ],
          ),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.hasBoundedHeight
          ? Center(child: SingleChildScrollView(child: content))
          : Center(child: content),
    );
  }
}

/// A section heading used inside scrolling screens.
class HulamSectionHeader extends StatelessWidget {
  const HulamSectionHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final heading = Semantics(
      header: true,
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
    );
    if (trailing == null) {
      return Padding(
        padding: const EdgeInsets.only(
          top: HulamSpace.lg,
          bottom: HulamSpace.sm,
        ),
        child: heading,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: HulamSpace.lg, bottom: HulamSpace.sm),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stack =
              MediaQuery.textScalerOf(context).scale(1) >= 1.35 ||
              constraints.maxWidth < 280;
          if (stack) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                heading,
                const SizedBox(height: HulamSpace.sm),
                trailing!,
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: heading),
              const SizedBox(width: HulamSpace.sm),
              trailing!,
            ],
          );
        },
      ),
    );
  }
}

/// An accessible inline error banner with an icon, tinted danger background,
/// and live-region announcement so errors never rely on color alone.
class HulamErrorBanner extends StatelessWidget {
  const HulamErrorBanner({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = HulamStatusColors.of(context);
    final foreground = status.foreground[HulamTone.danger]!;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(HulamSpace.md),
        decoration: BoxDecoration(
          color: status.background[HulamTone.danger],
          borderRadius: BorderRadius.circular(HulamRadius.md),
          border: Border.all(color: foreground.withValues(alpha: 0.2)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, size: 18, color: foreground),
            const SizedBox(width: HulamSpace.sm),
            Expanded(
              child: Text(
                message,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Renders a card title beside a status badge, stacking them when space is tight
/// or system text scaling is enlarged to avoid horizontal overflow.
class HulamTitleStatusHeader extends StatelessWidget {
  const HulamTitleStatusHeader({
    super.key,
    required this.title,
    required this.status,
  });

  final Widget title;
  final Widget status;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final stackHeader =
          MediaQuery.textScalerOf(context).scale(1) >= 1.35 ||
          constraints.maxWidth < 260;
      if (stackHeader) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            status,
            const SizedBox(height: HulamSpace.xs),
            title,
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: title),
          const SizedBox(width: HulamSpace.sm),
          status,
        ],
      );
    },
  );
}

/// Renders a child steadily without layout-shifting slide/stagger motion.
class HulamFadeSlideIn extends StatelessWidget {
  const HulamFadeSlideIn({super.key, required this.child, this.index = 0});

  final Widget child;
  final int index;

  @override
  Widget build(BuildContext context) => child;
}

/// Shrinks a tappable child slightly while pressed, then springs back.
class HulamPressScale extends StatefulWidget {
  const HulamPressScale({super.key, required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  @override
  State<HulamPressScale> createState() => _HulamPressScaleState();
}

class _HulamPressScaleState extends State<HulamPressScale> {
  bool _pressed = false;

  void _set(bool pressed) {
    if (widget.enabled && pressed != _pressed) {
      setState(() => _pressed = pressed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final duration = HulamMotion.of(context, HulamMotion.quick);
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: (_pressed && duration != Duration.zero) ? 0.97 : 1,
        duration: duration,
        curve: _pressed ? HulamMotion.exit : HulamMotion.enter,
        child: widget.child,
      ),
    );
  }
}

/// One step in a [HulamStepProgress].
class HulamStep {
  const HulamStep(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// A determinate progress bar with labelled steps, for multi-step waits such
/// as signing in. The current step is announced to screen readers.
class HulamStepProgress extends StatelessWidget {
  const HulamStepProgress({
    super.key,
    required this.steps,
    required this.current,
    this.failed = false,
  });

  final List<HulamStep> steps;

  /// Index of the active step. `steps.length` means every step is done.
  final int current;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = HulamStatusColors.of(context);
    final done = current >= steps.length;
    final value = done ? 1.0 : (current + 0.5) / steps.length;
    final color = failed
        ? status.foreground[HulamTone.danger]!
        : done
        ? status.foreground[HulamTone.success]!
        : theme.colorScheme.primary;
    final step = steps[current.clamp(0, steps.length - 1)];
    final label = failed
        ? 'Stopped at: ${step.label}'
        : done
        ? 'Done'
        : '${step.label} (step ${current + 1} of ${steps.length})';
    return Semantics(
      liveRegion: true,
      label: label,
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(end: value),
              duration: HulamMotion.of(context, HulamMotion.slow),
              curve: HulamMotion.enter,
              builder: (context, value, _) => ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: value,
                  minHeight: 6,
                  color: color,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                ),
              ),
            ),
            const SizedBox(height: HulamSpace.sm),
            AnimatedSwitcher(
              duration: HulamMotion.of(context, HulamMotion.medium),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween(
                    begin: const Offset(0, 0.3),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: Row(
                key: ValueKey(label),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      failed
                          ? Icons.error_outline
                          : done
                          ? Icons.check_circle
                          : step.icon,
                      size: 18,
                      color: color,
                    ),
                  ),
                  const SizedBox(width: HulamSpace.sm),
                  Expanded(
                    child: Text(
                      label,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Keeps form layouts stationary when validation errors appear (no shake).
class HulamShake extends StatelessWidget {
  const HulamShake({super.key, required this.trigger, required this.child});

  final int trigger;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// A check mark that pops in, for completed actions.
class HulamSuccessCheck extends StatelessWidget {
  const HulamSuccessCheck({super.key, this.size = 72});

  final double size;

  @override
  Widget build(BuildContext context) {
    final status = HulamStatusColors.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: HulamMotion.of(context, HulamMotion.slow),
      curve: HulamMotion.emphasized,
      builder: (context, value, child) =>
          Transform.scale(scale: value, child: child),
      child: Semantics(
        label: 'Success',
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: status.background[HulamTone.success],
            shape: BoxShape.circle,
          ),
          child: Padding(
            padding: EdgeInsets.all(size * 0.2),
            child: Icon(
              Icons.check_rounded,
              size: size * 0.6,
              color: status.foreground[HulamTone.success],
            ),
          ),
        ),
      ),
    );
  }
}

/// Active resident workspace mode (Airbnb-style role switch).
enum HulamRoleMode { borrowing, lending }

/// Returns a warm time-of-day greeting for the resident hero header.
String hulamTimeGreeting({String? fullName, DateTime? now}) {
  final hour = (now ?? DateTime.now()).hour;
  final prefix = hour >= 5 && hour < 12
      ? 'Good morning'
      : hour >= 12 && hour < 18
      ? 'Good afternoon'
      : 'Good evening';
  final trimmed = fullName?.trim() ?? '';
  if (trimmed.isEmpty) return '$prefix, neighbor';
  final first = trimmed.split(RegExp(r'\s+')).first;
  return '$prefix, $first';
}

/// Segmented pill switch toggling between Borrowing and Lending modes.
class HulamRoleModeSwitch extends StatelessWidget {
  const HulamRoleModeSwitch({
    super.key,
    required this.mode,
    required this.onChanged,
    this.borrowingBadgeCount = 0,
    this.lendingBadgeCount = 0,
    this.compact = false,
  });

  final HulamRoleMode mode;
  final ValueChanged<HulamRoleMode> onChanged;
  final int borrowingBadgeCount;
  final int lendingBadgeCount;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final duration = HulamMotion.of(context, HulamMotion.quick);

    final trackBg = isDark
        ? colors.surfaceContainerHigh
        : colors.surface.withValues(alpha: 0.92);
    final trackBorder = colors.outlineVariant.withValues(alpha: 0.9);

    Widget buildSegment({
      required HulamRoleMode value,
      required String label,
      required IconData icon,
      required int badgeCount,
    }) {
      final selected = mode == value;
      final fg = selected ? colors.onPrimary : colors.onSurfaceVariant;
      final showBadge = !selected && badgeCount > 0;

      return Semantics(
        button: true,
        selected: selected,
        label: showBadge
            ? '$label mode, $badgeCount needing action'
            : '$label mode',
        child: InkWell(
          onTap: () {
            if (!selected) {
              HapticFeedback.selectionClick();
              onChanged(value);
            }
          },
          borderRadius: BorderRadius.circular(HulamRadius.pill),
          child: AnimatedContainer(
            duration: duration,
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 10 : 14,
              vertical: compact ? 6 : 8,
            ),
            decoration: BoxDecoration(
              color: selected ? colors.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(HulamRadius.pill),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!compact) ...[
                  Icon(icon, size: 15, color: fg),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: fg,
                      fontSize: compact ? 11.5 : 12.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                ),
                if (showBadge) ...[
                  const SizedBox(width: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: colors.tertiary,
                      borderRadius: BorderRadius.circular(HulamRadius.pill),
                    ),
                    child: Text(
                      badgeCount > 9 ? '9+' : '$badgeCount',
                      style: TextStyle(
                        color: colors.onTertiary,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: trackBg,
        borderRadius: BorderRadius.circular(HulamRadius.pill),
        border: Border.all(color: trackBorder),
        boxShadow: compact ? const [] : HulamShadows.card(colors),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: buildSegment(
              value: HulamRoleMode.borrowing,
              label: 'Borrowing',
              icon: Icons.explore_outlined,
              badgeCount: borrowingBadgeCount,
            ),
          ),
          Flexible(
            child: buildSegment(
              value: HulamRoleMode.lending,
              label: 'Lending',
              icon: Icons.handyman_outlined,
              badgeCount: lendingBadgeCount,
            ),
          ),
        ],
      ),
    );
  }
}

/// Visual palette for [HulamExploreHero] to distinguish Borrowing vs Lending.
enum HulamHeroTone { borrowing, lending }

/// Atmospheric hero header with a floating search pill overlapping the rounded
/// content sheet below.
class HulamExploreHero extends StatelessWidget {
  const HulamExploreHero({
    super.key,
    required this.title,
    required this.subtitle,
    required this.searchBar,
    this.topInset = 0,
    this.topBar,
    this.modeSwitch,
    this.subtitleAction,
    this.dense = false,
    this.tone = HulamHeroTone.borrowing,
  });

  final String title;
  final String subtitle;
  final Widget searchBar;
  final double topInset;
  final Widget? topBar;
  final Widget? modeSwitch;
  final Widget? subtitleAction;
  final bool dense;
  final HulamHeroTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = colors.brightness == Brightness.dark;
    final isLending = tone == HulamHeroTone.lending;
    final topColor = isLending
        ? (isDark ? const Color(0xff1e1a13) : const Color(0xfff6efe2))
        : (isDark ? const Color(0xff0f1e17) : const Color(0xffe8f3ec));
    final bottomColor = isLending
        ? (isDark ? const Color(0xff2c2417) : const Color(0xffe7d7bc))
        : (isDark ? const Color(0xff193226) : const Color(0xffcbe3d4));
    final hillBack = isLending
        ? (isDark
              ? const Color(0xff3b301d).withValues(alpha: 0.72)
              : const Color(0xffdac5a1).withValues(alpha: 0.60))
        : (isDark
              ? const Color(0xff203d2f).withValues(alpha: 0.72)
              : const Color(0xffb1d3be).withValues(alpha: 0.65));
    final hillFront = isLending
        ? (isDark
              ? const Color(0xff4a3b22).withValues(alpha: 0.80)
              : const Color(0xffccb186).withValues(alpha: 0.45))
        : (isDark
              ? const Color(0xff284a39).withValues(alpha: 0.85)
              : const Color(0xff94bfa5).withValues(alpha: 0.52));
    final glowColor = isDark
        ? (isLending
              ? const Color(0xff5c4828).withValues(alpha: 0.45)
              : const Color(0xff2f5242).withValues(alpha: 0.45))
        : Colors.white.withValues(alpha: 0.55);

    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final compact =
        textScale >= 1.35 || MediaQuery.sizeOf(context).height <= 740;
    final useDense = dense || compact;
    final extraScalePadding = (textScale - 1.0).clamp(0.0, 2.0) * HulamSpace.xl;
    final topPad = useDense ? HulamSpace.xs : HulamSpace.sm;
    final topBarGap = useDense ? HulamSpace.sm : HulamSpace.md;
    final sheetLipHeight = useDense ? 22.0 : 28.0;
    final gradientBottomPad = dense
        ? (subtitleAction != null ? 36.0 : 40.0)
        : (compact
              ? HulamSpace.xl + HulamSpace.sm
              : HulamSpace.xxl + HulamSpace.md);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [topColor, bottomColor],
            ),
          ),
          child: ClipRect(
            child: CustomPaint(
              painter: _ExploreBackdropPainter(
                hillBack: hillBack,
                hillFront: hillFront,
                glowColor: glowColor,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  HulamSpace.lg,
                  topInset + topPad,
                  HulamSpace.lg,
                  gradientBottomPad + sheetLipHeight + extraScalePadding,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (topBar case final bar?) ...[
                      bar,
                      SizedBox(height: topBarGap),
                    ],
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        textAlign: TextAlign.start,
                        style:
                            (useDense
                                    ? theme.textTheme.titleLarge
                                    : theme.textTheme.headlineMedium)
                                ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: colors.onSurface,
                                ),
                      ),
                    ),
                    if (subtitleAction case final action?)
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final subtitleStyle = theme.textTheme.bodyMedium
                              ?.copyWith(color: colors.onSurfaceVariant);
                          if (textScale >= 1.35 || constraints.maxWidth < 300) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: HulamSpace.xs),
                                Text(
                                  subtitle,
                                  textAlign: TextAlign.start,
                                  style: subtitleStyle,
                                ),
                                const SizedBox(height: HulamSpace.xs),
                                action,
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Text(
                                  subtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: subtitleStyle,
                                ),
                              ),
                              const SizedBox(width: HulamSpace.sm),
                              action,
                            ],
                          );
                        },
                      )
                    else if (!compact) ...[
                      const SizedBox(height: HulamSpace.xs),
                      Text(
                        subtitle,
                        textAlign: TextAlign.start,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (modeSwitch case final switcher?) ...[
                      SizedBox(
                        height: useDense ? HulamSpace.sm : HulamSpace.md,
                      ),
                      switcher,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            height: sheetLipHeight,
            decoration: BoxDecoration(
              color: theme.scaffoldBackgroundColor,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(HulamRadius.xl),
              ),
            ),
          ),
        ),
        Positioned(
          left: HulamSpace.lg,
          right: HulamSpace.lg,
          bottom: 2,
          child: searchBar,
        ),
      ],
    );
  }
}

class _ExploreBackdropPainter extends CustomPainter {
  const _ExploreBackdropPainter({
    required this.hillBack,
    required this.hillFront,
    required this.glowColor,
  });

  final Color hillBack;
  final Color hillFront;
  final Color glowColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    canvas.drawCircle(
      Offset(w * 0.82, h * 0.24),
      h * 0.26,
      Paint()..color = glowColor,
    );

    final back = Path()
      ..moveTo(0, h * 0.62)
      ..quadraticBezierTo(w * 0.26, h * 0.36, w * 0.54, h * 0.58)
      ..quadraticBezierTo(w * 0.80, h * 0.76, w, h * 0.46)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(back, Paint()..color = hillBack);

    final front = Path()
      ..moveTo(0, h * 0.78)
      ..quadraticBezierTo(w * 0.24, h * 0.60, w * 0.52, h * 0.74)
      ..quadraticBezierTo(w * 0.80, h * 0.88, w, h * 0.66)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(front, Paint()..color = hillFront);
  }

  @override
  bool shouldRepaint(_ExploreBackdropPainter oldDelegate) =>
      oldDelegate.hillBack != hillBack ||
      oldDelegate.hillFront != hillFront ||
      oldDelegate.glowColor != glowColor;
}

/// Pill-shaped floating search input with a circular trailing action button.
class HulamFloatingSearchBar extends StatelessWidget {
  const HulamFloatingSearchBar({
    super.key,
    required this.controller,
    this.hintText = 'Search equipment',
    this.onChanged,
    this.onSubmitted,
    this.onClear,
    this.onFilterTap,
    this.filterTooltip = 'Filter by dates',
    this.hasActiveFilter = false,
  });

  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;
  final VoidCallback? onFilterTap;
  final String filterTooltip;
  final bool hasActiveFilter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(HulamRadius.pill),
        border: Border.all(
          color: hasActiveFilter
              ? colors.primary.withValues(alpha: 0.45)
              : colors.outlineVariant.withValues(alpha: 0.85),
        ),
        boxShadow: HulamShadows.floating(colors),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: HulamSpace.sm,
          vertical: HulamSpace.xs,
        ),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Search',
              onPressed: () => onSubmitted?.call(controller.text),
              icon: Icon(Icons.search_rounded, color: colors.onSurfaceVariant),
            ),
            Expanded(
              child: TextField(
                controller: controller,
                textInputAction: TextInputAction.search,
                onChanged: onChanged,
                onSubmitted: onSubmitted,
                decoration: InputDecoration(
                  hintText: hintText,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  isDense: false,
                  constraints: const BoxConstraints(minHeight: 48),
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: HulamSpace.sm + 4,
                  ),
                ),
              ),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) {
                if (value.text.isEmpty) return const SizedBox.shrink();
                return IconButton(
                  tooltip: 'Clear search',
                  onPressed: onClear,
                  icon: const Icon(Icons.close_rounded, size: 20),
                );
              },
            ),
            if (onFilterTap != null)
              Semantics(
                button: true,
                selected: hasActiveFilter,
                label: hasActiveFilter
                    ? '$filterTooltip (active)'
                    : filterTooltip,
                excludeSemantics: true,
                child: Tooltip(
                  message: filterTooltip,
                  child: Material(
                    color: hasActiveFilter
                        ? colors.primaryContainer
                        : colors.surfaceContainerLow,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: onFilterTap,
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: Icon(
                          filterTooltip.toLowerCase().contains('date')
                              ? Icons.calendar_month_outlined
                              : Icons.tune_rounded,
                          size: 20,
                          color: hasActiveFilter
                              ? colors.onPrimaryContainer
                              : colors.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Soft mint-sage featured banner highlighting availability and a primary pill CTA.
class HulamAvailabilityBanner extends StatelessWidget {
  const HulamAvailabilityBanner({
    super.key,
    required this.headline,
    required this.detail,
    required this.ctaLabel,
    required this.onTapCta,
    this.ctaIcon = Icons.calendar_month_outlined,
  });

  final String headline;
  final String detail;
  final String ctaLabel;
  final VoidCallback onTapCta;
  final IconData ctaIcon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = colors.brightness == Brightness.dark;
    final startColor = isDark
        ? const Color(0xff192a22)
        : const Color(0xffeaf3ed);
    final endColor = isDark ? const Color(0xff20362b) : const Color(0xffdcece2);

    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final stack = textScale >= 1.35;

    final copy = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          headline,
          maxLines: stack ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          detail,
          maxLines: stack ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );

    final cta = FilledButton.icon(
      onPressed: onTapCta,
      style: FilledButton.styleFrom(
        shape: const StadiumBorder(),
        minimumSize: const Size(48, 38),
        padding: const EdgeInsets.symmetric(
          horizontal: HulamSpace.md,
          vertical: HulamSpace.xs,
        ),
      ),
      icon: Icon(ctaIcon, size: 16),
      label: Text(ctaLabel),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [startColor, endColor],
        ),
        borderRadius: BorderRadius.circular(HulamRadius.lg),
        border: Border.all(
          color: colors.primary.withValues(alpha: isDark ? 0.28 : 0.16),
        ),
        boxShadow: HulamShadows.card(colors),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: HulamSpace.md,
          vertical: HulamSpace.sm + 2,
        ),
        child: stack
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  copy,
                  const SizedBox(height: HulamSpace.sm),
                  cta,
                ],
              )
            : ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    Expanded(child: copy),
                    const SizedBox(width: HulamSpace.sm),
                    cta,
                  ],
                ),
              ),
      ),
    );
  }
}

/// Circular category quick-filter item with an icon and centered label.
class HulamCategoryCircle extends StatelessWidget {
  const HulamCategoryCircle({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(HulamRadius.md),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: 64 * textScale,
            maxWidth: 88 * textScale,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: HulamSpace.xs,
              vertical: HulamSpace.xs,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: HulamMotion.of(context, HulamMotion.quick),
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? colors.primaryContainer : colors.surface,
                    border: Border.all(
                      color: selected
                          ? colors.primary
                          : colors.outlineVariant.withValues(alpha: 0.7),
                      width: selected ? 2 : 1,
                    ),
                    boxShadow: HulamShadows.card(colors),
                  ),
                  child: Icon(
                    icon,
                    size: 21,
                    color: selected
                        ? colors.onPrimaryContainer
                        : colors.primary,
                  ),
                ),
                const SizedBox(height: HulamSpace.xs),
                Text(
                  label,
                  maxLines: 2,
                  softWrap: true,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: selected ? colors.primary : colors.onSurface,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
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

/// One metric entry inside [HulamMetricRow].
class HulamMetricItem {
  const HulamMetricItem({
    required this.label,
    required this.value,
    this.valueColor,
    this.onTap,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final VoidCallback? onTap;
}

/// Unified horizontal summary bar with hairline dividers, replacing separate
/// squat stat cards across Profile and My Listings.
class HulamMetricRow extends StatelessWidget {
  const HulamMetricRow({super.key, required this.items});

  final List<HulamMetricItem> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(HulamRadius.lg),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.85),
        ),
        boxShadow: HulamShadows.card(colors),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0)
                  VerticalDivider(
                    width: 1,
                    thickness: 1,
                    indent: 14,
                    endIndent: 14,
                    color: colors.outlineVariant.withValues(alpha: 0.6),
                  ),
                Expanded(child: _buildMetricCell(context, items[i])),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMetricCell(BuildContext context, HulamMetricItem item) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final content = MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: HulamSpace.md + 2,
          horizontal: HulamSpace.sm,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              item.value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: item.valueColor ?? colors.onSurface,
                height: 1.1,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
    if (item.onTap == null) return content;
    return InkWell(onTap: item.onTap, child: content);
  }
}

/// Shared pill-shaped search bar matching Explore's floating search control.
class HulamSearchBar extends StatelessWidget {
  const HulamSearchBar({
    super.key,
    required this.controller,
    required this.hintText,
    this.semanticLabel,
    this.onChanged,
    this.onClear,
  });

  final TextEditingController controller;
  final String hintText;
  final String? semanticLabel;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasText = controller.text.isNotEmpty;

    return Semantics(
      textField: true,
      label: semanticLabel ?? hintText,
      child: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(HulamRadius.pill),
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.85),
          ),
          boxShadow: HulamShadows.card(colors),
        ),
        child: TextField(
          controller: controller,
          textInputAction: TextInputAction.search,
          onChanged: onChanged,
          style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurface),
          decoration: InputDecoration(
            hintText: hintText,
            hintStyle: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: HulamSpace.lg,
              vertical: HulamSpace.md + 2,
            ),
            prefixIcon: Icon(
              Icons.search_rounded,
              size: 20,
              color: colors.onSurfaceVariant,
            ),
            suffixIcon: !hasText
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: () {
                      controller.clear();
                      onClear?.call();
                    },
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Shared wrapping filter chip bar so filter pills never clip at screen edges.
class HulamFilterBar extends StatelessWidget {
  const HulamFilterBar({
    super.key,
    required this.children,
    this.padding = EdgeInsets.zero,
    this.spacing = HulamSpace.sm,
    this.runSpacing,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final double spacing;
  final double? runSpacing;

  @override
  Widget build(BuildContext context) {
    final effectiveRunSpacing =
        runSpacing ??
        (MediaQuery.textScalerOf(context).scale(1) > 1.5 ? HulamSpace.xs : 0.0);
    final wrap = Wrap(
      spacing: spacing,
      runSpacing: effectiveRunSpacing,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    );
    if (padding == EdgeInsets.zero) return wrap;
    return Padding(padding: padding, child: wrap);
  }
}

/// Shared pill-shaped filter chip with solid primary active styling and 48dp hit target.
class HulamFilterChip extends StatelessWidget {
  const HulamFilterChip({
    super.key,
    required this.label,
    required this.selected,
    this.onTap,
    this.icon,
    this.trailingIcon,
    this.onClear,
    this.clearTooltip = 'Clear filter',
    this.isEmpty = false,
    this.semanticLabel,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final IconData? trailingIcon;
  final VoidCallback? onClear;
  final String clearTooltip;
  final bool isEmpty;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bg = selected ? colors.primary : colors.surface;
    final fg = selected ? colors.onPrimary : colors.onSurfaceVariant;
    final border = selected
        ? colors.primary
        : colors.outlineVariant.withValues(alpha: isEmpty ? 0.55 : 0.9);

    final pill = AnimatedContainer(
      duration: HulamMotion.of(context, HulamMotion.quick),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.fromLTRB(10, 6, onClear != null ? 6 : 10, 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(HulamRadius.pill),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: fg),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                color: fg,
                fontWeight: selected
                    ? FontWeight.w700
                    : isEmpty
                    ? FontWeight.w500
                    : FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (trailingIcon != null) ...[
            const SizedBox(width: 2),
            Icon(trailingIcon, size: 17, color: fg),
          ],
          if (onClear != null) ...[
            const SizedBox(width: 4),
            Tooltip(
              message: clearTooltip,
              child: InkResponse(
                onTap: () {
                  HapticFeedback.selectionClick();
                  onClear!();
                },
                radius: 18,
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(Icons.close_rounded, size: 16, color: fg),
                ),
              ),
            ),
          ],
        ],
      ),
    );

    final boxedPill = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      child: Center(widthFactor: 1, heightFactor: 1, child: pill),
    );

    if (onTap == null) return boxedPill;

    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(HulamRadius.pill),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap!();
          },
          child: boxedPill,
        ),
      ),
    );
  }
}

/// One tab item inside [HulamSegmentedNav].
@immutable
class HulamNavSegment<T> {
  const HulamNavSegment({
    required this.value,
    required this.label,
    this.count,
    this.semanticLabel,
  });

  final T value;
  final String label;
  final int? count;
  final String? semanticLabel;
}

/// Full-width segmented navigation bar with compact count badges.
///
/// Keeps up to 4 tabs on a single equal-width row at standard phone widths,
/// and falls back to horizontal scrolling for 5+ tabs, narrow widths, or
/// enlarged accessibility text scales.
class HulamSegmentedNav<T> extends StatelessWidget {
  const HulamSegmentedNav({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.padding = EdgeInsets.zero,
  });

  final List<HulamNavSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final duration = HulamMotion.of(context, HulamMotion.quick);
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    final trackBg = isDark
        ? colors.surfaceContainerHigh
        : colors.surfaceContainer;
    final trackBorder = colors.outlineVariant.withValues(alpha: 0.9);

    final control = LayoutBuilder(
      builder: (context, constraints) {
        final canFitEqual =
            segments.length <= 4 &&
            textScale <= 1.2 &&
            constraints.maxWidth >= segments.length * 76.0;

        Widget buildSegment(HulamNavSegment<T> segment) {
          final isSelected = segment.value == selected;
          final fg = isSelected ? colors.onPrimary : colors.onSurfaceVariant;
          final badgeBg = isSelected
              ? colors.onPrimary.withValues(alpha: 0.16)
              : colors.surface;
          final effectiveSemantics =
              segment.semanticLabel ??
              (segment.count != null
                  ? '${segment.label} (${segment.count})'
                  : segment.label);

          final content = AnimatedContainer(
            duration: duration,
            curve: Curves.easeOutCubic,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            alignment: Alignment.center,
            padding: EdgeInsets.symmetric(
              horizontal: canFitEqual ? 4 : 12,
              vertical: 6,
            ),
            decoration: BoxDecoration(
              color: isSelected ? colors.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(HulamRadius.md),
            ),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: segment.label,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: fg,
                      fontWeight: isSelected
                          ? FontWeight.w700
                          : FontWeight.w600,
                    ),
                  ),
                  if (segment.count != null)
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Container(
                        margin: const EdgeInsets.only(left: 5),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(HulamRadius.pill),
                        ),
                        child: Text(
                          '${segment.count}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: fg,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          );

          final interactive = Semantics(
            button: true,
            selected: isSelected,
            label: effectiveSemantics,
            excludeSemantics: true,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(HulamRadius.md),
                onTap: () {
                  if (!isSelected) {
                    HapticFeedback.selectionClick();
                    onChanged(segment.value);
                  }
                },
                child: content,
              ),
            ),
          );

          return canFitEqual ? Expanded(child: interactive) : interactive;
        }

        final row = Row(
          mainAxisSize: canFitEqual ? MainAxisSize.max : MainAxisSize.min,
          children: [for (final segment in segments) buildSegment(segment)],
        );

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: trackBg,
            borderRadius: BorderRadius.circular(HulamRadius.lg),
            border: Border.all(color: trackBorder),
          ),
          child: canFitEqual
              ? row
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: row,
                ),
        );
      },
    );

    if (padding == EdgeInsets.zero) return control;
    return Padding(padding: padding, child: control);
  }
}
