import 'package:flutter/material.dart';

import 'resident_theme.dart';

class ResidentAppBar extends StatelessWidget implements PreferredSizeWidget {
  const ResidentAppBar({
    super.key,
    required this.title,
    this.leading,
    this.actions,
  });

  final String title;
  final Widget? leading;
  final List<Widget>? actions;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) => AppBar(
    backgroundColor: residentCanvas,
    scrolledUnderElevation: 0,
    leading: leading,
    title: Text(title, style: Theme.of(context).textTheme.titleLarge),
    actions: actions,
  );
}

class ResidentBrandMark extends StatelessWidget {
  const ResidentBrandMark({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 36,
    height: 36,
    decoration: BoxDecoration(
      color: residentAccent,
      borderRadius: BorderRadius.circular(12),
    ),
    alignment: Alignment.center,
    child: const Icon(Icons.handyman_outlined, color: forest, size: 20),
  );
}

class ResidentBarSurface extends StatelessWidget {
  const ResidentBarSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: residentLine)),
    ),
    child: child,
  );
}
