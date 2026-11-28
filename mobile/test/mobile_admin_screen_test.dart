import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/mobile_admin_screen.dart';
import 'package:hulam/resident_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  Future<SupabaseClient> buildMockClient(WidgetTester tester) async {
    final client = (await tester.runAsync(
      () async => SupabaseClient(
        'https://hulam.example.invalid',
        'sb_publishable_test',
        httpClient: MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/equipment_listings')) {
            return http.Response(
              jsonEncode([
                {
                  'listing_id': 1,
                  'item_name': 'Cordless Drill',
                  'description': 'Heavy duty drill',
                  'offer_type': 'rent',
                  'rental_rate': 200,
                  'rate_unit': 'day',
                  'listing_status': 'active',
                  'owner': {'full_name': 'Marco Reyes'},
                  'listing_reviews': [],
                },
                {
                  'listing_id': 2,
                  'item_name': 'Folding Table',
                  'description': 'Event table',
                  'offer_type': 'borrow',
                  'rental_rate': null,
                  'rate_unit': null,
                  'listing_status': 'active',
                  'owner': {'full_name': 'Elena Cruz'},
                  'listing_reviews': [
                    {'review_outcome': 'approved', 'notes': null},
                  ],
                },
              ]),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          if (path.endsWith('/equipment_transactions')) {
            return http.Response(
              jsonEncode([
                {
                  'transaction_id': 7,
                  'transaction_status': 'released',
                  'agreed_rental_fee': 300,
                  'service_fee': 15,
                  'payment_status': 'paid',
                  'return_due_at': '2020-01-01T15:59:00Z',
                  'equipment_requests': {
                    'request_type': 'rent',
                    'requester': {'full_name': 'Ana Santos'},
                    'equipment_listings': {'item_name': 'Pressure Washer'},
                  },
                },
              ]),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          if (path.endsWith('/rpc/admin_service_fee_summary')) {
            return http.Response(
              jsonEncode([
                {
                  'collected_service_fees': 15,
                  'pending_service_fees': 10,
                  'paid_rental_volume': 300,
                  'paid_transaction_count': 1,
                },
              ]),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          return http.Response(
            '[]',
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      ),
    ))!;
    addTearDown(() => tester.runAsync(client.dispose));
    return client;
  }

  testWidgets(
    'Web Admin hides Accounts tab, filters pending listings, and formats overdue PayMongo labels',
    (tester) async {
      final client = await buildMockClient(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: MobileAdminScreen(
            client: client,
            adminUserId: 9,
            adminName: 'Web Mod',
            accountRole: 'web_admin',
            signingOut: false,
            onSignOut: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Web Admin only gets Listings & Transactions (no Accounts tab).
      expect(find.text('Listings'), findsOneWidget);
      expect(find.text('Transactions'), findsOneWidget);
      expect(find.text('Accounts'), findsNothing);

      // Pending filter shows only pending listing with human-readable labels.
      expect(find.text('Cordless Drill'), findsOneWidget);
      expect(find.text('Pending review'), findsOneWidget);
      expect(find.text('Owner: Marco Reyes · ₱200/day · Rent'), findsOneWidget);
      expect(find.text('Folding Table'), findsNothing);

      // Switching to All listings reveals approved items too.
      await tester.tap(find.text('All listings (2)'));
      await tester.pumpAndSettle();
      expect(find.text('Folding Table'), findsOneWidget);
      expect(find.text('Approved'), findsOneWidget);

      // Transactions tab shows Overdue and Paid (PayMongo) human-readable labels.
      await tester.tap(find.text('Transactions'));
      await tester.pumpAndSettle();
      expect(find.text('Pressure Washer'), findsOneWidget);
      expect(find.text('Overdue'), findsOneWidget);
      expect(find.textContaining('Paid (PayMongo)'), findsOneWidget);
    },
  );

  testWidgets('System Admin sees Accounts tab in MobileAdminScreen', (
    tester,
  ) async {
    final client = await buildMockClient(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: residentTheme(),
        home: MobileAdminScreen(
          client: client,
          adminUserId: 1,
          adminName: 'Bryan Admin',
          accountRole: 'administrator',
          signingOut: false,
          onSignOut: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Accounts'), findsOneWidget);
    expect(find.text('Bryan Admin · System Admin'), findsOneWidget);
  });
}
