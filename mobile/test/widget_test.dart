import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hulam/main.dart';

void main() {
  testWidgets('invalid Supabase configuration cannot submit sign-in', (
    tester,
  ) async {
    await tester.pumpWidget(const HulamApp(preview: false));

    expect(find.text('Connect Supabase to enable sign-in.'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Sign in'))
          .onPressed,
      isNull,
    );
    expect(find.text('Enter resident preview'), findsNothing);
  });
}
