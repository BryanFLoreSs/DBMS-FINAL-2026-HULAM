import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hulam/pickup_map.dart';
import 'package:hulam/resident_auth.dart';
import 'package:hulam/resident_theme.dart';
import 'package:hulam/resident_ui.dart';

double _contrastRatio(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  final lighter = l1 > l2 ? l1 : l2;
  final darker = l1 > l2 ? l2 : l1;
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  test('Barangay 10 pickup map center and presets target Malaybalay City', () {
    expect(kDefaultBarangayCenter.lat, inInclusiveRange(8.10, 8.22));
    expect(kDefaultBarangayCenter.lng, inInclusiveRange(125.05, 125.20));
    expect(kBarangayPresets, isNotEmpty);
    for (final preset in kBarangayPresets) {
      expect(preset.coords.lat, inInclusiveRange(8.10, 8.22));
      expect(preset.coords.lng, inInclusiveRange(125.05, 125.20));
      expect(preset.label.toLowerCase(), isNot(contains('bacolod')));
    }
  });

  test('Light and dark theme key color pairs meet WCAG AA contrast', () {
    expect(
      _contrastRatio(hulamAccentLight, Colors.white),
      greaterThanOrEqualTo(4.5),
    );
    final lightScheme = residentTheme().colorScheme;
    final darkScheme = residentDarkTheme().colorScheme;
    expect(
      _contrastRatio(lightScheme.error, lightScheme.onError),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrastRatio(darkScheme.error, darkScheme.onError),
      greaterThanOrEqualTo(4.5),
    );
  });

  for (final entry in <String, ThemeData>{
    'light': residentTheme(),
    'dark': residentDarkTheme(),
  }.entries) {
    testWidgets(
      'Shared Explore controls pass tap-target and labeled-target guidelines (${entry.key})',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          final controller = TextEditingController();
          addTearDown(controller.dispose);

          await tester.pumpWidget(
            MaterialApp(
              theme: entry.value,
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      HulamFloatingSearchBar(
                        controller: controller,
                        hintText: 'Search equipment',
                        filterTooltip: 'Select rental dates',
                        hasActiveFilter: true,
                        onFilterTap: () {},
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          HulamCategoryCircle(
                            icon: Icons.calendar_today_outlined,
                            label: 'Weekend',
                            selected: true,
                            onTap: () {},
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const HulamMetricRow(
                        items: [
                          HulamMetricItem(value: '5', label: 'Active'),
                          HulamMetricItem(value: '2', label: 'Listings'),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'AuthScreen passes tap-target and labeled-target guidelines (${entry.key})',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: entry.value,
              home: const AuthScreen(
                auth: null,
                session: null,
                sessionError: false,
              ),
            ),
          );
          await tester.pumpAndSettle();

          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        } finally {
          handle.dispose();
        }
      },
    );
  }
}
