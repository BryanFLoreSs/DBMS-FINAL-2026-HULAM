import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hulam/main.dart';

void main() {
  testWidgets('filtering a blocked day hides the drill until dates clear', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1100);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const HulamApp());

    Future<void> tap(Finder finder) async {
      await tester.tap(finder.hitTestable().first);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Enter resident preview'));
    final drill = find.text('DeWalt 18V Cordless Drill');
    expect(drill, findsOneWidget);
    await tap(find.text('Filter by dates'));
    final today = DateTime.now();
    final blockedDay = DateTime(today.year, today.month, today.day + 4);
    final day = find.text(blockedDay.day.toString()).hitTestable();
    final targetDay = blockedDay.month == today.month ? day.first : day.at(1);
    await tester.tap(targetDay);
    await tester.pumpAndSettle();
    await tester.tap(targetDay);
    await tester.pumpAndSettle();
    await tap(find.text('Save'));

    expect(drill, findsNothing);
    expect(find.text('Stihl Grass Cutter'), findsOneWidget);
    await tap(find.byTooltip('Clear date filter'));
    expect(drill, findsOneWidget);
  });
}
