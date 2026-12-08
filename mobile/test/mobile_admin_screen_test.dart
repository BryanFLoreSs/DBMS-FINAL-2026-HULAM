import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/listing_photos.dart';
import 'package:hulam/mobile_admin_screen.dart';
import 'package:hulam/resident_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  Future<SupabaseClient> buildMockClient(
    WidgetTester tester, {
    List<({String method, String path, Object? body})>? recordedRequests,
    List<Map<String, String>>? recordedListingQueries,
    bool failListingsOnce = false,
    List<Map<String, dynamic>>? overrideListings,
    List<Map<String, dynamic>> extraTransactions = const [],
  }) async {
    var listingAttempts = 0;
    final client = (await tester.runAsync(
      () async => SupabaseClient(
        'https://hulam.example.invalid',
        'sb_publishable_test',
        httpClient: MockClient((request) async {
          final path = request.url.path;
          Object? decodedBody;
          if (request.body.isNotEmpty) {
            try {
              decodedBody = jsonDecode(request.body);
            } catch (_) {
              decodedBody = request.body;
            }
          }
          recordedRequests?.add((
            method: request.method,
            path: path,
            body: decodedBody,
          ));

          if (path.endsWith('/equipment_listings')) {
            recordedListingQueries?.add(request.url.queryParameters);
            listingAttempts++;
            if (failListingsOnce && listingAttempts == 1) {
              return http.Response(
                jsonEncode({'message': 'Transient network error'}),
                500,
                headers: {'content-type': 'application/json'},
                request: request,
              );
            }
            return http.Response(
              jsonEncode(
                overrideListings ??
                    [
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
                          {
                            'review_outcome': 'approved',
                            'notes': 'Verified in person',
                          },
                        ],
                      },
                    ],
              ),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }

          if (path.endsWith('/listing_reviews') && request.method == 'POST') {
            return http.Response(
              jsonEncode([
                {'review_id': 99},
              ]),
              201,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }

          final allTransactions = <Map<String, dynamic>>[
            {
              'transaction_id': 7,
              'transaction_status': 'released',
              'agreed_rental_fee': 300,
              'service_fee': 15,
              'payment_status': 'paid',
              'return_due_at': '2020-01-01T15:59:00Z',
              'paid_at': '2026-11-18T02:00:00Z',
              'equipment_requests': {
                'requested_start_date': '2026-11-18',
                'requested_end_date': '2026-11-19',
                'request_type': 'rent',
                'requester': {'full_name': 'Ana Santos'},
                'equipment_listings': {
                  'item_name': 'Pressure Washer',
                  'owner': {'full_name': 'Marco Reyes'},
                },
              },
            },
            {
              'transaction_id': 8,
              'transaction_status': 'returned',
              'agreed_rental_fee': null,
              'service_fee': 0,
              'payment_status': 'waived',
              'return_due_at': '2026-11-20T15:59:00Z',
              'returned_at': '2026-11-20T09:00:00Z',
              'equipment_requests': {
                'requested_start_date': '2026-11-20',
                'requested_end_date': '2026-11-20',
                'request_type': 'borrow',
                'requester': {'full_name': 'Lito Gomez'},
                'equipment_listings': {
                  'item_name': 'Step Ladder',
                  'owner': {'full_name': 'Elena Cruz'},
                },
              },
            },
            ...extraTransactions,
          ];

          if (path.endsWith('/equipment_transactions')) {
            return http.Response(
              jsonEncode(allTransactions),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }

          if (path.endsWith('/rpc/moderator_list_watchlist')) {
            final watchlist = allTransactions.map((tx) {
              final req = tx['equipment_requests'] as Map<String, dynamic>;
              final requester = req['requester'] as Map<String, dynamic>;
              final listing = req['equipment_listings'] as Map<String, dynamic>;
              final owner = listing['owner'] as Map<String, dynamic>;
              return {
                'transaction_id': tx['transaction_id'],
                'transaction_status': tx['transaction_status'],
                'return_due_at': tx['return_due_at'],
                'released_at': tx['released_at'],
                'returned_at': tx['returned_at'],
                'payment_status': tx['payment_status'],
                'requested_start_date': req['requested_start_date'],
                'requested_end_date': req['requested_end_date'],
                'request_type': req['request_type'],
                'borrower_name': requester['full_name'],
                'item_name': listing['item_name'],
                'owner_name': owner['full_name'],
              };
            }).toList();
            return http.Response(
              jsonEncode(watchlist),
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

          if (path.endsWith('/user_accounts')) {
            return http.Response(
              jsonEncode([
                {
                  'user_id': 11,
                  'full_name': 'Carlos Mendoza',
                  'account_role': 'resident',
                  'account_status': 'active',
                  'verification_status': 'pending',
                  'id_document_path': '11/id.jpg',
                  'verification_notes': null,
                },
                {
                  'user_id': 12,
                  'full_name': 'Web Mod',
                  'account_role': 'web_admin',
                  'account_status': 'active',
                  'verification_status': 'verified',
                  'id_document_path': null,
                  'verification_notes': null,
                },
                {
                  'user_id': 13,
                  'full_name': 'Rosa Villanueva',
                  'account_role': 'resident',
                  'account_status': 'inactive',
                  'verification_status': 'rejected',
                  'id_document_path': '13/id.jpg',
                  'verification_notes': 'Blurry ID photo',
                },
              ]),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }

          if (path.endsWith('/rpc/review_resident_verification')) {
            return http.Response(
              'null',
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }

          if (path.endsWith('/storage/v1/object/sign/resident-ids/11/id.jpg')) {
            return http.Response(
              jsonEncode({
                'signedURL': '/object/sign/resident-ids/11/id.jpg?token=signed',
              }),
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

      // Moderator only gets Listings & Transactions (no Accounts tab).
      expect(find.text('HULAM Moderator'), findsOneWidget);
      expect(find.text('Web Mod · Moderator'), findsOneWidget);
      expect(find.textContaining('Web Admin'), findsNothing);
      expect(find.text('Listings'), findsOneWidget);
      expect(find.text('Transactions'), findsOneWidget);
      expect(find.text('Accounts'), findsNothing);

      // Pending filter shows only pending listing with human-readable labels and cover thumbnail.
      expect(find.byType(HulamListingThumbnail), findsAtLeastNWidgets(1));
      expect(find.text('Cordless Drill'), findsOneWidget);
      expect(find.text('Pending review'), findsOneWidget);
      expect(find.text('Owner: Marco Reyes · ₱200/day · Rent'), findsOneWidget);
      expect(find.text('Folding Table'), findsNothing);

      // Tapping the thumbnail expands ListingPhotos inline.
      await tester.tap(find.byType(HulamListingThumbnail).first);
      await tester.pumpAndSettle();
      expect(find.byType(ListingPhotos), findsOneWidget);
      expect(find.text('Hide photos'), findsOneWidget);

      // Switching to All listings reveals approved items and existing review note.
      await tester.tap(find.bySemanticsLabel('All listings (2)'));
      await tester.pumpAndSettle();
      expect(find.text('Folding Table'), findsOneWidget);
      expect(find.text('Approved'), findsOneWidget);
      expect(find.text('Note: Verified in person'), findsOneWidget);

      // Search filters results and Clear filters recovers from an unmatched query.
      await tester.enterText(find.byType(TextField), 'Nonexistent');
      await tester.pumpAndSettle();
      expect(find.text('No records match "Nonexistent".'), findsOneWidget);
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('Cordless Drill'), findsOneWidget);

      // Transactions tab hides financial KPIs from moderators while showing watchlist & filters.
      await tester.tap(find.text('Transactions'));
      await tester.pumpAndSettle();
      expect(find.text('Paid rental volume'), findsNothing);
      expect(find.text('Pressure Washer'), findsOneWidget);
      expect(
        find.text('Borrower: Ana Santos · Owner: Marco Reyes'),
        findsOneWidget,
      );
      expect(find.text('Overdue'), findsOneWidget);
      expect(find.textContaining('Paid (PayMongo)'), findsOneWidget);

      await tester.ensureVisible(find.bySemanticsLabel('Completed (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Completed (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Step Ladder'), findsOneWidget);
      expect(find.text('Pressure Washer'), findsNothing);

      await tester.ensureVisible(find.bySemanticsLabel('Needs attention (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Needs attention (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Pressure Washer'), findsOneWidget);
      expect(find.text('Step Ladder'), findsNothing);
    },
  );

  testWidgets(
    'System Admin sees Accounts tab, filters statuses, and validates ID rejection',
    (tester) async {
      final recorded = <({String method, String path, Object? body})>[];
      final client = await buildMockClient(tester, recordedRequests: recorded);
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

      await tester.tap(find.text('Accounts'));
      await tester.pumpAndSettle();

      expect(find.text('Carlos Mendoza'), findsOneWidget);

      // Filter to Inactive shows only Rosa Villanueva and her rejection note.
      await tester.ensureVisible(find.bySemanticsLabel('Inactive (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Inactive (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Rosa Villanueva'), findsOneWidget);
      expect(find.text('Note: Blurry ID photo'), findsOneWidget);
      expect(find.text('Carlos Mendoza'), findsNothing);

      // Filter to ID Pending shows Carlos Mendoza and Reject ID validates blank input.
      await tester.ensureVisible(find.bySemanticsLabel('ID Pending (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('ID Pending (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Carlos Mendoza'), findsOneWidget);

      await tester.tap(find.text('Reject ID'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a reason to reject.'), findsOneWidget);

      await tester.enterText(find.byType(TextField).last, 'Expired ID');
      await tester.tap(find.text('Submit'));
      await tester.pumpAndSettle();

      final rejectionCall = recorded.lastWhere(
        (entry) => entry.path.endsWith('/rpc/review_resident_verification'),
      );
      expect(rejectionCall.body, {
        'target_user_id': 11,
        'decision': 'rejected',
        'notes': 'Expired ID',
      });
    },
  );

  testWidgets('Listing load failure shows Retry and submits Approve review', (
    tester,
  ) async {
    final recorded = <({String method, String path, Object? body})>[];
    final client = await buildMockClient(
      tester,
      recordedRequests: recorded,
      failListingsOnce: true,
    );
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

    expect(
      find.text('Could not load records. Pull down or tap Refresh.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Cordless Drill'), findsOneWidget);
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();

    final reviewInsert = recorded.lastWhere(
      (entry) =>
          entry.method == 'POST' && entry.path.endsWith('/listing_reviews'),
    );
    expect(reviewInsert.body, {
      'listing_id': 1,
      'administrator_id': 1,
      'review_outcome': 'approved',
      'notes': null,
    });
  });

  testWidgets(
    'Transactions filters Overdue and Unpaid rows and searches by status and listing #id',
    (tester) async {
      final client = await buildMockClient(
        tester,
        extraTransactions: [
          {
            'transaction_id': 9,
            'transaction_status': 'awaiting_release',
            'agreed_rental_fee': 150,
            'service_fee': 10,
            'payment_status': 'unpaid',
            'return_due_at': '2029-12-01T15:59:00Z',
            'equipment_requests': {
              'requested_start_date': '2029-11-30',
              'requested_end_date': '2029-12-01',
              'request_type': 'rent',
              'requester': {'full_name': 'Bea Flores'},
              'equipment_listings': {
                'item_name': 'Circular Saw',
                'owner': {'full_name': 'Marco Reyes'},
              },
            },
          },
        ],
      );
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

      // Listings tab supports searching by #id and displays result count.
      await tester.tap(find.bySemanticsLabel('All listings (2)'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '#2');
      await tester.pumpAndSettle();
      expect(find.text('1 result'), findsOneWidget);
      expect(find.text('Folding Table'), findsOneWidget);
      expect(find.text('Cordless Drill'), findsNothing);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();

      // Transactions tab exposes Overdue and Unpaid filters.
      await tester.tap(find.text('Transactions'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.bySemanticsLabel('Overdue (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Overdue (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Pressure Washer'), findsOneWidget);
      expect(find.text('Circular Saw'), findsNothing);
      expect(find.text('Step Ladder'), findsNothing);

      await tester.ensureVisible(find.bySemanticsLabel('Unpaid (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Unpaid (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Circular Saw'), findsOneWidget);
      expect(find.text('Pressure Washer'), findsNothing);
      expect(find.text('Step Ladder'), findsNothing);

      await tester.ensureVisible(find.bySemanticsLabel('All (3)'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('All (3)'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'overdue');
      await tester.pumpAndSettle();
      expect(find.text('Pressure Washer'), findsOneWidget);
      expect(find.text('Circular Saw'), findsNothing);
    },
  );

  testWidgets(
    'Verify ID requires confirmation before submitting verification',
    (tester) async {
      final recorded = <({String method, String path, Object? body})>[];
      final client = await buildMockClient(tester, recordedRequests: recorded);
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

      await tester.tap(find.text('Accounts'));
      await tester.pumpAndSettle();

      // Tapping Verify ID opens a confirmation dialog; Cancel submits nothing.
      await tester.tap(find.text('Verify ID').first);
      await tester.pumpAndSettle();
      expect(find.text('Verify Carlos Mendoza?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        recorded.where(
          (entry) => entry.path.endsWith('/rpc/review_resident_verification'),
        ),
        isEmpty,
      );

      // Confirming submits decision: 'verified'.
      await tester.tap(find.text('Verify ID').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Verify ID').last);
      await tester.pumpAndSettle();

      final verifyCall = recorded.lastWhere(
        (entry) => entry.path.endsWith('/rpc/review_resident_verification'),
      );
      expect(verifyCall.body, {'target_user_id': 11, 'decision': 'verified'});
    },
  );

  testWidgets(
    'MobileAdminScreen lays out cleanly at 360x720 with 1.6x text scale',
    (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final client = await buildMockClient(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: MobileAdminScreen(
            client: client,
            adminUserId: 1,
            adminName: 'Bryan Administrator Long Name',
            accountRole: 'administrator',
            signingOut: false,
            onSignOut: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Cordless Drill'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Transactions'));
      await tester.pumpAndSettle();
      expect(find.text('Maintainer fees collected'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('Pressure Washer'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Pressure Washer'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Accounts'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Carlos Mendoza'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Carlos Mendoza'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'escapeCsvField neutralizes formula prefixes and quotes special characters',
    () {
      expect(escapeCsvField('=SUM(A1:A2)'), "'=SUM(A1:A2)");
      expect(escapeCsvField('+123'), "'+123");
      expect(escapeCsvField('-cmd'), "'-cmd");
      expect(escapeCsvField('@cmd'), "'@cmd");
      expect(escapeCsvField('Drill, "18V"'), '"Drill, ""18V"""');
      expect(escapeCsvField(null), '');
    },
  );

  test(
    'buildAdminTransactionsCsv formats header and transaction ledger rows',
    () {
      final csv = buildAdminTransactionsCsv([
        {
          'transaction_id': 7,
          'transaction_status': 'released',
          'agreed_rental_fee': 300,
          'service_fee': 15,
          'payment_status': 'paid',
          'return_due_at': '2026-11-19T15:59:00Z',
          'paid_at': '2026-11-18T02:00:00Z',
          'equipment_requests': {
            'request_type': 'rent',
            'requester': {'full_name': 'Ana Santos'},
            'equipment_listings': {
              'item_name': 'Pressure Washer',
              'owner': {'full_name': '=Marco Reyes'},
            },
          },
        },
        {
          'transaction_id': 8,
          'transaction_status': 'returned',
          'agreed_rental_fee': null,
          'service_fee': 0,
          'payment_status': 'waived',
          'return_due_at': '2026-11-20T15:59:00Z',
          'equipment_requests': {
            'request_type': 'borrow',
            'requester': {'full_name': 'Lito Gomez'},
            'equipment_listings': {
              'item_name': 'Step Ladder',
              'owner': {'full_name': 'Elena Cruz'},
            },
          },
        },
      ], now: DateTime.utc(2026, 11, 21));

      final lines = csv.trimRight().split('\r\n');
      expect(lines.length, 3);
      expect(
        lines.first,
        'Ref,Equipment,Type,Borrower,Owner,Rental Fee (PHP),'
        'Maintainer Service Fee (PHP),Payment Status,Transaction Status,'
        'Return Due (ISO),Paid At (ISO),Overdue',
      );
      expect(
        lines[1],
        "7,Pressure Washer,Rental,Ana Santos,'=Marco Reyes,300.00,15.00,"
        'paid,released,2026-11-19T15:59:00Z,2026-11-18T02:00:00Z,Yes',
      );
      expect(
        lines[2],
        '8,Step Ladder,Borrowing,Lito Gomez,Elena Cruz,0.00,0.00,'
        'waived,returned,2026-11-20T15:59:00Z,,No',
      );
    },
  );

  testWidgets(
    'Listings orders embedded reviews newest-first and offers View all listings on empty pending queue',
    (tester) async {
      final queries = <Map<String, String>>[];
      final client = await buildMockClient(
        tester,
        recordedListingQueries: queries,
        overrideListings: [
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
              {
                'review_id': 1,
                'review_outcome': 'rejected',
                'notes': 'Add clearer photo',
                'reviewed_at': '2026-11-18T08:00:00Z',
              },
              {
                'review_id': 2,
                'review_outcome': 'approved',
                'notes': 'Updated photo verified',
                'reviewed_at': '2026-11-19T08:00:00Z',
              },
            ],
          },
        ],
      );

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

      // PostgREST query orders and limits embedded listing_reviews.
      expect(queries, isNotEmpty);
      expect(
        queries.first['listing_reviews.order'],
        'reviewed_at.desc.nullslast,review_id.desc.nullslast',
      );
      expect(queries.first['listing_reviews.limit'], '1');

      // Empty pending queue provides a one-tap View all listings action.
      expect(find.text('No listings are waiting for review.'), findsOneWidget);
      await tester.tap(find.text('View all listings'));
      await tester.pumpAndSettle();

      expect(find.text('Folding Table'), findsOneWidget);
      expect(find.text('Approved'), findsOneWidget);
      expect(find.text('Note: Updated photo verified'), findsOneWidget);
      expect(find.text('Rejected'), findsNothing);
    },
  );

  testWidgets(
    'Transactions Copy CSV copies visible rows and Accounts supports role/status search and inline Barangay ID dialog',
    (tester) async {
      String? copiedCsv;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedCsv = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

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

      // Transactions: System Admin sees financial KPIs, filters Overdue (1), and copies CSV.
      await tester.tap(find.text('Transactions'));
      await tester.pumpAndSettle();
      expect(find.text('Paid rental volume'), findsOneWidget);
      expect(find.text('₱300'), findsOneWidget);
      expect(find.text('Paid via PayMongo'), findsOneWidget);
      await tester.ensureVisible(find.bySemanticsLabel('Overdue (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Overdue (1)'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Copy CSV (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Copied 1 transaction as CSV.'), findsOneWidget);
      expect(copiedCsv, isNotNull);
      expect(copiedCsv, contains('Pressure Washer'));
      expect(copiedCsv, isNot(contains('Step Ladder')));

      // Accounts: search by role and verification notes, then open View ID dialog.
      await tester.tap(find.text('Accounts'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'web_admin');
      await tester.pumpAndSettle();
      expect(find.text('Web Mod'), findsOneWidget);
      expect(find.text('Carlos Mendoza'), findsNothing);

      await tester.enterText(find.byType(TextField), 'Blurry ID');
      await tester.pumpAndSettle();
      expect(find.text('Rosa Villanueva'), findsOneWidget);

      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('View ID').first);
      await tester.pumpAndSettle();
      expect(find.text('Carlos Mendoza · Barangay ID'), findsOneWidget);
      expect(find.text('Open externally'), findsOneWidget);
      await tester.tap(find.text('Close').last);
      await tester.pumpAndSettle();
      expect(find.text('Carlos Mendoza · Barangay ID'), findsNothing);
    },
  );

  testWidgets(
    'MobileAdminScreen lays out cleanly on narrow 320x640 phone at 1.8x text scale',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final client = await buildMockClient(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
          home: MobileAdminScreen(
            client: client,
            adminUserId: 1,
            adminName: 'Bryan Administrator',
            accountRole: 'administrator',
            signingOut: false,
            onSignOut: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Transactions'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Copy CSV (2)'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Copy CSV (2)'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Accounts'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
