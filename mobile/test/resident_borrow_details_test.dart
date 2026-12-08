import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/resident_borrowing.dart';
import 'package:hulam/resident_ui.dart';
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

    await tester.drag(find.byType(Scrollable).first, const Offset(0, -160));
    await tester.pumpAndSettle();
    final viewDetails = find.text('View details');
    await tester.tap(viewDetails);
    await tester.pumpAndSettle();
    // The product page shows the details but sends nothing yet.
    expect(find.text(description), findsOneWidget);
    expect(submissions, isEmpty);

    // The review sheet summarizes the request before anything is sent.
    await tester.tap(find.text('Request to borrow'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(
      find.descendant(of: sheet, matching: find.text('Dates')),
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

      final exploreScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('Aluminum Step Ladder 8ft Heavy Duty'),
        200,
        scrollable: exploreScrollable,
      );
      expect(find.text('Aluminum Step Ladder 8ft Heavy Duty'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byType(TextField),
        -200,
        scrollable: exploreScrollable,
      );
      await tester.ensureVisible(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'nonexistent');
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('No matching equipment'),
        200,
        scrollable: exploreScrollable,
      );
      expect(find.text('No matching equipment'), findsOneWidget);
      expect(find.text('Clear filters'), findsOneWidget);

      await tester.ensureVisible(find.text('Clear filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Aluminum Step Ladder 8ft Heavy Duty'),
        200,
        scrollable: exploreScrollable,
      );
      expect(find.text('Aluminum Step Ladder 8ft Heavy Duty'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Rent'),
        -200,
        scrollable: exploreScrollable,
      );
      await tester.ensureVisible(find.text('Rent'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rent'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('View details'),
        200,
        scrollable: exploreScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('View details'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining(
          'refundable deposit, rental fee, and 5% platform fee via PayMongo GCash',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Request · ₱250'));
      await tester.pumpAndSettle();
      expect(find.textContaining('5% platform fee (min ₱10)'), findsOneWidget);
    },
  );

  testWidgets(
    'Explore shows retryable error state, _ProductPage uses HulamErrorBanner on conflict, and _ReviewSheet stacks cleanly at 1.8x text scale',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      var searchAttempt = 0;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path == '/rest/v1/equipment_categories') {
              return http.Response(
                jsonEncode([
                  {'category_id': 1, 'category_name': 'Power tools'},
                ]),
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
              searchAttempt++;
              if (searchAttempt == 1) {
                return http.Response(
                  jsonEncode({'message': 'network timeout'}),
                  500,
                  headers: {'content-type': 'application/json'},
                  request: request,
                );
              }
              return http.Response(
                jsonEncode([
                  {
                    'listing_id': 20,
                    'item_name': 'Circular Saw 7-inch',
                    'description': 'Heavy duty saw with guide.',
                    'rental_rate': null,
                    'rate_unit': null,
                  },
                ]),
                200,
                headers: {'content-type': 'application/json'},
                request: request,
              );
            }
            if (request.url.path == '/rest/v1/rpc/request_equipment_listing') {
              return http.Response(
                jsonEncode({
                  'code': 'P0001',
                  'message': 'This item is unavailable on those dates.',
                }),
                400,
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

      // Error state renders structured title, message, and Retry action.
      final exploreScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('Could not load equipment'),
        200,
        scrollable: exploreScrollable,
      );
      expect(find.text('Could not load equipment'), findsOneWidget);
      expect(find.text('Check your connection and try again.'), findsOneWidget);
      await tester.ensureVisible(find.text('Retry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      // Category and quick-date chips render without vertical clipping at 1.8x.
      await tester.scrollUntilVisible(
        find.text('All categories'),
        -200,
        scrollable: exploreScrollable,
      );
      expect(find.text('All categories'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Circular Saw 7-inch'),
        200,
        scrollable: exploreScrollable,
      );
      expect(find.text('Circular Saw 7-inch'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('View details'),
        200,
        scrollable: exploreScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('View details'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Request to borrow'));
      await tester.pumpAndSettle();
      // Stacked action buttons in _ReviewSheet place Send request above Cancel.
      final sendTop = tester.getTopLeft(find.text('Send request')).dy;
      final cancelTop = tester.getTopLeft(find.text('Cancel')).dy;
      expect(sendTop, lessThan(cancelTop));

      await tester.ensureVisible(find.text('Send request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send request'));
      await tester.pumpAndSettle();

      expect(find.byType(HulamErrorBanner), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(
        find.text('This item is unavailable on those dates.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'CreateBorrowListing keeps daily rate synced across offer toggles and scales at 1.8x',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      late Map<String, dynamic> createdParams;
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
              createdParams = jsonDecode(request.body) as Map<String, dynamic>;
              return http.Response(
                '42',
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
          home: CreateBorrowListing(client: client, requirePhoto: false),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Equipment name'),
        'Pressure Washer',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Description'),
        'Includes 5m hose and nozzle.',
      );

      // Switch to Rental and enter daily rate.
      await tester.drag(find.byType(ListView).first, const Offset(0, -450));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Borrowing'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Borrowing'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rental').last);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Daily rental rate (₱)'),
        '350',
      );

      // Toggle away to Borrowing and back to Rental: field still shows 350.
      await tester.tap(find.text('Rental'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Borrowing').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Borrowing'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rental').last);
      await tester.pumpAndSettle();

      expect(
        find.widgetWithText(TextFormField, 'Daily rental rate (₱)'),
        findsOneWidget,
      );
      final rateField = tester.widget<TextFormField>(
        find.widgetWithText(TextFormField, 'Daily rental rate (₱)'),
      );
      expect(rateField.controller?.text, '350');

      await tester.ensureVisible(find.text('Create listing'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create listing'));
      await tester.pumpAndSettle();

      expect(createdParams['offer'], 'rent');
      expect(createdParams['daily_rate'], 350);
      expect(tester.takeException(), isNull);
    },
  );
}
