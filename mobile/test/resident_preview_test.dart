import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hulam/main.dart';

void main() {
  for (final approve in [true, false]) {
    testWidgets(
      approve
          ? 'a request can be approved, released, and returned'
          : 'a declined request is visible to the borrower',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 800);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(const HulamApp());

        Future<void> tap(String label, {bool scroll = false}) async {
          final matches = find.text(label);
          if (scroll && matches.evaluate().isEmpty) {
            await tester.scrollUntilVisible(matches, 120);
          }
          final target = matches.first;
          if (scroll && target.hitTestable().evaluate().isEmpty) {
            await Scrollable.ensureVisible(
              tester.element(target),
              alignment: 0.5,
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
          await tester.tap(target.hitTestable());
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        await tap('Enter resident preview');
        await tap('DeWalt 18V Cordless Drill', scroll: true);
        await tap('Request dates');
        await tap('Select dates');
        final today = DateTime.now();
        final day = find.text(today.day.toString()).hitTestable().first;
        await tester.tap(day);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(day);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tap('Save');
        await tap('Submit request');
        expect(find.text('Pending'), findsOneWidget);

        await tap('Owner');
        if (!approve) {
          await tap('Decline request', scroll: true);
          await tap('My requests');
          expect(find.text('Declined'), findsOneWidget);
          expect(find.text('The owner declined this request.'), findsOneWidget);
          expect(find.text('Dates approved'), findsNothing);
          return;
        }

        await tap('Approve request', scroll: true);
        expect(find.text('Awaiting pickup'), findsOneWidget);
        expect(find.text('Mark as released'), findsNothing);
        await tap('Confirm deposit received', scroll: true);
        expect(find.text('Deposit confirmed'), findsOneWidget);
        await tap('Mark as released', scroll: true);
        await tap('Mark as returned', scroll: true);
        await tap('My requests');
        expect(find.text('Returned'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
