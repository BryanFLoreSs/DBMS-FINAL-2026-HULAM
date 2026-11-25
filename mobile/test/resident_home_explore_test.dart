import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/resident_owner_listings.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('home opens on Explore and switches to My listings', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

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

    expect(find.text('Search equipment'), findsOneWidget);
    expect(find.text('Cordless drill'), findsOneWidget);
    expect(find.text('My own ladder'), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('My listings'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('My own ladder'), findsOneWidget);
  });
}
