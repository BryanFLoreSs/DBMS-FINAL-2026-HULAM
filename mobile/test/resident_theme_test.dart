import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hulam/hulam_floating_nav_bar.dart';
import 'package:hulam/hulam_splash.dart';
import 'package:hulam/hulam_theme_reveal.dart';
import 'package:hulam/main.dart';
import 'package:hulam/resident_theme.dart';
import 'package:hulam/resident_ui.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  test('status colors cover every tone and meet AA contrast', () {
    for (final status in [HulamStatusColors.light, HulamStatusColors.dark]) {
      for (final tone in HulamTone.values) {
        final ratio = _contrast(
          status.foreground[tone]!,
          status.background[tone]!,
        );
        expect(ratio, greaterThanOrEqualTo(4.5), reason: '$tone is $ratio');
      }
    }
  });

  test('body text meets AA contrast in light and dark themes', () {
    for (final theme in [residentTheme(), residentDarkTheme()]) {
      final colors = theme.colorScheme;
      expect(
        _contrast(colors.onSurface, theme.scaffoldBackgroundColor),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(colors.onSurfaceVariant, colors.surface),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(colors.onPrimary, colors.primary),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  testWidgets('the sign-in screen renders in dark mode', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const HulamApp());

    final context = tester.element(find.text('Enter resident preview'));
    expect(Theme.of(context).brightness, Brightness.dark);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a status chip shows an icon, not only color', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: residentTheme(),
        home: const Scaffold(
          body: HulamStatusChip(label: 'Overdue', tone: HulamTone.danger),
        ),
      ),
    );

    expect(find.text('Overdue'), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
  });

  test('HulamMotion durations stay at or below 300ms', () {
    expect(HulamMotion.quick.inMilliseconds, lessThanOrEqualTo(300));
    expect(HulamMotion.medium.inMilliseconds, lessThanOrEqualTo(300));
    expect(HulamMotion.slow.inMilliseconds, lessThanOrEqualTo(300));
  });

  testWidgets('HulamPressScale respects reduced motion', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: residentTheme(),
        home: const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: Center(
              child: HulamPressScale(child: SizedBox(width: 80, height: 48)),
            ),
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(HulamPressScale)),
    );
    await tester.pump();
    final scaled = tester.widget<AnimatedScale>(find.byType(AnimatedScale));
    expect(scaled.scale, 1.0);
    expect(scaled.duration, Duration.zero);
    await gesture.up();
  });

  testWidgets('HulamFloatingNavBar switches tabs and renders badges', (
    tester,
  ) async {
    var selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: residentDarkTheme(),
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Center(child: Text('Tab $selected')),
            bottomNavigationBar: HulamFloatingNavBar(
              selectedIndex: selected,
              onDestinationSelected: (i) => setState(() => selected = i),
              destinations: const [
                HulamNavDestination(
                  icon: Icons.explore_outlined,
                  selectedIcon: Icons.explore_rounded,
                  label: 'Explore',
                ),
                HulamNavDestination(
                  icon: Icons.receipt_long_outlined,
                  selectedIcon: Icons.receipt_long_rounded,
                  label: 'Requests',
                  badgeCount: 3,
                ),
                HulamNavDestination(
                  icon: Icons.person_outline_rounded,
                  selectedIcon: Icons.person_rounded,
                  label: 'Profile',
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('Tab 0'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);

    await tester.tap(find.text('Requests'));
    await tester.pumpAndSettle();
    expect(find.text('Tab 1'), findsOneWidget);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Tab 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HulamThemeToggleButton switches light and dark themes', (
    tester,
  ) async {
    final previous = hulamThemeMode.value;
    addTearDown(() => hulamThemeMode.value = previous);
    hulamThemeMode.value = ThemeMode.light;

    await tester.pumpWidget(
      HulamThemeRevealHost(
        child: ValueListenableBuilder<ThemeMode>(
          valueListenable: hulamThemeMode,
          builder: (context, mode, _) => MaterialApp(
            themeMode: mode,
            theme: residentTheme(),
            darkTheme: residentDarkTheme(),
            home: const Scaffold(body: Center(child: HulamThemeToggleButton())),
          ),
        ),
      ),
    );

    expect(hulamThemeMode.value, ThemeMode.light);
    await tester.tap(find.byType(HulamThemeToggleButton));
    await tester.pumpAndSettle();
    expect(hulamThemeMode.value, ThemeMode.dark);

    await tester.tap(find.byType(HulamThemeToggleButton));
    await tester.pumpAndSettle();
    expect(hulamThemeMode.value, ThemeMode.light);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HulamSplashOverlay completes and reveals child', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: residentDarkTheme(),
        home: const HulamSplashOverlay(
          child: Scaffold(body: Center(child: Text('Ready'))),
        ),
      ),
    );

    expect(find.text('HULAM'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(find.text('Ready'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HulamPullCordSwitch toggles theme when pulled down or tapped', (
    tester,
  ) async {
    final previous = hulamThemeMode.value;
    addTearDown(() => hulamThemeMode.value = previous);
    hulamThemeMode.value = ThemeMode.light;

    await tester.pumpWidget(
      HulamThemeRevealHost(
        child: ValueListenableBuilder<ThemeMode>(
          valueListenable: hulamThemeMode,
          builder: (context, mode, _) => MaterialApp(
            themeMode: mode,
            theme: residentTheme(),
            darkTheme: residentDarkTheme(),
            home: const Scaffold(
              body: Stack(
                children: [
                  Positioned(top: 0, right: 16, child: HulamPullCordSwitch()),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    expect(hulamThemeMode.value, ThemeMode.light);

    // Drag the pull cord downward past the trigger threshold.
    await tester.drag(find.byType(HulamPullCordSwitch), const Offset(0, 64));
    await tester.pumpAndSettle();
    expect(hulamThemeMode.value, ThemeMode.dark);

    // Tapping also toggles cleanly back to light mode.
    await tester.tap(find.byType(HulamPullCordSwitch));
    await tester.pumpAndSettle();
    expect(hulamThemeMode.value, ThemeMode.light);
    expect(tester.takeException(), isNull);
  });
}
