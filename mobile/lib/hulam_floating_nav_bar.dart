import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'resident_theme.dart';

/// A single destination inside [HulamFloatingNavBar].
@immutable
class HulamNavDestination {
  const HulamNavDestination({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.badgeCount = 0,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final int badgeCount;
}

/// Floating pill navigation bar with a grounded drop shadow, animated sliding
/// active indicator, and springy icon feedback.
class HulamFloatingNavBar extends StatelessWidget {
  const HulamFloatingNavBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
    this.pillKey,
  });

  final List<HulamNavDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final Key? pillKey;

  static const double barHeight = 64;
  static const double bottomMargin = 10;

  /// Bottom padding for scrollables drawn behind this bar.
  ///
  /// Under `Scaffold(extendBody: true)`, the body's bottom inset already
  /// equals the full bar height (fade, pill, margin, and home indicator), so
  /// this adds breathing room so the last card clears the fade.
  static double scrollClearance(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom + HulamSpace.lg;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final motionDuration = HulamMotion.of(
      context,
      const Duration(milliseconds: 260),
    );
    final safeIndex = selectedIndex.clamp(0, destinations.length - 1);

    final barFill = colors.surface;
    final barBorder = colors.outlineVariant.withValues(
      alpha: isDark ? 0.9 : 0.85,
    );
    final indicatorFill = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : colors.primaryContainer.withValues(alpha: 0.9);
    final indicatorBorder = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : colors.primary.withValues(alpha: 0.12);
    final activeForeground = colors.primary;
    final inactiveForeground = colors.onSurfaceVariant;
    final canvas = theme.scaffoldBackgroundColor;

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.35, 0.75, 1.0],
          colors: [
            canvas.withValues(alpha: 0.0),
            canvas.withValues(alpha: 0.85),
            canvas,
            canvas,
          ],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            HulamSpace.md,
            HulamSpace.md,
            HulamSpace.md,
            bottomMargin,
          ),
          child: DecoratedBox(
            key: pillKey,
            decoration: BoxDecoration(
              color: barFill,
              borderRadius: BorderRadius.circular(HulamRadius.pill),
              border: Border.all(color: barBorder, width: 1),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.12),
                  blurRadius: isDark ? 24 : 20,
                  offset: const Offset(0, 8),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(HulamRadius.pill),
              child: Container(
                height: barHeight,
                padding: const EdgeInsets.all(5),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final count = destinations.length;
                    final slotWidth = constraints.maxWidth / count;
                    final indicatorLeft = slotWidth * safeIndex;

                    return Stack(
                      children: [
                        AnimatedPositioned(
                          duration: motionDuration,
                          curve: Curves.easeOutCubic,
                          left: indicatorLeft,
                          top: 0,
                          bottom: 0,
                          width: slotWidth,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: indicatorFill,
                                borderRadius: BorderRadius.circular(
                                  HulamRadius.pill,
                                ),
                                border: Border.all(
                                  color: indicatorBorder,
                                  width: 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            for (var i = 0; i < count; i++)
                              Expanded(
                                child: _NavPillItem(
                                  destination: destinations[i],
                                  selected: i == safeIndex,
                                  activeColor: activeForeground,
                                  inactiveColor: inactiveForeground,
                                  badgeBackground: colors.tertiary,
                                  badgeForeground: colors.onTertiary,
                                  motionDuration: motionDuration,
                                  onTap: () {
                                    if (i != safeIndex) {
                                      HapticFeedback.selectionClick();
                                    }
                                    onDestinationSelected(i);
                                  },
                                ),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavPillItem extends StatelessWidget {
  const _NavPillItem({
    required this.destination,
    required this.selected,
    required this.activeColor,
    required this.inactiveColor,
    required this.badgeBackground,
    required this.badgeForeground,
    required this.motionDuration,
    required this.onTap,
  });

  final HulamNavDestination destination;
  final bool selected;
  final Color activeColor;
  final Color inactiveColor;
  final Color badgeBackground;
  final Color badgeForeground;
  final Duration motionDuration;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? activeColor : inactiveColor;
    final iconWidget = Icon(
      selected ? destination.selectedIcon : destination.icon,
      key: ValueKey(selected),
      size: 21,
      color: color,
    );

    final badgedIcon = destination.badgeCount > 0
        ? Badge.count(
            count: destination.badgeCount,
            backgroundColor: badgeBackground,
            textColor: badgeForeground,
            alignment: AlignmentDirectional.topEnd,
            offset: const Offset(10, -6),
            child: iconWidget,
          )
        : iconWidget;

    return Semantics(
      button: true,
      selected: selected,
      label: destination.badgeCount > 0
          ? '${destination.label}, ${destination.badgeCount} unread'
          : destination.label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(HulamRadius.pill),
          splashColor: activeColor.withValues(alpha: 0.12),
          highlightColor: Colors.transparent,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AnimatedScale(
                    scale: selected ? 1.08 : 1.0,
                    duration: motionDuration,
                    curve: Curves.easeOutBack,
                    child: badgedIcon,
                  ),
                  const SizedBox(height: 2),
                  AnimatedDefaultTextStyle(
                    duration: motionDuration,
                    curve: Curves.easeOutCubic,
                    style: TextStyle(
                      color: color,
                      fontSize: 10.5,
                      height: 1.15,
                      letterSpacing: -0.15,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                    child: Text(
                      destination.label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      textScaler: TextScaler.noScaling,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Preserves offscreen tab state like [IndexedStack] while smoothly fading
/// and gently lifting the newly active tab into view.
class HulamAnimatedTabStack extends StatelessWidget {
  const HulamAnimatedTabStack({
    super.key,
    required this.index,
    required this.children,
  });

  final int index;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final duration = HulamMotion.of(context, HulamMotion.medium);

    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < children.length; i++)
          _AnimatedTabPane(
            active: i == index,
            duration: duration,
            child: children[i],
          ),
      ],
    );
  }
}

class _AnimatedTabPane extends StatefulWidget {
  const _AnimatedTabPane({
    required this.active,
    required this.duration,
    required this.child,
  });

  final bool active;
  final Duration duration;
  final Widget child;

  @override
  State<_AnimatedTabPane> createState() => _AnimatedTabPaneState();
}

class _AnimatedTabPaneState extends State<_AnimatedTabPane>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: widget.active ? 1.0 : 0.0,
    );
    final curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _opacity = curved;
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.018),
      end: Offset.zero,
    ).animate(curved);
  }

  @override
  void didUpdateWidget(_AnimatedTabPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.duration = widget.duration;
    if (widget.active && !oldWidget.active) {
      if (widget.duration == Duration.zero) {
        _controller.value = 1.0;
      } else {
        _controller.forward(from: 0.0);
      }
    } else if (!widget.active && oldWidget.active) {
      _controller.value = 0.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Offstage(
      offstage: !widget.active,
      child: TickerMode(
        enabled: widget.active,
        child: FadeTransition(
          opacity: _opacity,
          child: SlideTransition(position: _slide, child: widget.child),
        ),
      ),
    );
  }
}
