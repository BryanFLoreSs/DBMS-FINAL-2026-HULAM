import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/hulam_floating_nav_bar.dart';
import 'package:hulam/resident_owner_listings.dart';
import 'package:hulam/resident_profile.dart';
import 'package:hulam/resident_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<SupabaseClient> _createMockClient(WidgetTester tester) async {
  final client = (await tester.runAsync(
    () async => SupabaseClient(
      'https://hulam.example.invalid',
      'sb_publishable_test',
      httpClient: MockClient((request) async {
        final Object body = switch (request.url.path) {
          '/rest/v1/user_accounts' => {'user_id': 42, 'full_name': 'Juan'},
          '/rest/v1/equipment_categories' => [
            {'category_id': 1, 'category_name': 'Power tools'},
          ],
          '/rest/v1/rpc/search_equipment_listings' => [
            {
              'listing_id': 10,
              'item_name': 'Cordless drill',
              'description': '18V drill',
              'rental_rate': null,
              'rate_unit': null,
            },
          ],
          '/rest/v1/equipment_requests' => <Map<String, dynamic>>[],
          '/rest/v1/equipment_listings' => <Map<String, dynamic>>[],
          '/rest/v1/rpc/my_listing_review_statuses' => <Map<String, dynamic>>[],
          '/rest/v1/rpc/get_borrower_rating_summary' =>
            <Map<String, dynamic>>[],
          '/rest/v1/rpc/get_my_wallet_summary' => <Map<String, dynamic>>[],
          _ => <Map<String, dynamic>>[],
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
  return client;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'auto-shows tour once per user, supports Next/Back/Get started, and shows for a different user',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(490, 915);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final client = await _createMockClient(tester);
      const userA = 'user-a-1111';
      const userB = 'user-b-2222';

      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: ResidentOwnerListings(
            client: client,
            userId: userA,
            signingOut: false,
            onSignOut: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Step 1
      expect(find.text('Search & pick your dates'), findsOneWidget);
      expect(find.text('Step 1 of 4'), findsOneWidget);
      expect(find.text('Back'), findsNothing);

      // Advance to Step 2
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Filter free borrows & rentals'), findsOneWidget);
      expect(find.text('Step 2 of 4'), findsOneWidget);

      // Go back to Step 1
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Search & pick your dates'), findsOneWidget);
      expect(find.text('Step 1 of 4'), findsOneWidget);

      // Step 2 -> 3 -> 4 -> Get started
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Borrow or lend anytime'), findsOneWidget);
      expect(find.text('Step 3 of 4'), findsOneWidget);

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Track requests & your profile'), findsOneWidget);
      expect(find.text('Step 4 of 4'), findsOneWidget);

      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();
      expect(find.text('Track requests & your profile'), findsNothing);

      // Remount with same userId: tour should NOT auto-show
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: ResidentOwnerListings(
            client: client,
            userId: userA,
            signingOut: false,
            onSignOut: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Search & pick your dates'), findsNothing);

      // Remount with different userId: tour SHOULD auto-show
      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: ResidentOwnerListings(
            client: client,
            userId: userB,
            signingOut: false,
            onSignOut: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Search & pick your dates'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('tapping Skip dismisses the tour and persists completion', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final client = await _createMockClient(tester);
    const userId = 'user-skip-3333';

    await tester.pumpWidget(
      MaterialApp(
        theme: residentTheme(),
        home: ResidentOwnerListings(
          client: client,
          userId: userId,
          signingOut: false,
          onSignOut: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Search & pick your dates'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text('Search & pick your dates'), findsNothing);

    // Remount same user: tour remains dismissed
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      MaterialApp(
        theme: residentTheme(),
        home: ResidentOwnerListings(
          client: client,
          userId: userId,
          signingOut: false,
          onSignOut: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Search & pick your dates'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Explore header ? button replays the tour after completion', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final client = await _createMockClient(tester);
    const userId = 'user-replay-explore-4444';

    await tester.pumpWidget(
      MaterialApp(
        theme: residentTheme(),
        home: ResidentOwnerListings(
          client: client,
          userId: userId,
          signingOut: false,
          onSignOut: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Dismiss initial tour
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text('Search & pick your dates'), findsNothing);

    // Replay from Explore ? button
    await tester.tap(find.byTooltip('App guide'));
    await tester.pumpAndSettle();
    expect(find.text('Search & pick your dates'), findsOneWidget);
    expect(find.text('Step 1 of 4'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Profile "App guide & quick tour" switches back to Explore and replays the tour',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(490, 915);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final client = await _createMockClient(tester);
      const userId = 'user-replay-profile-5555';

      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: ResidentOwnerListings(
            client: client,
            userId: userId,
            signingOut: false,
            onSignOut: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Dismiss initial tour
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      // Navigate to Profile tab
      await tester.tap(
        find.descendant(
          of: find.byType(HulamFloatingNavBar),
          matching: find.text('Profile'),
        ),
      );
      await tester.pumpAndSettle();

      // Scroll to and tap "App guide & quick tour" (clear floating nav bar)
      final profileScrollable = find
          .descendant(
            of: find.byType(ResidentProfileTab),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('App guide & quick tour'),
        250,
        scrollable: profileScrollable,
      );
      await tester.drag(profileScrollable, const Offset(0, -160));
      await tester.pumpAndSettle();
      await tester.tap(find.text('App guide & quick tour'));
      await tester.pumpAndSettle();

      expect(find.text('Search & pick your dates'), findsOneWidget);
      expect(find.text('Step 1 of 4'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'tour renders cleanly on 360x800, dark mode, 1.35x text scale, reduced motion, and passes a11y guidelines',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final handle = tester.ensureSemantics();
      try {
        final client = await _createMockClient(tester);
        const userId = 'user-a11y-6666';

        await tester.pumpWidget(
          MaterialApp(
            theme: residentDarkTheme(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(360, 800),
                textScaler: TextScaler.linear(1.35),
                disableAnimations: true,
              ),
              child: ResidentOwnerListings(
                client: client,
                userId: userId,
                signingOut: false,
                onSignOut: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Search & pick your dates'), findsOneWidget);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        // Step through all 4 steps on narrow dark mode + 1.35x text scale
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(find.text('Filter free borrows & rentals'), findsOneWidget);

        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(find.text('Borrow or lend anytime'), findsOneWidget);

        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(find.text('Track requests & your profile'), findsOneWidget);

        await tester.tap(find.text('Get started'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      } finally {
        handle.dispose();
      }
    },
  );
}
