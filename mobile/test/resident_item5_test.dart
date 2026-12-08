import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/resident_handover_pass.dart';
import 'package:hulam/hulam_floating_nav_bar.dart';
import 'package:hulam/resident_owner_listings.dart';
import 'package:hulam/resident_request_history.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets(
    'unified owner inbox loads incoming requests across all owned listings',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 915);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      const authUserId = '853831b0-1580-4efe-bd04-c8c43171c930';
      Uri? requestsUri;

      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            switch (request.url.path) {
              case '/rest/v1/user_accounts':
                return _jsonResponse(request, {'user_id': 42});
              case '/rest/v1/equipment_categories':
                return _jsonResponse(request, []);
              case '/rest/v1/equipment_listings':
                return _jsonResponse(request, [
                  {
                    'listing_id': 15,
                    'category_id': null,
                    'item_name': 'Cordless drill',
                    'description': '18V drill',
                    'offer_type': 'borrow',
                    'listing_status': 'active',
                    'rental_rate': null,
                    'rate_unit': null,
                  },
                ]);
              case '/rest/v1/rpc/my_listing_review_statuses':
                return _jsonResponse(request, []);
              case '/rest/v1/equipment_requests':
                requestsUri = request.url;
                return _jsonResponse(request, [
                  {
                    'request_id': 101,
                    'request_type': 'borrow',
                    'request_status': 'pending',
                    'requested_start_date': '2026-11-28',
                    'requested_end_date': '2026-11-29',
                    'equipment_transactions': [],
                    'equipment_listings': {'item_name': 'Cordless drill'},
                  },
                  {
                    'request_id': 102,
                    'request_type': 'rent',
                    'request_status': 'approved',
                    'requested_start_date': '2026-12-01',
                    'requested_end_date': '2026-12-02',
                    'equipment_transactions': [
                      {
                        'transaction_status': 'awaiting_release',
                        'return_due_at': '2026-12-02T15:59:00Z',
                        'agreed_rental_fee': 300,
                      },
                    ],
                    'equipment_listings': {'item_name': 'Folding table'},
                  },
                ]);
              case '/rest/v1/rpc/booking_counterpart_names':
                return _jsonResponse(request, []);
              default:
                throw StateError('Unexpected path: ${request.url.path}');
            }
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentOwnerListings(
            client: client,
            userId: authUserId,
            signingOut: false,
            onSignOut: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lending').first);
      await tester.pumpAndSettle();

      expect(requestsUri, isNotNull);
      expect(
        requestsUri!.queryParameters,
        containsPair('requester_id', 'neq.42'),
      );
      expect(find.byType(HulamFloatingNavBar), findsOneWidget);
      expect(find.text('Incoming requests'), findsOneWidget);
      expect(find.text('Cordless drill'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Folding table'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(ResidentRequestHistory),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Folding table'), findsOneWidget);
    },
  );

  testWidgets(
    'borrower can cancel a pending request from request list and handover pass',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 915);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      const authUserId = '853831b0-1580-4efe-bd04-c8c43171c930';
      final cancelCalls = <Map<String, dynamic>>[];
      var requestStatus = 'pending';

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
                    'request_id': 88,
                    'request_type': 'borrow',
                    'request_status': requestStatus,
                    'requested_start_date': '2026-11-28',
                    'requested_end_date': '2026-11-29',
                    'equipment_transactions': [],
                    'equipment_listings': {'item_name': 'Step ladder'},
                  },
                ]);
              case '/rest/v1/rpc/booking_counterpart_names':
                return _jsonResponse(request, []);
              case '/rest/v1/rpc/cancel_equipment_request':
                cancelCalls.add(
                  jsonDecode(request.body) as Map<String, dynamic>,
                );
                requestStatus = 'cancelled';
                return _jsonResponse(request, null);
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

      expect(find.text('Pending'), findsOneWidget);
      await tester.tap(find.text('Cancel request'));
      await tester.pumpAndSettle();
      expect(find.text('Cancel this request?'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Cancel request'));
      await tester.pumpAndSettle();

      expect(cancelCalls, [
        {'target_request_id': 88},
      ]);
      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.text('Closed · Request cancelled'), findsOneWidget);

      // Also verify cancellation inside Handover Pass on a pending request.
      final pendingPass = HandoverPassData.fromRow({
        'request_id': 89,
        'request_type': 'borrow',
        'request_status': 'pending',
        'requested_start_date': '2026-11-30',
        'requested_end_date': '2026-12-01',
        'equipment_transactions': [],
        'equipment_listings': {'item_name': 'Paint roller'},
      }, isOwner: false);

      bool? popped;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  popped = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                      builder: (_) => ResidentHandoverPassScreen(
                        client: client,
                        initialData: pendingPass,
                      ),
                    ),
                  );
                },
                child: const Text('Open pass'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open pass'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Cancel request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel request'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Cancel request'));
      await tester.pumpAndSettle();

      expect(cancelCalls.last, {'target_request_id': 89});
      expect(popped, isTrue);
    },
  );

  testWidgets('owner can hide and reactivate a listing from the editor', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    const authUserId = '853831b0-1580-4efe-bd04-c8c43171c930';
    var listingStatus = 'active';
    final statusCalls = <Map<String, dynamic>>[];

    final client = (await tester.runAsync(
      () async => SupabaseClient(
        'https://hulam.example.invalid',
        'sb_publishable_test',
        httpClient: MockClient((request) async {
          switch (request.url.path) {
            case '/rest/v1/user_accounts':
              return _jsonResponse(request, {'user_id': 42});
            case '/rest/v1/equipment_categories':
              return _jsonResponse(request, []);
            case '/rest/v1/equipment_listings':
              return _jsonResponse(request, [
                {
                  'listing_id': 15,
                  'category_id': null,
                  'item_name': 'Cordless drill',
                  'description': '18V drill',
                  'offer_type': 'borrow',
                  'listing_status': listingStatus,
                  'rental_rate': null,
                  'rate_unit': null,
                },
              ]);
            case '/rest/v1/rpc/my_listing_review_statuses':
              return _jsonResponse(request, []);
            case '/rest/v1/equipment_availability':
              return _jsonResponse(request, []);
            case '/storage/v1/object/list/equipment-photos':
              return _jsonResponse(request, []);
            case '/rest/v1/rpc/set_my_listing_status':
              final params = jsonDecode(request.body) as Map<String, dynamic>;
              statusCalls.add(params);
              listingStatus = params['new_status'] as String;
              return _jsonResponse(request, null);
            default:
              throw StateError('Unexpected path: ${request.url.path}');
          }
        }),
      ),
    ))!;
    addTearDown(() => tester.runAsync(client.dispose));

    await tester.pumpWidget(
      MaterialApp(
        home: ResidentOwnerListings(
          client: client,
          userId: authUserId,
          signingOut: false,
          onSignOut: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lending').first);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(HulamFloatingNavBar),
        matching: find.text('My listings'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    expect(find.text('Listing visibility'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);

    await tester.ensureVisible(find.text('Hide listing'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hide listing'));
    await tester.pumpAndSettle();
    expect(find.text('Hide this listing?'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Hide listing'));
    await tester.pumpAndSettle();

    expect(statusCalls.first, {'target_listing': 15, 'new_status': 'inactive'});
    expect(find.text('Hidden'), findsOneWidget);
    expect(find.text('Make listing active'), findsOneWidget);

    await tester.ensureVisible(find.text('Make listing active'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make listing active'));
    await tester.pumpAndSettle();

    expect(statusCalls.last, {'target_listing': 15, 'new_status': 'active'});
    expect(find.text('Active'), findsOneWidget);
  });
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
