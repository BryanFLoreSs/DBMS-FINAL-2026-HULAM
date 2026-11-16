import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/resident_request_history.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets(
    'owner approval reports a date conflict and reloads after retry',
    (tester) async {
      var attempts = 0;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            Object? body;
            var status = 200;
            switch (request.url.path) {
              case '/rest/v1/equipment_requests':
                expect(request.url.queryParameters['listing_id'], 'eq.42');
                body = [
                  {
                    'request_id': 7,
                    'request_type': 'borrow',
                    'request_status': attempts < 2 ? 'pending' : 'approved',
                    'requested_start_date': '2030-01-10',
                    'requested_end_date': '2030-01-11',
                  },
                ];
              case '/rest/v1/rpc/approve_equipment_request':
                expect(request.method, 'POST');
                expect(jsonDecode(request.body), {'target_request_id': 7});
                if (++attempts == 1) {
                  status = 409;
                  body = {'code': '23P01', 'message': 'Calendar conflict'};
                }
              default:
                throw StateError(
                  'Unexpected request path: ${request.url.path}',
                );
            }
            return http.Response(
              jsonEncode(body),
              status,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentRequestHistory(
            client: client,
            authUserId: 'test-owner',
            ownerListingId: 42,
            onBack: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> approve() async {
        await tester.tap(find.byTooltip('Decide request'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Approve'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Approve'));
        await tester.pumpAndSettle();
      }

      await approve();
      expect(
        find.text('These dates overlap a reservation or blocked dates.'),
        findsOneWidget,
      );
      expect(find.byTooltip('Decide request'), findsOneWidget);

      await approve();
      expect(attempts, 2);
      expect(find.text('Approved'), findsOneWidget);
      expect(find.byTooltip('Decide request'), findsNothing);
    },
  );
}
