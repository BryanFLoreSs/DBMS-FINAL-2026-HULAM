import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hulam/hulam_skeleton.dart';

void main() {
  Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('skeleton list announces a loading label and shimmers', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      host(const HulamSkeletonList(label: 'Loading requests')),
    );

    expect(find.bySemanticsLabel('Loading requests'), findsOneWidget);
    expect(find.byType(HulamSkeletonBox), findsWidgets);
    expect(tester.binding.hasScheduledFrame, isTrue);
    semantics.dispose();
  });

  testWidgets('shimmer holds still under reduced motion', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    await tester.pumpWidget(
      host(
        const Column(
          children: [
            HulamSkeletonGrid(count: 2),
            Expanded(
              child: HulamSkeletonList(
                style: HulamSkeletonStyle.chat,
                count: 2,
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
