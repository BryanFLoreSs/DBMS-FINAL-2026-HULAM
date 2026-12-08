import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/resident_borrowing.dart';
import 'package:hulam/hulam_floating_nav_bar.dart';
import 'package:hulam/resident_owner_listings.dart';
import 'package:hulam/resident_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets(
    'owner listings show pending, rejected with admin note, and live statuses',
    (tester) async {
      const authUserId = '453831b0-1580-4efe-bd04-c8c43171c930';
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
                    'listing_id': 11,
                    'item_name': 'Pending Folding Table',
                    'description': 'Six-foot utility table for events.',
                    'offer_type': 'rent',
                    'listing_status': 'active',
                    'rental_rate': 150,
                    'rate_unit': 'day',
                  },
                  {
                    'listing_id': 12,
                    'item_name': 'Rejected Impact Drill',
                    'description': 'Cordless drill with two batteries.',
                    'offer_type': 'borrow',
                    'listing_status': 'active',
                    'rental_rate': null,
                    'rate_unit': null,
                  },
                  {
                    'listing_id': 13,
                    'item_name': 'Live Grass Cutter',
                    'description': 'Brush cutter ready for yard cleanup.',
                    'offer_type': 'rent',
                    'listing_status': 'active',
                    'rental_rate': 200,
                    'rate_unit': 'day',
                  },
                ]);
              case '/rest/v1/rpc/my_listing_review_statuses':
                return _jsonResponse(request, [
                  {
                    'listing_id': 11,
                    'review_outcome': 'pending',
                    'notes': null,
                  },
                  {
                    'listing_id': 12,
                    'review_outcome': 'rejected',
                    'notes': 'Please add clearer lighting',
                  },
                  {
                    'listing_id': 13,
                    'review_outcome': 'approved',
                    'notes': null,
                  },
                ]);
              case '/rest/v1/equipment_availability':
                return _jsonResponse(request, []);
              case '/storage/v1/object/list/equipment-photos':
                return _jsonResponse(request, []);
              default:
                throw StateError(
                  'Unexpected request path: ${request.url.path}',
                );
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

      expect(find.text('Pending review'), findsOneWidget);
      expect(
        find.text('Hidden from Explore until admin approves.'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(find.text('Rejected'), 200);
      expect(find.text('Rejected'), findsOneWidget);
      expect(
        find.text('Admin note: Please add clearer lighting'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(find.text('Live'), 200);
      expect(find.text('Live'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Rejected Impact Drill'), -200);
      final rejectedCard = find.ancestor(
        of: find.text('Rejected Impact Drill'),
        matching: find.byType(Card),
      );
      await tester.scrollUntilVisible(
        find.descendant(of: rejectedCard, matching: find.text('Edit')),
        -200,
      );
      await tester.tap(
        find.descendant(of: rejectedCard, matching: find.text('Edit')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Listing rejected by admin'), findsOneWidget);
      expect(find.text('Please add clearer lighting'), findsOneWidget);
    },
  );

  testWidgets(
    'My listings scales cleanly at 1.6x text and updates review status on pull-to-refresh',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      const authUserId = '453831b0-1580-4efe-bd04-c8c43171c930';
      var approvedOnRefresh = false;
      var statusFetches = 0;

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
              case '/rest/v1/rpc/search_equipment_listings':
                return _jsonResponse(request, []);
              case '/rest/v1/equipment_listings':
                return _jsonResponse(request, [
                  {
                    'listing_id': 21,
                    'item_name': 'Folding Event Table 6ft',
                    'description': 'Sturdy folding table for barangay events.',
                    'offer_type': 'rent',
                    'listing_status': 'active',
                    'rental_rate': 150,
                    'rate_unit': 'day',
                  },
                ]);
              case '/rest/v1/rpc/my_listing_review_statuses':
                statusFetches++;
                return _jsonResponse(request, [
                  {
                    'listing_id': 21,
                    'review_outcome': approvedOnRefresh
                        ? 'approved'
                        : 'pending',
                    'notes': null,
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
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: ResidentOwnerListings(
            client: client,
            userId: authUserId,
            signingOut: false,
            onSignOut: () {},
            verificationStatus: 'pending',
            hasIdDocument: false,
            onOpenVerification: () {},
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

      final listScrollable = find
          .descendant(
            of: find.byType(RefreshIndicator),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Pending review'),
        200,
        scrollable: listScrollable,
      );
      expect(find.text('Pending review'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Incoming requests'),
        200,
        scrollable: listScrollable,
      );
      expect(find.text('Incoming requests'), findsOneWidget);

      approvedOnRefresh = true;
      await tester.scrollUntilVisible(
        find.text('Live now'),
        -500,
        scrollable: listScrollable,
      );
      await tester.drag(find.byType(RefreshIndicator), const Offset(0, 800));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(RefreshIndicator), const Offset(0, 300));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(statusFetches, 2);
      await tester.scrollUntilVisible(
        find.text('Live'),
        200,
        scrollable: listScrollable,
      );
      expect(find.text('Live'), findsOneWidget);
    },
  );

  testWidgets(
    'unverified resident sees ID verification CTA on product details and empty My listings',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 915);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      const authUserId = '453831b0-1580-4efe-bd04-c8c43171c930';
      var verifyCalls = 0;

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
              case '/rest/v1/rpc/search_equipment_listings':
                return _jsonResponse(request, [
                  {
                    'listing_id': 31,
                    'item_name': 'Cordless Jigsaw',
                    'description': 'Clean wood-cutting saw.',
                    'rental_rate': null,
                    'rate_unit': null,
                  },
                ]);
              case '/rest/v1/equipment_listings':
                return _jsonResponse(request, []);
              case '/rest/v1/rpc/my_listing_review_statuses':
                return _jsonResponse(request, []);
              case '/storage/v1/object/list/equipment-photos':
                return _jsonResponse(request, []);
              default:
                throw StateError(
                  'Unexpected request path: ${request.url.path}',
                );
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
            verificationStatus: 'pending',
            hasIdDocument: false,
            onOpenVerification: () => verifyCalls++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open listing in Explore: shows verification prompt instead of Request.
      await tester.tap(find.text('Cordless Jigsaw'));
      await tester.pumpAndSettle();

      expect(
        find.text('Verify your Barangay 10 ID before requesting equipment.'),
        findsOneWidget,
      );
      expect(find.text('Request to borrow'), findsNothing);
      await tester.tap(find.text('Upload Barangay ID'));
      await tester.pumpAndSettle();
      expect(verifyCalls, 1);

      // Switch to My listings when empty: shows verification empty state.
      await tester.tap(find.text('Lending').first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(HulamFloatingNavBar),
          matching: find.text('My listings'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Verify your Barangay 10 ID first'), findsOneWidget);
      await tester.tap(find.text('Verify ID'));
      await tester.pumpAndSettle();
      expect(verifyCalls, 2);
    },
  );

  testWidgets(
    'Edit listing scales cleanly at 1.6x text, shows blocked dates and save confirmation',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      const authUserId = '453831b0-1580-4efe-bd04-c8c43171c930';
      String? patchedName;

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
              case '/rest/v1/rpc/search_equipment_listings':
                return _jsonResponse(request, []);
              case '/rest/v1/equipment_listings':
                if (request.method == 'PATCH') {
                  final body = jsonDecode(request.body) as Map<String, dynamic>;
                  patchedName = body['item_name'] as String?;
                  return _jsonResponse(request, {'listing_id': 51});
                }
                return _jsonResponse(request, [
                  {
                    'listing_id': 51,
                    'category_id': null,
                    'item_name': patchedName ?? 'Aluminum Extension Ladder',
                    'description': '20ft heavy-duty ladder for roof repairs.',
                    'offer_type': 'borrow',
                    'listing_status': 'active',
                    'rental_rate': null,
                    'rate_unit': null,
                  },
                ]);
              case '/rest/v1/rpc/my_listing_review_statuses':
                return _jsonResponse(request, [
                  {
                    'listing_id': 51,
                    'review_outcome': 'approved',
                    'notes': null,
                  },
                ]);
              case '/rest/v1/equipment_availability':
                return _jsonResponse(request, [
                  {
                    'availability_id': 801,
                    'blocked_start_date': '2026-12-01',
                    'blocked_end_date': '2026-12-03',
                  },
                ]);
              case '/storage/v1/object/list/equipment-photos':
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
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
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

      await tester.scrollUntilVisible(
        find.text('Edit'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(RefreshIndicator),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.drag(find.byType(ListView), const Offset(0, -160));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      expect(find.text('Edit listing'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Listing visibility'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Listing visibility'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Listing photos'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Listing photos'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Blocked dates'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Blocked dates'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Remove block'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Remove block'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        find.text('Equipment name'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Aluminum Extension Ladder'),
        'Aluminum Ladder 20ft',
      );
      await tester.drag(find.byType(ListView).first, const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save changes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      expect(patchedName, 'Aluminum Ladder 20ft');
      expect(find.text('Listing changes saved.'), findsOneWidget);
      expect(find.text('Aluminum Ladder 20ft'), findsOneWidget);
    },
  );

  testWidgets(
    'CreateBorrowListing shows accessible error banner on save failure',
    (tester) async {
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path == '/rest/v1/equipment_categories') {
              return _jsonResponse(request, []);
            }
            if (request.url.path == '/rest/v1/rpc/create_equipment_listing') {
              return _jsonResponse(request, {'message': 'boom'}, 500);
            }
            throw StateError('Unexpected path: ${request.url.path}');
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          home: CreateBorrowListing(client: client, requirePhoto: false),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Equipment name'),
        'Power Washer',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Description'),
        'Works well for driveways.',
      );
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create listing'));
      await tester.pumpAndSettle();

      expect(find.byType(HulamErrorBanner), findsOneWidget);
      expect(
        find.text('Could not create the listing. Try again.'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
    },
  );

  testWidgets(
    'CreateBorrowListing locks paid rentals for Level 1 accounts and unlocks at Level 2',
    (tester) async {
      final level1Client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path == '/rest/v1/equipment_categories') {
              return _jsonResponse(request, []);
            }
            if (request.url.path == '/rest/v1/rpc/get_my_wallet_summary') {
              return _jsonResponse(request, [
                {
                  'user_id': 1,
                  'xp': 50,
                  'trust_points': 50,
                  'balance_php': 0,
                  'level': 1,
                  'level_title': 'New Neighbor',
                  'discount_percent': 0,
                  'floor_xp': 0,
                  'next_level_xp': 150,
                  'can_publish_paid_rentals': false,
                },
              ]);
            }
            throw StateError('Unexpected path: ${request.url.path}');
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(level1Client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          home: CreateBorrowListing(client: level1Client, requirePhoto: false),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Reach Level 2 (150 EXP) to publish paid rentals'),
        findsOneWidget,
      );
      expect(find.textContaining('100 more EXP'), findsOneWidget);

      final level2Client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path == '/rest/v1/equipment_categories') {
              return _jsonResponse(request, []);
            }
            if (request.url.path == '/rest/v1/rpc/get_my_wallet_summary') {
              return _jsonResponse(request, [
                {
                  'user_id': 1,
                  'xp': 150,
                  'trust_points': 150,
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
            throw StateError('Unexpected path: ${request.url.path}');
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(level2Client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          home: CreateBorrowListing(
            key: const ValueKey('level2'),
            client: level2Client,
            requirePhoto: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Reach Level 2 (150 EXP) to publish paid rentals'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'My listings filter bar filters Live, In review, Rejected, and Hidden buckets',
    (tester) async {
      const authUserId = '453831b0-1580-4efe-bd04-c8c43171c930';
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
                    'listing_id': 11,
                    'item_name': 'Pending Folding Table',
                    'description': 'Six-foot utility table for events.',
                    'offer_type': 'rent',
                    'listing_status': 'active',
                    'rental_rate': 150,
                    'rate_unit': 'day',
                  },
                  {
                    'listing_id': 12,
                    'item_name': 'Rejected Impact Drill',
                    'description': 'Cordless drill with two batteries.',
                    'offer_type': 'borrow',
                    'listing_status': 'active',
                    'rental_rate': null,
                    'rate_unit': null,
                  },
                  {
                    'listing_id': 13,
                    'item_name': 'Live Grass Cutter',
                    'description': 'Brush cutter ready for yard cleanup.',
                    'offer_type': 'rent',
                    'listing_status': 'active',
                    'rental_rate': 200,
                    'rate_unit': 'day',
                  },
                ]);
              case '/rest/v1/rpc/my_listing_review_statuses':
                return _jsonResponse(request, [
                  {
                    'listing_id': 11,
                    'review_outcome': 'pending',
                    'notes': null,
                  },
                  {
                    'listing_id': 12,
                    'review_outcome': 'rejected',
                    'notes': 'Blurry photo',
                  },
                  {
                    'listing_id': 13,
                    'review_outcome': 'approved',
                    'notes': null,
                  },
                ]);
              case '/rest/v1/equipment_availability':
                return _jsonResponse(request, []);
              case '/storage/v1/object/list/equipment-photos':
                return _jsonResponse(request, []);
              default:
                throw StateError(
                  'Unexpected request path: ${request.url.path}',
                );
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

      final tabYs = <double>[];
      for (final label in [
        'All (3)',
        'Live (1)',
        'In review (1)',
        'Hidden (0)',
      ]) {
        final tab = find.bySemanticsLabel(label);
        expect(tab, findsOneWidget);
        tabYs.add(tester.getCenter(tab).dy);
      }
      for (final y in tabYs.skip(1)) {
        expect(y, closeTo(tabYs.first, 1.0));
      }
      expect(find.text('Rejected (1)'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Live (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Live Grass Cutter'), findsOneWidget);
      expect(find.text('Pending Folding Table'), findsNothing);
      expect(find.text('Rejected Impact Drill'), findsNothing);

      await tester.tap(find.bySemanticsLabel('Hidden (0)'));
      await tester.pumpAndSettle();
      expect(find.text('No matching listings'), findsOneWidget);
      expect(find.text('Show all'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -160));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show all'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Pending Folding Table'), 200);
      expect(find.text('Pending Folding Table'), findsOneWidget);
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
