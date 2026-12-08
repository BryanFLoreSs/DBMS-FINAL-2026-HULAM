import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/account_deletion.dart';
import 'package:hulam/resident_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('resident requests account deletion, then cancels it', (
    tester,
  ) async {
    final calls = <String, Object?>{};
    var pending = false;

    http.Response json(http.Request request, Object? body) => http.Response(
      jsonEncode(body),
      200,
      headers: {'content-type': 'application/json'},
      request: request,
    );

    final client = (await tester.runAsync(
      () async => SupabaseClient(
        'https://hulam.example.invalid',
        'sb_publishable_test',
        httpClient: MockClient((request) async {
          final name = request.url.pathSegments.last;
          calls[name] = request.body.isEmpty ? null : jsonDecode(request.body);
          switch (name) {
            case 'get_my_account_deletion_request':
              return json(request, [
                if (pending)
                  {
                    'request_id': 7,
                    'status': 'pending',
                    'requested_at': '2026-12-09T02:00:00Z',
                  },
              ]);
            case 'request_my_account_deletion':
              pending = true;
              return json(request, 7);
            case 'cancel_my_account_deletion_request':
              pending = false;
              return json(request, null);
            default:
              return json(request, []);
          }
        }),
      ),
    ))!;
    addTearDown(client.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: residentTheme(),
        home: Scaffold(body: AccountDeletionTile(client: client)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Delete my account'), findsOneWidget);

    // Dismissing with "Keep my account" sends nothing.
    await tester.tap(find.text('Delete my account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep my account'));
    await tester.pumpAndSettle();
    expect(calls.containsKey('request_my_account_deletion'), isFalse);

    await tester.tap(find.text('Delete my account'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  Moving away  ');
    await tester.tap(find.text('Request deletion'));
    await tester.pumpAndSettle();

    expect(calls['request_my_account_deletion'], {'p_reason': 'Moving away'});
    expect(find.text('Deletion requested'), findsOneWidget);
    expect(find.textContaining('Tap to cancel'), findsOneWidget);

    await tester.tap(find.text('Deletion requested'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel request'));
    await tester.pumpAndSettle();

    expect(calls.containsKey('cancel_my_account_deletion_request'), isTrue);
    expect(find.text('Delete my account'), findsOneWidget);
  });
}
