import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/resident_request_history.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('borrowers see the status of their requests after retry', (
    tester,
  ) async {
    const authUserId = '453831b0-1580-4efe-bd04-c8c43171c930';
    final requests = <Uri>[];
    var requestAttempts = 0;
    final client = (await tester.runAsync(
      () async => SupabaseClient(
        'https://hulam.example.invalid',
        'sb_publishable_test',
        httpClient: MockClient((request) async {
          requests.add(request.url);
          switch (request.url.path) {
            case '/rest/v1/user_accounts':
              return _jsonResponse(request, {'user_id': 42});
            case '/rest/v1/equipment_requests':
              if (++requestAttempts == 1) {
                return _jsonResponse(request, {
                  'message': 'Access denied',
                }, 403);
              }
              return _jsonResponse(request, [
                {
                  'request_id': 72,
                  'request_type': 'rent',
                  'request_status': 'approved',
                  'requested_start_date': '2026-11-18',
                  'requested_end_date': '2026-11-19',
                  'equipment_transactions': [
                    {'transaction_status': 'awaiting_release'},
                  ],
                  'equipment_listings': {'item_name': 'Garden rake'},
                },
                {
                  'request_id': 71,
                  'request_type': 'borrow',
                  'request_status': 'declined',
                  'requested_start_date': '2026-11-16',
                  'requested_end_date': '2026-11-17',
                  'equipment_transactions': [],
                },
              ]);
            case '/rest/v1/rpc/booking_counterpart_names':
              return _jsonResponse(request, []);
            default:
              throw StateError('Unexpected request path: ${request.url.path}');
          }
        }),
      ),
    ))!;
    addTearDown(() => tester.runAsync(client.dispose));

    await tester.pumpWidget(
      MaterialApp(
        home: ResidentRequestHistory(
          client: client,
          authUserId: authUserId,
          onBack: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Could not load requests.'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(requestAttempts, 2, reason: 'Observed requests: $requests');
    expect(
      requests.first.queryParameters,
      containsPair('auth_user_id', 'eq.$authUserId'),
    );
    final equipmentRequest = requests.lastWhere(
      (uri) => uri.path == '/rest/v1/equipment_requests',
    );
    expect(
      equipmentRequest.queryParameters,
      containsPair('requester_id', 'eq.42'),
    );
    expect(find.text('Could not load requests.'), findsNothing);
    expect(
      equipmentRequest.queryParameters['select'],
      contains('equipment_listings(item_name)'),
    );
    expect(find.text('Garden rake'), findsOneWidget);
    expect(find.text('Rental request #72'), findsOneWidget);
    expect(find.text('Awaiting pickup'), findsOneWidget);
    expect(find.text('Borrowing request #71'), findsOneWidget);
    expect(find.text('Declined'), findsOneWidget);
  });
}

http.Response _jsonResponse(
  http.Request request,
  Object body, [
  int statusCode = 200,
]) => http.Response(
  jsonEncode(body),
  statusCode,
  headers: {'content-type': 'application/json'},
  request: request,
);
