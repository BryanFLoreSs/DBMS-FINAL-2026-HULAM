import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/hulam_floating_nav_bar.dart';
import 'package:hulam/resident_owner_listings.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets(
    'home opens on branded Explore, keeps bottom bar across 4 tabs, preserves search state, and shows clean My listings summary',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 915);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      var requestFetches = 0;

      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            final Object body = switch (request.url.path) {
              '/rest/v1/user_accounts' => {'user_id': 42},
              '/rest/v1/rpc/search_equipment_listings' => [
                {
                  'listing_id': 10,
                  'item_name': 'Cordless drill',
                  'description': '18V drill',
                  'rental_rate': null,
                  'rate_unit': null,
                },
              ],
              '/rest/v1/equipment_requests' => () {
                requestFetches++;
                return <Map<String, dynamic>>[];
              }(),
              '/rest/v1/equipment_listings' => [
                {
                  'listing_id': 15,
                  'category_id': null,
                  'item_name': 'My own ladder',
                  'description': 'Aluminum ladder',
                  'offer_type': 'borrow',
                  'listing_status': 'active',
                  'rental_rate': null,
                  'rate_unit': null,
                },
              ],
              '/rest/v1/rpc/my_listing_review_statuses' => [
                {'listing_id': 15, 'review_outcome': 'approved', 'notes': null},
              ],
              _ => [],
            };
            return http.Response(
              jsonEncode(body),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          home: ResidentOwnerListings(
            client: client,
            userId: '853831b0-1580-4efe-bd04-c8c43171c930',
            signingOut: false,
            onSignOut: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Lands on Explore with branded header and 4-tab bar.
      expect(find.text('HULAM'), findsOneWidget);
      expect(find.text('Barangay 10'), findsOneWidget);
      expect(find.text('Search equipment'), findsOneWidget);
      expect(find.text('Cordless drill'), findsOneWidget);
      expect(find.text('My own ladder'), findsNothing);
      // Requests and Inbox eager-load on startup so nav badges populate immediately.
      expect(requestFetches, 2);

      // Listings scroll view extends underneath the floating menu bar, which
      // applies backdrop blur over the content below it.
      final navRect = tester.getRect(find.byType(HulamFloatingNavBar));
      final exploreScrollRect = tester.getRect(find.byType(CustomScrollView));
      expect(exploreScrollRect.bottom, greaterThan(navRect.top));
      expect(
        find.descendant(
          of: find.byType(HulamFloatingNavBar),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );

      // Type a search query in Explore before switching tabs.
      await tester.enterText(find.byType(TextField), 'drill');
      await tester.pump();

      // Switch to Requests tab: bottom bar stays visible.
      await tester.tap(
        find.descendant(
          of: find.byType(HulamFloatingNavBar),
          matching: find.text('Requests'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(HulamFloatingNavBar), findsOneWidget);
      expect(find.text('My requests'), findsOneWidget);
      expect(requestFetches, 3);

      // Switch to Lending mode: lands on Inbox with Lending 3-tab bar.
      await tester.tap(find.text('Lending').first);
      await tester.pumpAndSettle();
      expect(find.byType(HulamFloatingNavBar), findsOneWidget);
      expect(find.text('Incoming requests'), findsOneWidget);
      expect(requestFetches, 4);

      // Switch to My listings tab: compact summary + listing card, no old hero.
      await tester.tap(
        find.descendant(
          of: find.byType(HulamFloatingNavBar),
          matching: find.text('My listings'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(HulamFloatingNavBar), findsOneWidget);
      expect(find.text('What do you need today?'), findsNothing);
      expect(find.text('Live now'), findsOneWidget);
      expect(find.text('In review'), findsOneWidget);
      expect(find.text('Hidden'), findsOneWidget);
      expect(find.text('My own ladder'), findsOneWidget);

      // Switch back to Borrowing mode: typed search text in Explore is preserved.
      await tester.tap(find.text('Borrowing').first);
      await tester.pumpAndSettle();
      expect(find.text('drill'), findsOneWidget);

      // Switching back to Requests auto-refreshes.
      await tester.tap(
        find.descendant(
          of: find.byType(HulamFloatingNavBar),
          matching: find.text('Requests'),
        ),
      );
      await tester.pumpAndSettle();
      expect(requestFetches, 5);
    },
  );
}
