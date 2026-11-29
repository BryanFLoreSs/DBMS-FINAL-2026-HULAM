import 'dart:math' as math;

import 'package:flutter/material.dart';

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
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: HulamSpace.sm + 1,
          vertical: 3,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon ?? defaultIcon(tone), size: 14, color: foreground),
            const SizedBox(width: HulamSpace.xs + 1),
            Flexible(
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelMedium
                    ?.copyWith(color: foreground, fontWeight: FontWeight.w600),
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
          borderRadius: BorderRadius.circular(HulamRadius.sm),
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

/// Fades and slides a child up once when it first appears. [index] staggers
/// list items by 30 ms each, capped so long lists don't wait.
class HulamFadeSlideIn extends StatelessWidget {
  const HulamFadeSlideIn({super.key, required this.child, this.index = 0});

  final Widget child;
  final int index;

  @override
  Widget build(BuildContext context) {
    final duration = HulamMotion.of(
      context,
      HulamMotion.slow + Duration(milliseconds: 30 * index.clamp(0, 5)),
    );
    if (duration == Duration.zero) return child;
    final start = (30 * index.clamp(0, 5)) / duration.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: duration,
      curve: Interval(start.clamp(0.0, 0.9), 1, curve: HulamMotion.enter),
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - value)),
          child: child,
        ),
      ),
    );
  }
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
                children: [
                  Icon(
                    failed
                        ? Icons.error_outline
                        : done
                        ? Icons.check_circle
                        : step.icon,
                    size: 18,
                    color: color,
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

/// Shakes its child sideways each time [trigger] changes, for errors.
class HulamShake extends StatelessWidget {
  const HulamShake({super.key, required this.trigger, required this.child});

  final int trigger;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = HulamMotion.of(context, HulamMotion.slow);
    if (trigger == 0 || duration == Duration.zero) return child;
    return TweenAnimationBuilder<double>(
      key: ValueKey(trigger),
      tween: Tween(begin: 0, end: 1),
      duration: duration,
      child: child,
      builder: (context, t, child) {
        // Three damped swings: 8 px, then 5, then 2.
        final offset = (1 - t) * 8 * math.sin(t * 6 * math.pi);
        return Transform.translate(offset: Offset(offset, 0), child: child);
      },
    );
  }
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
