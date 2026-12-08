import 'package:flutter/material.dart';

import 'resident_theme.dart';
import 'resident_ui.dart';

class ResidentAppBar extends StatelessWidget implements PreferredSizeWidget {
  const ResidentAppBar({
    super.key,
    required this.title,
    this.titleWidget,
    this.leading,
    this.actions,
  });

  final String title;
  final Widget? titleWidget;
  final Widget? leading;
  final List<Widget>? actions;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) => AppBar(
    leading: leading,
    titleSpacing: leading == null ? HulamSpace.lg : 0,
    title:
        titleWidget ??
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleLarge,
        ),
    actions: actions,
  );
}

/// Shared top bar for the Borrowing and Lending heroes: brand, role switch,
/// guide button, then any extra actions. Both modes use this so the header
/// keeps the same layout when the resident switches roles.
class HulamHeroTopBar extends StatelessWidget {
  const HulamHeroTopBar({
    super.key,
    required this.mode,
    this.onModeChanged,
    this.borrowingBadgeCount = 0,
    this.lendingBadgeCount = 0,
    this.modeSwitchKey,
    this.onShowGuide,
    this.actions,
  });

  final HulamRoleMode mode;
  final ValueChanged<HulamRoleMode>? onModeChanged;
  final int borrowingBadgeCount;
  final int lendingBadgeCount;
  final Key? modeSwitchKey;
  final VoidCallback? onShowGuide;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      children: [
        const ResidentBrandMark(size: 30),
        const SizedBox(width: HulamSpace.sm + 2),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'HULAM',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  height: 1.1,
                ),
              ),
              Text(
                'Barangay 10',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        if (onModeChanged case final onChanged?)
          Flexible(
            flex: 2,
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: HulamRoleModeSwitch(
                  key: modeSwitchKey,
                  mode: mode,
                  onChanged: onChanged,
                  borrowingBadgeCount: borrowingBadgeCount,
                  lendingBadgeCount: lendingBadgeCount,
                  compact: true,
                ),
              ),
            ),
          ),
        if (onShowGuide case final showGuide?)
          IconButton(
            onPressed: showGuide,
            tooltip: 'App guide',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: const Icon(Icons.help_outline_rounded),
          ),
        ...?actions,
      ],
    );
  }
}

/// The HULAM "H" mark, matching the launcher icon.
class ResidentBrandMark extends StatelessWidget {
  const ResidentBrandMark({super.key, this.size = 36});

  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'HULAM',
    image: true,
    child: SizedBox.square(
      dimension: size,
      child: const CustomPaint(painter: _BrandMarkPainter()),
    ),
  );
}

class _BrandMarkPainter extends CustomPainter {
  const _BrandMarkPainter();

  // Logo colors stay fixed in light and dark mode, like the launcher icon.
  static const _sage = Color(0xffe7eddf);
  static const _leaf = Color(0xff8fbf8a);
  static const _dot = Color(0xffd8eadd);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    RRect pill(double l, double t, double r, double b) =>
        RRect.fromLTRBR(l * s, t * s, r * s, b * s, Radius.circular(s));
    canvas.drawRRect(
      RRect.fromLTRBR(0, 0, s, s, Radius.circular(s * 0.28)),
      Paint()..color = forest,
    );
    final post = Paint()..color = _sage;
    canvas.drawRRect(pill(0.27, 0.24, 0.42, 0.76), post);
    canvas.drawRRect(pill(0.58, 0.24, 0.73, 0.76), post);
    canvas.drawRRect(pill(0.345, 0.445, 0.655, 0.555), Paint()..color = _leaf);
    canvas.drawCircle(
      Offset(0.5 * s, 0.355 * s),
      0.0375 * s,
      Paint()..color = _dot,
    );
  }

  @override
  bool shouldRepaint(_BrandMarkPainter oldDelegate) => false;
}

class ResidentBarSurface extends StatelessWidget {
  const ResidentBarSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(
          top: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.85)),
        ),
        boxShadow: HulamShadows.bottomBar(colors),
      ),
      child: child,
    );
  }
}
