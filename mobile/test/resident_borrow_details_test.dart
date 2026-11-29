import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/resident_borrowing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('reviewing a listing only submits after confirmation', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    const description = 'A cordless drill with a battery and charger.';
    final submissions = <Map<String, dynamic>>[];
    late Map<String, dynamic> search;
    final client = (await tester.runAsync(
      () async => SupabaseClient(
        'https://hulam.example.invalid',
        'sb_publishable_test',
        httpClient: MockClient((request) async {
          if (request.url.path == '/rest/v1/equipment_categories') {
            return http.Response(
              '[]',
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          final params = jsonDecode(request.body) as Map<String, dynamic>;
          final Object response;
          switch (request.url.path) {
            case '/storage/v1/object/list/equipment-photos':
              response = [];
            case '/rest/v1/rpc/search_equipment_listings':
              search = params;
              response = [
                {
                  'listing_id': 6,
                  'item_name': 'Cordless drill',
                  'description': description,
                },
              ];
            case '/rest/v1/rpc/request_equipment_listing':
              submissions.add(params);
              response = 7;
            default:
              throw StateError('Unexpected path: ${request.url.path}');
          }
          return http.Response(
            jsonEncode(response),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      ),
    ))!;
    addTearDown(() => tester.runAsync(client.dispose));
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => BrowseBorrowListings(client: client),
                  ),
                );
              },
              child: const Text('Open catalog'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open catalog'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('View details'));
    await tester.pumpAndSettle();
    // The product page shows the details but sends nothing yet.
    expect(find.text(description), findsOneWidget);
    expect(submissions, isEmpty);

    // The review sheet summarizes the request before anything is sent.
    await tester.tap(find.text('Request to borrow'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(
      find.descendant(of: sheet, matching: find.textContaining('Dates:')),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(submissions, isEmpty);

    await tester.tap(find.text('Request to borrow'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();
    expect(find.text('Request sent!'), findsOneWidget);
    await tester.tap(find.text('View my requests'));
    await tester.pumpAndSettle();
    expect(submissions.single, {
      'target_listing': 6,
      'mode': 'borrow',
      'start_on': search['start_on'],
      'end_on': search['end_on'],
    });
    expect(result, isTrue);
  });

  testWidgets(
    'Explore scales cards cleanly for large text, offers Clear filters on empty search, and shows rental GCash disclosure',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path == '/rest/v1/equipment_categories') {
              return http.Response(
                '[]',
                200,
                headers: {'content-type': 'application/json'},
                request: request,
              );
            }
            if (request.url.path ==
                '/storage/v1/object/list/equipment-photos') {
              return http.Response(
                '[]',
                200,
                headers: {'content-type': 'application/json'},
                request: request,
              );
            }
            if (request.url.path == '/rest/v1/rpc/search_equipment_listings') {
              final params = jsonDecode(request.body) as Map<String, dynamic>;
              final query = (params['search_text'] as String? ?? '').trim();
              final mode = params['mode'] as String? ?? 'borrow';
              if (query.isNotEmpty) {
                return http.Response(
                  '[]',
                  200,
                  headers: {'content-type': 'application/json'},
                  request: request,
                );
              }
              return http.Response(
                jsonEncode([
                  if (mode == 'rent')
                    {
                      'listing_id': 12,
                      'item_name': 'Heavy-Duty Folding Table 6ft Extra Long',
                      'description':
                          'Sturdy folding table for barangay events.',
                      'rental_rate': 250,
                      'rate_unit': 'day',
                    }
                  else
                    {
                      'listing_id': 11,
                      'item_name': 'Aluminum Step Ladder 8ft Heavy Duty',
                      'description': 'Tall aluminum ladder.',
                      'rental_rate': null,
                      'rate_unit': null,
                    },
                ]),
                200,
                headers: {'content-type': 'application/json'},
                request: request,
              );
            }
            throw StateError('Unexpected path: ${request.url.path}');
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
          home: BrowseBorrowListings(client: client),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Aluminum Step Ladder 8ft Heavy Duty'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'nonexistent');
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();

      expect(find.text('No matching equipment'), findsOneWidget);
      expect(find.text('Clear filters'), findsOneWidget);

      await tester.ensureVisible(find.text('Clear filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('Aluminum Step Ladder 8ft Heavy Duty'), findsOneWidget);

      await tester.tap(find.text('Rent'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('View details'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View details'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('pay rental + 5% fee via GCash'),
        findsOneWidget,
      );
      await tester.tap(find.text('Request · ₱250'));
      await tester.pumpAndSettle();
      expect(find.textContaining('5% platform fee, min ₱10'), findsOneWidget);
    },
  );

  testWidgets(
    'Explore error state retries cleanly and empty state offers Change dates at 1.8x text scale',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      var searchCalls = 0;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path == '/rest/v1/equipment_categories') {
              return http.Response(
                '[]',
                200,
                headers: {'content-type': 'application/json'},
                request: request,
              );
            }
            if (request.url.path == '/rest/v1/rpc/search_equipment_listings') {
              searchCalls++;
              if (searchCalls == 1) {
                return http.Response(
                  '{"message":"network"}',
                  500,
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
            }
            throw StateError('Unexpected path: ${request.url.path}');
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
          home: BrowseBorrowListings(client: client),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Could not load equipment'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      await tester.ensureVisible(find.text('Retry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Nothing available'), findsOneWidget);
      expect(find.text('Change dates'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Product page back target >= 48dp and ReviewSheet stacks cleanly at 1.8x text scale',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path == '/rest/v1/equipment_categories' ||
                request.url.path ==
                    '/storage/v1/object/list/equipment-photos') {
              return http.Response(
                '[]',
                200,
                headers: {'content-type': 'application/json'},
                request: request,
              );
            }
            if (request.url.path == '/rest/v1/rpc/search_equipment_listings') {
              return http.Response(
                jsonEncode([
                  {
                    'listing_id': 9,
                    'item_name': 'Heavy-Duty Submersible Sump Pump',
                    'description': 'Includes 10m discharge hose.',
                    'rental_rate': 350,
                    'rate_unit': 'day',
                  },
                ]),
                200,
                headers: {'content-type': 'application/json'},
                request: request,
              );
            }
            throw StateError('Unexpected path: ${request.url.path}');
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
          home: BrowseBorrowListings(client: client),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ChoiceChip, 'Rent'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('View details'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View details'));
      await tester.pumpAndSettle();

      final backButton = find.byTooltip(
        MaterialLocalizations.of(
          tester.element(find.text('Heavy-Duty Submersible Sump Pump').first),
        ).backButtonTooltip,
      );
      final backRect = tester.getRect(backButton);
      expect(backRect.width, greaterThanOrEqualTo(48));
      expect(backRect.height, greaterThanOrEqualTo(48));

      await tester.tap(find.text('Request · ₱350'));
      await tester.pumpAndSettle();

      final sendRect = tester.getRect(
        find.widgetWithText(FilledButton, 'Send request'),
      );
      final cancelRect = tester.getRect(
        find.widgetWithText(OutlinedButton, 'Cancel'),
      );
      expect(sendRect.height, greaterThanOrEqualTo(48));
      expect(cancelRect.height, greaterThanOrEqualTo(48));
      expect(sendRect.bottom, lessThanOrEqualTo(cancelRect.top));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'CreateBorrowListing scales at 1.8x text and shows verification error banner',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path == '/rest/v1/equipment_categories') {
              return http.Response(
                '[]',
                200,
                headers: {'content-type': 'application/json'},
                request: request,
              );
            }
            if (request.url.path == '/rest/v1/rpc/create_equipment_listing') {
              return http.Response(
                '{"code":"42501","message":"not verified"}',
                403,
                headers: {'content-type': 'application/json'},
                request: request,
              );
            }
            throw StateError('Unexpected path: ${request.url.path}');
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
          home: CreateBorrowListing(client: client),
        ),
      );
      await tester.pumpAndSettle();

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Cordless Drill');
      await tester.enterText(fields.at(1), '18V drill with two batteries');

      final createButton = find.widgetWithText(FilledButton, 'Create listing');
      await tester.ensureVisible(createButton);
      await tester.pumpAndSettle();
      await tester.tap(createButton);
      await tester.pumpAndSettle();

      expect(
        find.text('Verify your Barangay 10 ID before creating a listing.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
