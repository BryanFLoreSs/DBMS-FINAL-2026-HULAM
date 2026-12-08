import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/resident_request_history.dart';
import 'package:hulam/resident_theme.dart';
import 'package:hulam/resident_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('borrowers see the status of their requests after retry', (
    tester,
  ) async {
    const authUserId = '453831b0-1580-4efe-bd04-c8c43171c930';
    final requests = <Uri>[];
    var requestAttempts = 0;
    final client = (await tester.runAsync(
      () async => SupabaseClient(
        'https://hulam.example.invalid',
        'sb_publishable_test',
        httpClient: MockClient((request) async {
          requests.add(request.url);
          switch (request.url.path) {
            case '/rest/v1/user_accounts':
              return _jsonResponse(request, {'user_id': 42});
            case '/rest/v1/equipment_requests':
              if (++requestAttempts == 1) {
                return _jsonResponse(request, {
                  'message': 'Access denied',
                }, 403);
              }
              return _jsonResponse(request, [
                {
                  'request_id': 72,
                  'request_type': 'rent',
                  'request_status': 'approved',
                  'requested_start_date': '2026-11-18',
                  'requested_end_date': '2026-11-19',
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
                },
              ]);
            case '/rest/v1/rpc/booking_counterpart_names':
              return _jsonResponse(request, []);
            default:
              throw StateError('Unexpected request path: ${request.url.path}');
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
    expect(find.text('Could not load requests.'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(requestAttempts, 2, reason: 'Observed requests: $requests');
    expect(
      requests.first.queryParameters,
      containsPair('auth_user_id', 'eq.$authUserId'),
    );
    final equipmentRequest = requests.lastWhere(
      (uri) => uri.path == '/rest/v1/equipment_requests',
    );
    expect(
      equipmentRequest.queryParameters,
      containsPair('requester_id', 'eq.42'),
    );
    expect(find.text('Could not load requests.'), findsNothing);
    expect(
      equipmentRequest.queryParameters['select'],
      contains(
        'equipment_listings(item_name,pickup_location,pickup_lat,pickup_lng)',
      ),
    );
    expect(find.text('Garden rake'), findsOneWidget);
    expect(find.text('Rental request #72'), findsOneWidget);
    expect(find.text('Awaiting pickup'), findsOneWidget);
    expect(find.text('Borrowing request #71'), findsOneWidget);
    expect(find.text('Declined'), findsOneWidget);
  });

  testWidgets(
    'Activity Queue scales cleanly at 1.6x text, offers Show all on empty filter, and confirms owner actions',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      const authUserId = '453831b0-1580-4efe-bd04-c8c43171c930';
      var approved = false;
      final rpcCalls = <Map<String, dynamic>>[];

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
                    'request_id': 80,
                    'request_type': 'rent',
                    'request_status': approved ? 'approved' : 'pending',
                    'requested_start_date': '2026-11-28',
                    'requested_end_date': '2026-11-29',
                    'equipment_transactions': approved
                        ? [
                            {
                              'transaction_status': 'awaiting_release',
                              'deposit_confirmed_at': null,
                              'return_due_at': '2026-11-29T15:59:00Z',
                            },
                          ]
                        : [],
                    'equipment_listings': {'item_name': 'Pressure Washer'},
                  },
                ]);
              case '/rest/v1/rpc/booking_counterpart_names':
                return _jsonResponse(request, [
                  {'request_id': 80, 'counterpart_name': 'Ana Reyes'},
                ]);
              case '/rest/v1/rpc/advance_equipment_request':
                final params = jsonDecode(request.body) as Map<String, dynamic>;
                rpcCalls.add(params);
                approved = true;
                return _jsonResponse(request, {});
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
          home: ResidentRequestHistory(
            client: client,
            authUserId: authUserId,
            allIncoming: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final listScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('Pressure Washer'),
        200,
        scrollable: listScrollable,
      );
      expect(find.text('Pressure Washer'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.bySemanticsLabel('Waiting (0)'),
        -200,
        scrollable: listScrollable,
      );
      expect(find.bySemanticsLabel('Waiting (0)'), findsOneWidget);

      await tester.ensureVisible(find.bySemanticsLabel('Waiting (0)'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Waiting (0)'));
      await tester.pumpAndSettle();

      expect(find.text('No matching requests'), findsOneWidget);
      expect(find.text('Show all'), findsOneWidget);

      await tester.ensureVisible(find.text('Show all'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show all'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Pressure Washer'),
        200,
        scrollable: listScrollable,
      );
      expect(find.text('Pressure Washer'), findsOneWidget);

      await tester.ensureVisible(find.text('Approve request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Approve request'));
      await tester.pumpAndSettle();

      expect(rpcCalls, [
        {'target_request_id': 80, 'action': 'approve'},
      ]);
      expect(
        find.text('Request approved. Awaiting deposit before pickup.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Activity Queue supports search, same-day formatting, PayMongo totals, and quick Pay due / Overdue filters',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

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
                    'request_id': 75,
                    'request_type': 'rent',
                    'request_status': 'approved',
                    'requested_start_date': '2026-11-28',
                    'requested_end_date': '2026-11-29',
                    'equipment_transactions': [
                      {
                        'transaction_status': 'awaiting_release',
                        'agreed_rental_fee': 200,
                        'service_fee': 10,
                        'payment_status': 'unpaid',
                      },
                    ],
                    'equipment_listings': {'item_name': 'Grass Cutter'},
                  },
                  {
                    'request_id': 76,
                    'request_type': 'rent',
                    'request_status': 'approved',
                    'requested_start_date': '2026-11-25',
                    'requested_end_date': '2026-11-25',
                    'equipment_transactions': [
                      {
                        'transaction_status': 'released',
                        'agreed_rental_fee': 300,
                        'service_fee': 15,
                        'payment_status': 'paid',
                        'return_due_at': '2020-01-01T15:59:00Z',
                      },
                    ],
                    'equipment_listings': {'item_name': 'Cordless Drill'},
                  },
                ]);
              case '/rest/v1/rpc/booking_counterpart_names':
                return _jsonResponse(request, [
                  {'request_id': 75, 'counterpart_name': 'Marco Reyes'},
                  {'request_id': 76, 'counterpart_name': 'Elena Cruz'},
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

      // Same-day booking renders a single date, not a duplicated range.
      expect(find.text('Wed, Nov 25'), findsOneWidget);
      expect(find.text('Wed, Nov 25 – Wed, Nov 25'), findsNothing);

      // PayMongo payment breakdown appears cleanly below counterpart/fee.
      expect(
        find.text('Paid via PayMongo · Total ₱415 (incl. ₱15 fee)'),
        findsOneWidget,
      );

      // Dashboard quick-filter tap jumps straight to unpaid rentals.
      await tester.tap(find.text('Tap to view due rentals'));
      await tester.pumpAndSettle();
      expect(find.text('Grass Cutter'), findsOneWidget);
      expect(find.text('Cordless Drill'), findsNothing);
      expect(
        find.text('PayMongo due · Total ₱310 (incl. ₱10 fee)'),
        findsOneWidget,
      );

      // Overdue chip filters to overdue item.
      await tester.ensureVisible(find.text('Overdue (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Overdue (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Cordless Drill'), findsOneWidget);
      expect(find.text('Grass Cutter'), findsNothing);

      // Search filters and recovers cleanly via Clear search and filters.
      await tester.ensureVisible(find.bySemanticsLabel('All (2)'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('All (2)'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byType(TextField),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(find.byType(TextField), '#75');
      await tester.pumpAndSettle();
      expect(find.text('1 result'), findsOneWidget);
      expect(find.text('Grass Cutter'), findsOneWidget);
      expect(find.text('Cordless Drill'), findsNothing);

      await tester.enterText(find.byType(TextField), 'Nonexistent');
      await tester.pumpAndSettle();
      expect(find.text('0 results'), findsOneWidget);
      expect(find.text('Clear search and filters'), findsOneWidget);
      await tester.tap(find.text('Clear search and filters'));
      await tester.pumpAndSettle();
      expect(find.text('Cordless Drill'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Grass Cutter'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Grass Cutter'), findsOneWidget);
    },
  );

  testWidgets(
    'Owner Decline confirmation includes item, requester, and dates, and buttons stay >= 48dp',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      const authUserId = '453831b0-1580-4efe-bd04-c8c43171c930';
      final declinedCalls = <Map<String, dynamic>>[];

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
                    'request_id': 81,
                    'request_type': 'borrow',
                    'request_status': 'pending',
                    'requested_start_date': '2026-11-30',
                    'requested_end_date': '2026-11-30',
                    'equipment_transactions': [],
                    'equipment_listings': {'item_name': 'Extension Ladder'},
                  },
                ]);
              case '/rest/v1/rpc/booking_counterpart_names':
                return _jsonResponse(request, [
                  {'request_id': 81, 'counterpart_name': 'Ana Reyes'},
                ]);
              case '/rest/v1/rpc/decline_equipment_request':
                declinedCalls.add(
                  jsonDecode(request.body) as Map<String, dynamic>,
                );
                return _jsonResponse(request, {});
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
          home: ResidentRequestHistory(
            client: client,
            authUserId: authUserId,
            allIncoming: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final declineFinder = find.widgetWithText(OutlinedButton, 'Decline');
      await tester.scrollUntilVisible(
        declineFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(declineFinder).height, greaterThanOrEqualTo(48));

      await tester.tap(declineFinder);
      await tester.pumpAndSettle();

      expect(find.text('Decline this request?'), findsOneWidget);
      expect(
        find.text(
          "Decline Ana Reyes's request for Extension Ladder (Mon, Nov 30)?",
        ),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Decline'));
      await tester.pumpAndSettle();

      expect(declinedCalls, [
        {'target_request_id': 81},
      ]);
      expect(find.text('Request declined.'), findsOneWidget);
    },
  );

  testWidgets(
    'My requests filter chips wrap within 360px width without clipping History',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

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
                    'request_id': 7,
                    'request_type': 'borrow',
                    'request_status': 'cancelled',
                    'requested_start_date': '2026-11-25',
                    'requested_end_date': '2026-11-25',
                    'equipment_transactions': [],
                    'equipment_listings': {'item_name': 'yes'},
                  },
                  {
                    'request_id': 8,
                    'request_type': 'borrow',
                    'request_status': 'pending',
                    'requested_start_date': '2026-11-26',
                    'requested_end_date': '2026-11-26',
                    'equipment_transactions': [],
                    'equipment_listings': {'item_name': 'Drill'},
                  },
                  {
                    'request_id': 9,
                    'request_type': 'borrow',
                    'request_status': 'pending',
                    'requested_start_date': '2026-11-27',
                    'requested_end_date': '2026-11-27',
                    'equipment_transactions': [],
                    'equipment_listings': {'item_name': 'Saw'},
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
          home: ResidentRequestHistory(client: client, authUserId: authUserId),
        ),
      );
      await tester.pumpAndSettle();

      final centersY = <double>[];
      for (final label in [
        'All (3)',
        'Action needed (0)',
        'Waiting (2)',
        'History (1)',
      ]) {
        final tab = find.bySemanticsLabel(label);
        expect(tab, findsOneWidget);
        expect(tester.getBottomRight(tab).dx, lessThanOrEqualTo(360.0));
        expect(tester.getTopLeft(tab).dx, greaterThanOrEqualTo(0.0));
        centersY.add(tester.getCenter(tab).dy);
      }
      for (final y in centersY.skip(1)) {
        expect(y, closeTo(centersY.first, 1.0));
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Lending hero keeps header compact and places List equipment inline without overlapping search',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      const authUserId = '453831b0-1580-4efe-bd04-c8c43171c930';
      var addListingTaps = 0;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            switch (request.url.path) {
              case '/rest/v1/user_accounts':
                return _jsonResponse(request, {'user_id': 42});
              case '/rest/v1/equipment_requests':
                return _jsonResponse(request, const []);
              default:
                return _jsonResponse(request, const []);
            }
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          theme: residentDarkTheme(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(393, 852),
              padding: EdgeInsets.only(top: 59),
            ),
            child: ResidentRequestHistory(
              client: client,
              authUserId: authUserId,
              allIncoming: true,
              greetingName: 'stbryanflores',
              roleMode: HulamRoleMode.lending,
              onRoleModeChanged: (_) {},
              onAddListing: () => addListingTaps++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final heroFinder = find.byType(HulamExploreHero);
      expect(heroFinder, findsOneWidget);
      expect(find.text('Incoming requests'), findsOneWidget);
      final listButtonText = find.descendant(
        of: heroFinder,
        matching: find.text('List equipment'),
      );
      expect(listButtonText, findsOneWidget);

      final heroRect = tester.getRect(heroFinder);
      expect(heroRect.height, lessThanOrEqualTo(270));

      final buttonFinder = find.ancestor(
        of: listButtonText,
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      );
      final buttonRect = tester.getRect(buttonFinder);
      final searchRect = tester.getRect(find.byType(HulamSearchBar));
      expect(buttonRect.bottom, lessThanOrEqualTo(searchRect.top));

      await tester.tap(listButtonText);
      await tester.pump();
      expect(addListingTaps, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Lending hero stacks subtitleAction cleanly at 1.5x text scale without overlapping search',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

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
                return _jsonResponse(request, const []);
              default:
                return _jsonResponse(request, const []);
            }
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 800),
              textScaler: TextScaler.linear(1.5),
            ),
            child: ResidentRequestHistory(
              client: client,
              authUserId: authUserId,
              allIncoming: true,
              greetingName: 'stbryanflores',
              roleMode: HulamRoleMode.lending,
              onRoleModeChanged: (_) {},
              onAddListing: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Incoming requests'), findsOneWidget);
      final listButtonText = find.descendant(
        of: find.byType(HulamExploreHero),
        matching: find.text('List equipment'),
      );
      expect(listButtonText, findsOneWidget);

      final buttonFinder = find.ancestor(
        of: listButtonText,
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      );
      final buttonRect = tester.getRect(buttonFinder);
      final searchRect = tester.getRect(find.byType(HulamSearchBar));
      expect(buttonRect.bottom, lessThanOrEqualTo(searchRect.top));
      expect(tester.takeException(), isNull);
    },
  );

  for (final entry in <String, ThemeData>{
    'light': residentTheme(),
    'dark': residentDarkTheme(),
  }.entries) {
    testWidgets(
      'Lending hero subtitleAction meets tap-target and labeled-target guidelines (${entry.key})',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          final controller = TextEditingController();
          addTearDown(controller.dispose);

          await tester.pumpWidget(
            MaterialApp(
              theme: entry.value,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: HulamExploreHero(
                    title: 'Good evening, stbryanflores',
                    subtitle: 'Incoming requests',
                    tone: HulamHeroTone.lending,
                    dense: true,
                    subtitleAction: FilledButton.icon(
                      onPressed: () {},
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 36),
                        tapTargetSize: MaterialTapTargetSize.padded,
                        padding: const EdgeInsets.symmetric(
                          horizontal: HulamSpace.md,
                          vertical: HulamSpace.xs + 2,
                        ),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('List equipment'),
                    ),
                    searchBar: HulamSearchBar(
                      controller: controller,
                      semanticLabel: 'Search requests',
                      hintText: 'Search item, borrower, or #id…',
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        } finally {
          handle.dispose();
        }
      },
    );
  }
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
