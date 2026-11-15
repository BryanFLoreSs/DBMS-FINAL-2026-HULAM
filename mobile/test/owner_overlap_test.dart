import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hulam/main.dart';

void main() {
  testWidgets('an approved booking blocks a request sharing its end date', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const HulamApp());

    Future<void> tap(String label) async {
      await tester.tap(find.text(label).hitTestable().last);
      await tester.pumpAndSettle();
    }

    await tap('Enter resident preview');
    await tap('Owner');
    await tap('My listings');
    await tap('Add listing');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Equipment name'),
      'Garden rake',
    );
    await tap('Category');
    await tap('Garden equipment');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Description'),
      'Steel garden rake',
    );
    final save = find.text('Save listing');
    await tester.scrollUntilVisible(
      save,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tap('Save listing');
    expect(find.text('Garden rake'), findsOneWidget);
    expect(find.text('My listings'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tap('Garden rake');
    await tap('Marco Cruz');
    final approve = find.widgetWithText(FilledButton, 'Approve request');
    await tester.scrollUntilVisible(approve, 220);
    await tester.drag(find.byType(ListView).first, const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(approve).onPressed, isNotNull);
    await tap('Approve request');

    await tester.drag(find.byType(ListView).first, const Offset(0, 600));
    await tester.pumpAndSettle();
    await tap('Ernesto Tan');
    await tester.scrollUntilVisible(approve, 220);
    expect(tester.widget<FilledButton>(approve).onPressed, isNull);
    expect(find.textContaining('Already reserved for'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
