import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/resident_owner_listings.dart';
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
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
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
