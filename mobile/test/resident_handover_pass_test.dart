import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/resident_handover_pass.dart';
import 'package:hulam/resident_request_history.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets(
    'owner sees locked release bridge until PayMongo GCash deposit settles in Handover Pass',
    (tester) async {
      var depositConfirmed = false;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path == '/rest/v1/equipment_requests') {
              return _jsonResponse(request, {
                'request_id': 91,
                'request_type': 'rent',
                'request_status': 'approved',
                'requested_start_date': '2026-11-28',
                'requested_end_date': '2026-11-29',
                'equipment_transactions': [
                  {
                    'transaction_status': 'awaiting_release',
                    'deposit_amount': 100,
                    'payment_status': depositConfirmed ? 'paid' : 'unpaid',
                    'deposit_confirmed_at': depositConfirmed
                        ? '2026-11-24T14:00:00Z'
                        : null,
                    'return_due_at': '2026-11-29T15:59:00Z',
                  },
                ],
                'equipment_listings': {'item_name': 'Heavy-Duty Folding Table'},
              });
            }
            throw StateError('Unexpected path: ${request.url.path}');
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      final initialData = HandoverPassData.fromRow({
        'request_id': 91,
        'request_type': 'rent',
        'request_status': 'approved',
        'requested_start_date': '2026-11-28',
        'requested_end_date': '2026-11-29',
        'equipment_transactions': [
          {
            'transaction_status': 'awaiting_release',
            'deposit_amount': 100,
            'payment_status': 'unpaid',
            'deposit_confirmed_at': null,
            'return_due_at': '2026-11-29T15:59:00Z',
          },
        ],
        'equipment_listings': {'item_name': 'Heavy-Duty Folding Table'},
      }, isOwner: true);

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentHandoverPassScreen(
            client: client,
            initialData: initialData,
          ),
        ),
      );

      expect(find.text('Waiting on borrower · Step 2 of 4'), findsOneWidget);
      expect(find.text('1. Request approved'), findsOneWidget);
      expect(find.text('Confirm deposit received'), findsNothing);
      expect(
        find.text(
          '3. Release item is locked until the borrower settles the deposit via PayMongo GCash.',
        ),
        findsOneWidget,
      );

      // Simulate PayMongo GCash webhook settling deposit, then owner refreshes.
      depositConfirmed = true;
      await tester.ensureVisible(find.text('Refresh handover status'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Refresh handover status'));
      await tester.pumpAndSettle();

      expect(find.text('Action needed · Step 3 of 4'), findsOneWidget);
      expect(find.text('Release item now'), findsOneWidget);
    },
  );

  testWidgets('Activity Queue filters tabs and opens Handover Pass on tap', (
    tester,
  ) async {
    const authUserId = '453831b0-1580-4efe-bd04-c8c43171c930';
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
                  'request_id': 72,
                  'request_type': 'rent',
                  'request_status': 'approved',
                  'requested_start_date': '2026-11-28',
                  'requested_end_date': '2026-11-29',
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
                  'equipment_listings': {'item_name': 'Step ladder'},
                },
              ]);
            default:
              throw StateError('Unexpected path: ${request.url.path}');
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

    expect(find.bySemanticsLabel('Action needed (1)'), findsOneWidget);
    expect(find.bySemanticsLabel('History (1)'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Action needed (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Garden rake'), findsOneWidget);
    expect(find.text('Step ladder'), findsNothing);

    await tester.tap(find.text('Garden rake'));
    await tester.pumpAndSettle();
    expect(find.text('Action needed · Step 2 of 4'), findsOneWidget);
    expect(find.text('Pay ₱100 via GCash (PayMongo)'), findsOneWidget);
    expect(find.text('Refresh handover status'), findsOneWidget);
  });

  testWidgets(
    'Activity Queue and Handover Pass display neighbor name and agreed fee',
    (tester) async {
      const authUserId = '453831b0-1580-4efe-bd04-c8c43171c930';
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            switch (request.url.path) {
              case '/rest/v1/equipment_requests':
                return _jsonResponse(request, [
                  {
                    'request_id': 91,
                    'request_type': 'rent',
                    'request_status': 'approved',
                    'requested_start_date': '2026-11-28',
                    'requested_end_date': '2026-11-29',
                    'equipment_transactions': [
                      {
                        'transaction_status': 'awaiting_release',
                        'deposit_confirmed_at': null,
                        'return_due_at': '2026-11-29T15:59:00Z',
                        'agreed_rental_fee': 300,
                      },
                    ],
                    'equipment_listings': {
                      'item_name': 'Heavy-Duty Folding Table',
                    },
                  },
                ]);
              case '/rest/v1/rpc/booking_counterpart_names':
                return _jsonResponse(request, [
                  {'request_id': 91, 'counterpart_name': 'Marco Reyes'},
                ]);
              default:
                throw StateError('Unexpected path: ${request.url.path}');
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
            ownerListingId: 11,
            onBack: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Borrower: Marco Reyes · ₱300'), findsOneWidget);

      await tester.tap(find.text('Heavy-Duty Folding Table'));
      await tester.pumpAndSettle();

      expect(find.text('Borrower: Marco Reyes'), findsOneWidget);
      expect(find.text('Agreed fee'), findsOneWidget);
      expect(find.text('₱300'), findsOneWidget);
    },
  );

  testWidgets(
    'Handover Pass shows GCash settlement badge and isolates busy labels per button',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 915);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final paidPass = HandoverPassData.fromRow({
        'request_id': 92,
        'request_type': 'rent',
        'request_status': 'approved',
        'requested_start_date': '2026-11-28',
        'requested_end_date': '2026-11-29',
        'equipment_transactions': [
          {
            'transaction_status': 'awaiting_release',
            'deposit_confirmed_at': '2026-11-28T10:00:00Z',
            'return_due_at': '2026-11-29T15:59:00Z',
            'agreed_rental_fee': 400,
            'service_fee': 20,
            'payment_status': 'paid',
          },
        ],
        'equipment_listings': {'item_name': 'Portable Speaker'},
      }, isOwner: false);

      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path == '/rest/v1/equipment_requests') {
              await Future<void>.delayed(const Duration(milliseconds: 50));
              return _jsonResponse(request, {
                'request_id': 93,
                'request_type': 'rent',
                'request_status': 'approved',
                'requested_start_date': '2026-11-28',
                'requested_end_date': '2026-11-29',
                'equipment_transactions': [
                  {
                    'transaction_status': 'awaiting_release',
                    'deposit_confirmed_at': null,
                    'return_due_at': '2026-11-29T15:59:00Z',
                    'agreed_rental_fee': 400,
                    'service_fee': 20,
                    'payment_status': 'pending',
                  },
                ],
                'equipment_listings': {'item_name': 'Portable Speaker'},
              });
            }
            throw StateError('Unexpected path: ${request.url.path}');
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentHandoverPassScreen(
            client: client,
            initialData: paidPass,
          ),
        ),
      );

      expect(find.text('GCash payment settled'), findsOneWidget);

      final unpaidPass = HandoverPassData.fromRow({
        'request_id': 93,
        'request_type': 'rent',
        'request_status': 'approved',
        'requested_start_date': '2026-11-28',
        'requested_end_date': '2026-11-29',
        'equipment_transactions': [
          {
            'transaction_status': 'awaiting_release',
            'deposit_confirmed_at': null,
            'return_due_at': '2026-11-29T15:59:00Z',
            'agreed_rental_fee': 400,
            'service_fee': 20,
            'payment_status': 'unpaid',
          },
        ],
        'equipment_listings': {'item_name': 'Portable Speaker'},
      }, isOwner: false);

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentHandoverPassScreen(
            key: const ValueKey('unpaid'),
            client: client,
            initialData: unpaidPass,
          ),
        ),
      );

      await tester.ensureVisible(find.text('Refresh handover status'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Refresh handover status'));
      await tester.pump();

      expect(find.text('Refreshing…'), findsOneWidget);
      expect(find.text('Opening PayMongo GCash…'), findsNothing);
      expect(find.text('Pay ₱520 via GCash (PayMongo)'), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.text('GCash payment pending'), findsOneWidget);
    },
  );

  testWidgets(
    'cancelled Handover Pass hides upcoming return step, shows failed GCash chip, and stacks meta cards at 1.6x text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async => _jsonResponse(request, {})),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      final cancelledPass = HandoverPassData.fromRow({
        'request_id': 94,
        'request_type': 'borrow',
        'request_status': 'cancelled',
        'requested_start_date': '2026-11-28',
        'requested_end_date': '2026-11-29',
        'equipment_transactions': [],
        'equipment_listings': {'item_name': 'Extension Cord'},
      }, isOwner: false);

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: ResidentHandoverPassScreen(
            client: client,
            initialData: cancelledPass,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Closed · Request cancelled'), findsOneWidget);
      expect(find.text('4. Mark returned'), findsNothing);
      expect(tester.takeException(), isNull);

      final failedPaymongoPass = HandoverPassData.fromRow({
        'request_id': 95,
        'request_type': 'rent',
        'request_status': 'approved',
        'requested_start_date': '2026-11-28',
        'requested_end_date': '2026-11-29',
        'equipment_transactions': [
          {
            'transaction_status': 'awaiting_release',
            'deposit_confirmed_at': null,
            'return_due_at': '2026-11-29T15:59:00Z',
            'agreed_rental_fee': 300,
            'service_fee': 15,
            'payment_status': 'failed',
          },
        ],
        'equipment_listings': {'item_name': 'Pressure Washer'},
      }, isOwner: false);

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentHandoverPassScreen(
            key: const ValueKey('failed-pay'),
            client: client,
            initialData: failedPaymongoPass,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('GCash payment failed — try again'), findsOneWidget);
      expect(find.text('Pay ₱415 via GCash (PayMongo)'), findsOneWidget);
    },
  );

  testWidgets(
    'Handover Pass scales cleanly at 1.6x text with completed steps and confirms advance action',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final futureDue = DateTime.now().toUtc().add(const Duration(days: 2));
      final futureDueIso = futureDue.toIso8601String();
      var released = false;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path == '/rest/v1/rpc/advance_equipment_request') {
              released = true;
              return _jsonResponse(request, {});
            }
            if (request.url.path == '/rest/v1/equipment_requests') {
              return _jsonResponse(request, {
                'request_id': 95,
                'request_type': 'borrow',
                'request_status': 'approved',
                'requested_start_date': '2026-11-28',
                'requested_end_date': '2026-11-29',
                'equipment_transactions': [
                  {
                    'transaction_status': released
                        ? 'released'
                        : 'awaiting_release',
                    'deposit_confirmed_at': '2026-11-28T10:00:00Z',
                    'released_at': released ? '2026-11-28T10:30:00Z' : null,
                    'return_due_at': futureDueIso,
                  },
                ],
                'equipment_listings': {'item_name': 'Cordless Drill Set'},
              });
            }
            throw StateError('Unexpected path: ${request.url.path}');
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      final readyToRelease = HandoverPassData.fromRow({
        'request_id': 95,
        'request_type': 'borrow',
        'request_status': 'approved',
        'requested_start_date': '2026-11-28',
        'requested_end_date': '2026-11-29',
        'equipment_transactions': [
          {
            'transaction_status': 'awaiting_release',
            'deposit_confirmed_at': '2026-11-28T10:00:00Z',
            'return_due_at': futureDueIso,
          },
        ],
        'equipment_listings': {'item_name': 'Cordless Drill Set'},
      }, isOwner: true);

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: ResidentHandoverPassScreen(
            client: client,
            initialData: readyToRelease,
          ),
        ),
      );

      expect(find.text('2. In-person deposit confirmed'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        find.widgetWithText(FilledButton, 'Release item now'),
        200,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Release item now'));
      await tester.pumpAndSettle();

      expect(find.text('Item marked released.'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Action needed · Step 4 of 4'),
        -200,
      );
      await tester.pumpAndSettle();
      expect(find.text('Action needed · Step 4 of 4'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'owner can rate borrower after item is returned in Handover Pass',
    (tester) async {
      Map<String, dynamic>? submittedPayload;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path ==
                '/rest/v1/rpc/get_booking_borrower_rating') {
              return _jsonResponse(request, []);
            }
            if (request.url.path == '/rest/v1/rpc/submit_borrower_rating') {
              submittedPayload =
                  jsonDecode(request.body) as Map<String, dynamic>;
              return _jsonResponse(request, 12);
            }
            throw StateError('Unexpected path: ${request.url.path}');
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      final returnedPass = HandoverPassData.fromRow({
        'request_id': 98,
        'request_type': 'borrow',
        'request_status': 'approved',
        'requested_start_date': '2026-11-28',
        'requested_end_date': '2026-11-29',
        'counterpart_name': 'Ana Santos',
        'borrower_avg_rating': 4.8,
        'borrower_rating_count': 5,
        'equipment_transactions': [
          {
            'transaction_status': 'returned',
            'deposit_confirmed_at': '2026-11-28T09:00:00Z',
            'released_at': '2026-11-28T10:00:00Z',
            'returned_at': '2026-11-29T12:00:00Z',
            'return_due_at': '2026-11-29T15:59:00Z',
            'deposit_amount': 100,
            'payment_status': 'paid',
          },
        ],
        'equipment_listings': {'item_name': 'Folding Ladder'},
      }, isOwner: true);

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentHandoverPassScreen(
            client: client,
            initialData: returnedPass,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('4.8 (5) · Trusted'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Submit borrower rating'), 200);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('4 stars'));
      await tester.enterText(find.byType(TextField), 'Returned clean on time');
      await tester.tap(find.text('Submit borrower rating'));
      await tester.pumpAndSettle();

      expect(submittedPayload, {
        'target_request_id': 98,
        'target_rating': 4,
        'target_comment': 'Returned clean on time',
      });
      expect(find.text('Your rating for this borrower'), findsOneWidget);
      expect(find.text('4 / 5'), findsOneWidget);
      expect(find.text('Returned clean on time'), findsOneWidget);
    },
  );

  testWidgets(
    'borrower can request early return while released and cannot confirm return',
    (tester) async {
      Map<String, dynamic>? earlyReturnPayload;
      var requested = false;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path == '/rest/v1/rpc/get_my_wallet_summary') {
              return _jsonResponse(request, []);
            }
            if (request.url.path == '/rest/v1/rpc/request_early_return') {
              earlyReturnPayload =
                  jsonDecode(request.body) as Map<String, dynamic>;
              requested = true;
              return _jsonResponse(request, null);
            }
            if (request.url.path == '/rest/v1/equipment_requests') {
              return _jsonResponse(request, {
                'request_id': 120,
                'request_type': 'borrow',
                'request_status': 'approved',
                'requested_start_date': '2026-12-08',
                'requested_end_date': '2026-12-10',
                'equipment_transactions': {
                  'transaction_status': 'released',
                  'deposit_confirmed_at': '2026-12-08T08:00:00Z',
                  'released_at': '2026-12-08T09:00:00Z',
                  'return_due_at': '2026-12-10T15:59:00Z',
                  'deposit_amount': 100,
                  'payment_status': 'paid',
                  'early_return_requested_at': requested
                      ? '2026-12-08T11:00:00Z'
                      : null,
                  'early_return_note': requested
                      ? 'Done using early, ready for drop-off'
                      : null,
                },
                'equipment_listings': {'item_name': 'Pressure Washer'},
              });
            }
            throw StateError('Unexpected path: ${request.url.path}');
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      final releasedPass = HandoverPassData.fromRow({
        'request_id': 120,
        'request_type': 'borrow',
        'request_status': 'approved',
        'requested_start_date': '2026-12-08',
        'requested_end_date': '2026-12-10',
        'equipment_transactions': [
          {
            'transaction_status': 'released',
            'deposit_confirmed_at': '2026-12-08T08:00:00Z',
            'released_at': '2026-12-08T09:00:00Z',
            'return_due_at': '2026-12-10T15:59:00Z',
            'deposit_amount': 100,
            'payment_status': 'paid',
          },
        ],
        'equipment_listings': {'item_name': 'Pressure Washer'},
      }, isOwner: false);

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentHandoverPassScreen(
            client: client,
            initialData: releasedPass,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Confirm item returned'), findsNothing);
      expect(find.text('Mark item returned'), findsNothing);

      await tester.scrollUntilVisible(find.text('Request early return'), 200);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Request early return'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextField).last,
        'Done using early, ready for drop-off',
      );
      await tester.tap(find.text('Send early return request'));
      await tester.pumpAndSettle();

      expect(earlyReturnPayload?['target_request_id'], 120);
      expect(
        earlyReturnPayload?['note'],
        'Done using early, ready for drop-off',
      );
      expect(find.text('Early return requested'), findsOneWidget);
      expect(
        find.textContaining('Done using early, ready for drop-off'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'awaiting deposit shows tier discount, trust points, and wallet balance options',
    (tester) async {
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path == '/rest/v1/rpc/get_my_wallet_summary') {
              return _jsonResponse(request, [
                {
                  'user_id': 7,
                  'xp': 200,
                  'trust_points': 150,
                  'balance_php': 300,
                  'level': 2,
                  'level_title': 'Active Sharer',
                  'discount_percent': 5,
                  'floor_xp': 150,
                  'next_level_xp': 350,
                  'can_publish_paid_rentals': true,
                },
              ]);
            }
            throw StateError('Unexpected path: ${request.url.path}');
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      final awaitingPass = HandoverPassData.fromRow({
        'request_id': 121,
        'request_type': 'borrow',
        'request_status': 'approved',
        'requested_start_date': '2026-12-08',
        'requested_end_date': '2026-12-09',
        'equipment_transactions': [
          {
            'transaction_status': 'awaiting_release',
            'return_due_at': '2026-12-09T15:59:00Z',
            'deposit_amount': 95,
            'original_deposit_amount': 100,
            'discount_percent': 5,
            'payment_status': 'unpaid',
          },
        ],
        'equipment_listings': {'item_name': 'Cordless Drill'},
      }, isOwner: false);

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentHandoverPassScreen(
            client: client,
            initialData: awaitingPass,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('5% tier discount'), findsOneWidget);
      expect(
        find.textContaining('Use 95 Trust Points for deposit (non-refundable)'),
        findsOneWidget,
      );
      expect(find.textContaining('Pay ₱95 via On-App Balance'), findsOneWidget);
    },
  );

  testWidgets(
    'returned booking with Trust Points deposit states deposit is non-refundable',
    (tester) async {
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path ==
                '/rest/v1/rpc/get_booking_borrower_rating') {
              return _jsonResponse(request, []);
            }
            if (request.url.path == '/rest/v1/rpc/get_my_wallet_summary') {
              return _jsonResponse(request, []);
            }
            throw StateError('Unexpected path: ${request.url.path}');
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      final returnedPtsPass = HandoverPassData.fromRow({
        'request_id': 122,
        'request_type': 'borrow',
        'request_status': 'approved',
        'requested_start_date': '2026-12-08',
        'requested_end_date': '2026-12-09',
        'equipment_transactions': [
          {
            'transaction_status': 'returned',
            'deposit_confirmed_at': '2026-12-08T08:00:00Z',
            'released_at': '2026-12-08T09:00:00Z',
            'returned_at': '2026-12-08T15:00:00Z',
            'return_due_at': '2026-12-09T15:59:00Z',
            'deposit_amount': 0,
            'trust_points_used': 95,
            'deposit_is_refundable': false,
            'payment_status': 'paid',
          },
        ],
        'equipment_listings': {'item_name': 'Cordless Drill'},
      }, isOwner: false);

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentHandoverPassScreen(
            client: client,
            initialData: returnedPtsPass,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('95 Trust Points (non-refundable)'),
        findsWidgets,
      );
    },
  );

  testWidgets(
    'lender sees early return request and confirms return via sheet',
    (tester) async {
      Map<String, dynamic>? confirmPayload;
      var returned = false;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path == '/rest/v1/rpc/get_my_wallet_summary') {
              return _jsonResponse(request, []);
            }
            if (request.url.path ==
                '/rest/v1/rpc/get_booking_borrower_rating') {
              return _jsonResponse(request, []);
            }
            if (request.url.path == '/rest/v1/rpc/confirm_equipment_return') {
              confirmPayload = jsonDecode(request.body) as Map<String, dynamic>;
              returned = true;
              return _jsonResponse(request, null);
            }
            if (request.url.path == '/rest/v1/equipment_requests') {
              return _jsonResponse(request, {
                'request_id': 130,
                'request_type': 'borrow',
                'request_status': 'approved',
                'requested_start_date': '2026-12-08',
                'requested_end_date': '2026-12-10',
                'equipment_transactions': {
                  'transaction_status': returned ? 'returned' : 'released',
                  'deposit_confirmed_at': '2026-12-08T08:00:00Z',
                  'released_at': '2026-12-08T09:00:00Z',
                  'returned_at': returned ? '2026-12-08T12:00:00Z' : null,
                  'return_due_at': '2026-12-10T15:59:00Z',
                  'deposit_amount': 100,
                  'payment_status': 'paid',
                  'early_return_requested_at': '2026-12-08T11:00:00Z',
                  'early_return_note': 'Dropped at Purok 3 gate',
                },
                'equipment_listings': {'item_name': 'Circular Saw'},
              });
            }
            throw StateError('Unexpected path: ${request.url.path}');
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      final lenderPass = HandoverPassData.fromRow({
        'request_id': 130,
        'request_type': 'borrow',
        'request_status': 'approved',
        'requested_start_date': '2026-12-08',
        'requested_end_date': '2026-12-10',
        'equipment_transactions': [
          {
            'transaction_status': 'released',
            'deposit_confirmed_at': '2026-12-08T08:00:00Z',
            'released_at': '2026-12-08T09:00:00Z',
            'return_due_at': '2026-12-10T15:59:00Z',
            'deposit_amount': 100,
            'payment_status': 'paid',
            'early_return_requested_at': '2026-12-08T11:00:00Z',
            'early_return_note': 'Dropped at Purok 3 gate',
          },
        ],
        'equipment_listings': {'item_name': 'Circular Saw'},
      }, isOwner: true);

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentHandoverPassScreen(
            client: client,
            initialData: lenderPass,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Early return requested'), findsOneWidget);
      expect(find.text('Dropped at Purok 3 gate'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.widgetWithText(FilledButton, 'Confirm item returned'),
        200,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, 'Confirm item returned'),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.widgetWithText(FilledButton, 'Confirm item returned').last,
      );
      await tester.pumpAndSettle();

      expect(confirmPayload, {'target_request_id': 130});
      expect(find.text('Return confirmed.'), findsOneWidget);
      expect(find.text('Completed · Returned'), findsOneWidget);
    },
  );

  testWidgets(
    'borrower settles free borrow using Trust Points and updates UI labels',
    (tester) async {
      Map<String, dynamic>? settlePayload;
      var settled = false;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path == '/rest/v1/rpc/get_my_wallet_summary') {
              return _jsonResponse(request, [
                {
                  'user_id': 7,
                  'xp': 200,
                  'trust_points': settled ? 55 : 150,
                  'balance_php': 0,
                  'level': 2,
                  'level_title': 'Active Sharer',
                  'discount_percent': 5,
                  'floor_xp': 150,
                  'next_level_xp': 350,
                  'can_publish_paid_rentals': true,
                },
              ]);
            }
            if (request.url.path == '/rest/v1/rpc/settle_booking_payment') {
              settlePayload = jsonDecode(request.body) as Map<String, dynamic>;
              settled = true;
              return _jsonResponse(request, [
                {
                  'payment_status': 'paid',
                  'deposit_confirmed': true,
                  'remaining_payable': 0,
                },
              ]);
            }
            if (request.url.path == '/rest/v1/equipment_requests') {
              return _jsonResponse(request, {
                'request_id': 131,
                'request_type': 'borrow',
                'request_status': 'approved',
                'requested_start_date': '2026-12-08',
                'requested_end_date': '2026-12-09',
                'equipment_transactions': {
                  'transaction_status': 'awaiting_release',
                  'deposit_confirmed_at': settled
                      ? '2026-12-08T09:00:00Z'
                      : null,
                  'return_due_at': '2026-12-09T15:59:00Z',
                  'deposit_amount': settled ? 0 : 95,
                  'original_deposit_amount': 100,
                  'discount_percent': 5,
                  'trust_points_used': settled ? 95 : 0,
                  'deposit_is_refundable': !settled,
                  'payment_method': settled ? 'trust_points' : 'paymongo',
                  'payment_status': settled ? 'paid' : 'unpaid',
                },
                'equipment_listings': {'item_name': 'Garden Shears'},
              });
            }
            throw StateError('Unexpected path: ${request.url.path}');
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      final awaitingPass = HandoverPassData.fromRow({
        'request_id': 131,
        'request_type': 'borrow',
        'request_status': 'approved',
        'requested_start_date': '2026-12-08',
        'requested_end_date': '2026-12-09',
        'equipment_transactions': [
          {
            'transaction_status': 'awaiting_release',
            'return_due_at': '2026-12-09T15:59:00Z',
            'deposit_amount': 95,
            'original_deposit_amount': 100,
            'discount_percent': 5,
            'payment_status': 'unpaid',
          },
        ],
        'equipment_listings': {'item_name': 'Garden Shears'},
      }, isOwner: false);

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentHandoverPassScreen(
            client: client,
            initialData: awaitingPass,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Use 95 Trust Points for deposit (non-refundable)'),
        200,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Use 95 Trust Points for deposit (non-refundable)'),
      );
      await tester.pumpAndSettle();

      expect(settlePayload, {
        'target_request_id': 131,
        'use_trust_points_for_deposit': true,
        'use_wallet_balance': false,
      });
      await tester.scrollUntilVisible(
        find.text('2. Trust Points deposit settled'),
        -200,
      );
      await tester.pumpAndSettle();
      expect(find.text('2. Trust Points deposit settled'), findsOneWidget);
      expect(find.text('Trust Points deposit settled'), findsOneWidget);
    },
  );

  testWidgets(
    'borrower settles booking using On-App Balance and updates UI labels',
    (tester) async {
      Map<String, dynamic>? settlePayload;
      var settled = false;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path == '/rest/v1/rpc/get_my_wallet_summary') {
              return _jsonResponse(request, [
                {
                  'user_id': 7,
                  'xp': 200,
                  'trust_points': 20,
                  'balance_php': settled ? 205 : 300,
                  'level': 2,
                  'level_title': 'Active Sharer',
                  'discount_percent': 5,
                  'floor_xp': 150,
                  'next_level_xp': 350,
                  'can_publish_paid_rentals': true,
                },
              ]);
            }
            if (request.url.path == '/rest/v1/rpc/settle_booking_payment') {
              settlePayload = jsonDecode(request.body) as Map<String, dynamic>;
              settled = true;
              return _jsonResponse(request, [
                {
                  'payment_status': 'paid',
                  'deposit_confirmed': true,
                  'remaining_payable': 0,
                },
              ]);
            }
            if (request.url.path == '/rest/v1/equipment_requests') {
              return _jsonResponse(request, {
                'request_id': 132,
                'request_type': 'borrow',
                'request_status': 'approved',
                'requested_start_date': '2026-12-08',
                'requested_end_date': '2026-12-09',
                'equipment_transactions': {
                  'transaction_status': 'awaiting_release',
                  'deposit_confirmed_at': settled
                      ? '2026-12-08T09:00:00Z'
                      : null,
                  'return_due_at': '2026-12-09T15:59:00Z',
                  'deposit_amount': 95,
                  'discount_percent': 5,
                  'payment_method': settled ? 'wallet' : 'paymongo',
                  'payment_status': settled ? 'paid' : 'unpaid',
                },
                'equipment_listings': {'item_name': 'Step Ladder'},
              });
            }
            throw StateError('Unexpected path: ${request.url.path}');
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      final awaitingPass = HandoverPassData.fromRow({
        'request_id': 132,
        'request_type': 'borrow',
        'request_status': 'approved',
        'requested_start_date': '2026-12-08',
        'requested_end_date': '2026-12-09',
        'equipment_transactions': [
          {
            'transaction_status': 'awaiting_release',
            'return_due_at': '2026-12-09T15:59:00Z',
            'deposit_amount': 95,
            'discount_percent': 5,
            'payment_status': 'unpaid',
          },
        ],
        'equipment_listings': {'item_name': 'Step Ladder'},
      }, isOwner: false);

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentHandoverPassScreen(
            client: client,
            initialData: awaitingPass,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Pay ₱95 via On-App Balance'),
        200,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pay ₱95 via On-App Balance'));
      await tester.pumpAndSettle();

      expect(settlePayload, {
        'target_request_id': 132,
        'use_trust_points_for_deposit': false,
        'use_wallet_balance': true,
      });
      await tester.scrollUntilVisible(
        find.text('2. Paid via On-App Balance'),
        -200,
      );
      await tester.pumpAndSettle();
      expect(find.text('2. Paid via On-App Balance'), findsOneWidget);
      expect(find.text('On-App Balance payment settled'), findsOneWidget);
    },
  );

  testWidgets(
    'paid rental with Trust Points deposit shows remaining GCash payable and wallet strip at 1.6x scale',
    (tester) async {
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path == '/rest/v1/rpc/get_my_wallet_summary') {
              return _jsonResponse(request, [
                {
                  'user_id': 7,
                  'xp': 200,
                  'trust_points': 50,
                  'balance_php': 40,
                  'level': 2,
                  'level_title': 'Active Sharer',
                  'discount_percent': 5,
                  'floor_xp': 150,
                  'next_level_xp': 350,
                  'can_publish_paid_rentals': true,
                },
              ]);
            }
            throw StateError('Unexpected path: ${request.url.path}');
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      final rentalPass = HandoverPassData.fromRow({
        'request_id': 133,
        'request_type': 'rent',
        'request_status': 'approved',
        'requested_start_date': '2026-12-08',
        'requested_end_date': '2026-12-09',
        'equipment_transactions': [
          {
            'transaction_status': 'awaiting_release',
            'return_due_at': '2026-12-09T15:59:00Z',
            'deposit_amount': 0,
            'trust_points_used': 95,
            'deposit_is_refundable': false,
            'agreed_rental_fee': 190,
            'service_fee': 10,
            'discount_percent': 5,
            'payment_status': 'unpaid',
          },
        ],
        'equipment_listings': {'item_name': 'Concrete Mixer'},
      }, isOwner: false);

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
            child: ResidentHandoverPassScreen(
              client: client,
              initialData: rentalPass,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining(
          'Deposit covered (95 Trust Points, non-refundable)',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Your On-App Balance: ₱40 · Trust Points: 50 pts'),
        findsOneWidget,
      );
      expect(find.text('Pay ₱200 via GCash (PayMongo)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

http.Response _jsonResponse(
  http.Request request,
  Object? body, [
  int statusCode = 200,
]) => http.Response(
  jsonEncode(body),
  statusCode,
  headers: {'content-type': 'application/json'},
  request: request,
);
