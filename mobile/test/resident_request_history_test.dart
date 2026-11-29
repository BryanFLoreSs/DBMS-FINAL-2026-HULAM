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

  testWidgets(
    'Activity Queue scales cleanly at 1.6x text, offers Show all on empty filter, and confirms owner actions',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      const authUserId = '453831b0-1580-4efe-bd04-c8c43171c930';
      var approved = false;
      final rpcCalls = <Map<String, dynamic>>[];

      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            switch (request.url.path) {
              case '/rest/v1/user_accounts':
                return _jsonResponse(request, {'user_id': 42});
              case '/rest/v1/equipment_requests':
                return _jsonResponse(request, [
                  {
                    'request_id': 80,
                    'request_type': 'rent',
                    'request_status': approved ? 'approved' : 'pending',
                    'requested_start_date': '2026-11-28',
                    'requested_end_date': '2026-11-29',
                    'equipment_transactions': approved
                        ? [
                            {
                              'transaction_status': 'awaiting_release',
                              'deposit_confirmed_at': null,
                              'return_due_at': '2026-11-29T15:59:00Z',
                            },
                          ]
                        : [],
                    'equipment_listings': {'item_name': 'Pressure Washer'},
                  },
                ]);
              case '/rest/v1/rpc/booking_counterpart_names':
                return _jsonResponse(request, [
                  {'request_id': 80, 'counterpart_name': 'Ana Reyes'},
                ]);
              case '/rest/v1/rpc/advance_equipment_request':
                final params = jsonDecode(request.body) as Map<String, dynamic>;
                rpcCalls.add(params);
                approved = true;
                return _jsonResponse(request, {});
              default:
                throw StateError('Unexpected path: ${request.url.path}');
            }
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: ResidentRequestHistory(
            client: client,
            authUserId: authUserId,
            allIncoming: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Pressure Washer'), findsOneWidget);
      expect(find.text('Waiting (0)'), findsOneWidget);

      await tester.ensureVisible(find.text('Waiting (0)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Waiting (0)'));
      await tester.pumpAndSettle();

      expect(find.text('No matching requests'), findsOneWidget);
      expect(find.text('Show all'), findsOneWidget);

      await tester.ensureVisible(find.text('Show all'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show all'));
      await tester.pumpAndSettle();

      expect(find.text('Pressure Washer'), findsOneWidget);

      await tester.ensureVisible(find.text('Approve request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Approve request'));
      await tester.pumpAndSettle();

      expect(rpcCalls, [
        {'target_request_id': 80, 'action': 'approve'},
      ]);
      expect(
        find.text('Request approved. Awaiting deposit before pickup.'),
        findsOneWidget,
      );
    },
  );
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
