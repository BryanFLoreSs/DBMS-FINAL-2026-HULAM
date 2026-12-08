import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/resident_listing_schedule.dart';
import 'package:hulam/resident_notifications.dart';
import 'package:hulam/resident_owner_listings.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

http.Response _jsonResponse(http.Request request, Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
  request: request,
);

void main() {
  testWidgets(
    'ResidentNotificationBellButton renders unread count and 9+ cap with semantics',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                ResidentNotificationBellButton(
                  unreadCount: 0,
                  onPressed: () {},
                ),
                ResidentNotificationBellButton(
                  unreadCount: 3,
                  onPressed: () {},
                ),
                ResidentNotificationBellButton(
                  unreadCount: 12,
                  onPressed: () {},
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('3'), findsOneWidget);
      expect(find.text('9+'), findsOneWidget);
      expect(find.bySemanticsLabel('Notifications'), findsOneWidget);
      expect(find.bySemanticsLabel('Notifications (3 unread)'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Notifications (12 unread)'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'ResidentNotificationsScreen filters by category, marks read, and triggers inline quick-actions',
    (tester) async {
      final markReadPayloads = <Object?>[];
      final triggeredActions = <(int, String)>[];

      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            switch (request.url.path) {
              case '/rest/v1/rpc/get_my_notifications':
                return _jsonResponse(request, [
                  {
                    'notification_id': 1,
                    'audience': 'user',
                    'category': 'schedule',
                    'title': 'Date conflict on Pressure Washer',
                    'body': 'Juan requested Dec 10 – Dec 12, overlapping 1 other request(s).',
                    'action_type': 'auto_arrange_dates',
                    'action_payload': {
                      'listing_id': 77,
                      'listing_name': 'Pressure Washer',
                      'request_id': 501,
                    },
                    'is_read': false,
                    'created_at': DateTime.now().toIso8601String(),
                  },
                  {
                    'notification_id': 2,
                    'audience': 'user',
                    'category': 'message',
                    'title': 'Message from Maria · Cordless Drill',
                    'body': 'Hi! Is the drill ready for pickup?',
                    'action_type': 'open_chat',
                    'action_payload': {
                      'request_id': 502,
                      'listing_id': 78,
                      'listing_name': 'Cordless Drill',
                      'counterpart_name': 'Maria',
                    },
                    'is_read': false,
                    'created_at': DateTime.now().toIso8601String(),
                  },
                  {
                    'notification_id': 3,
                    'audience': 'user',
                    'category': 'promotion',
                    'title': 'Promoted to Level 2: Active Sharer',
                    'body': 'Paid equipment rentals are now unlocked along with a 5% fee discount!',
                    'action_type': 'open_profile',
                    'action_payload': {'level': 2},
                    'is_read': true,
                    'created_at': DateTime.now().toIso8601String(),
                  },
                  {
                    'notification_id': 4,
                    'audience': 'user',
                    'category': 'listing_review',
                    'title': 'Listing approved: Folding Ladder',
                    'body': 'Your equipment listing is now live on Explore.',
                    'action_type': 'open_listing',
                    'action_payload': {'listing_id': 79},
                    'is_read': true,
                    'created_at': DateTime.now().toIso8601String(),
                  },
                ]);
              case '/rest/v1/rpc/mark_notification_read':
                markReadPayloads.add(jsonDecode(request.body));
                return http.Response(
                  'null',
                  200,
                  headers: {'content-type': 'application/json'},
                  request: request,
                );
              default:
                return _jsonResponse(request, []);
            }
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ResidentNotificationsScreen(
                          client: client,
                          onAction: (item, actionType) {
                            triggeredActions.add((
                              item.notificationId,
                              actionType,
                            ));
                          },
                        ),
                      ),
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // All notifications render with inline action buttons.
      expect(find.text('Date conflict on Pressure Washer'), findsOneWidget);
      expect(find.text('Message from Maria · Cordless Drill'), findsOneWidget);
      expect(find.text('Promoted to Level 2: Active Sharer'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Listing approved: Folding Ladder'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Listing approved: Folding Ladder'), findsOneWidget);
      expect(find.text('Auto-arrange dates'), findsOneWidget);
      expect(find.text('Reply in chat'), findsOneWidget);
      expect(find.text('View perks & level'), findsOneWidget);

      // Filter to Promotions.
      await tester.ensureVisible(find.text('Promotions'));
      await tester.tap(find.text('Promotions'));
      await tester.pumpAndSettle();
      expect(find.text('Promoted to Level 2: Active Sharer'), findsOneWidget);
      expect(find.text('Date conflict on Pressure Washer'), findsNothing);

      // Filter to Schedule and tap Auto-arrange dates.
      await tester.tap(find.text('Schedule (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Date conflict on Pressure Washer'), findsOneWidget);

      await tester.tap(find.text('Auto-arrange dates'));
      await tester.pumpAndSettle();

      expect(triggeredActions, [(1, 'auto_arrange_dates')]);
      expect(markReadPayloads, contains(equals({'target_notification_id': 1})));
    },
  );

  testWidgets(
    'ListingScheduleCalendarScreen opens Auto-assign dates dialog automatically when openAutoAssignOnLoad is true',
    (tester) async {
      final tomorrow = DateUtils.dateOnly(
        DateTime.now().add(const Duration(days: 1)),
      );
      final dayAfter = tomorrow.add(const Duration(days: 1));
      String iso(DateTime d) =>
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            switch (request.url.path) {
              case '/rest/v1/rpc/owner_listing_applicants_and_schedule':
                return _jsonResponse(request, [
                  {
                    'request_id': 101,
                    'listing_id': 77,
                    'requester_id': 11,
                    'requester_name': 'Ana Santos',
                    'request_type': 'borrow',
                    'request_status': 'pending',
                    'requested_start_date': iso(tomorrow),
                    'requested_end_date': iso(dayAfter),
                    'submitted_at': DateTime.now().toIso8601String(),
                    'borrower_avg_rating': 5.0,
                    'borrower_rating_count': 2,
                    'completed_returns_count': 2,
                  },
                ]);
              case '/rest/v1/equipment_availability':
                return _jsonResponse(request, []);
              default:
                return _jsonResponse(request, []);
            }
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          home: ListingScheduleCalendarScreen(
            client: client,
            listingId: 77,
            listingName: 'Pressure Washer',
            openAutoAssignOnLoad: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Auto-assign dates'), findsOneWidget);
      expect(find.text('Ana Santos'), findsWidgets);
    },
  );

  testWidgets(
    'ResidentOwnerListings top bar renders notification bell without overflow at 360x800 and 412x915',
    (tester) async {
      for (final size in const [Size(360, 800), Size(412, 915)]) {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final client = (await tester.runAsync(
          () async => SupabaseClient(
            'https://hulam.example.invalid',
            'sb_publishable_test',
            httpClient: MockClient((request) async {
              switch (request.url.path) {
                case '/rest/v1/user_accounts':
                  return _jsonResponse(request, {'user_id': 42});
                case '/rest/v1/rpc/get_my_unread_notification_count':
                  return _jsonResponse(request, 4);
                default:
                  return _jsonResponse(request, []);
              }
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

        expect(find.byTooltip('Notifications'), findsOneWidget);
        expect(find.text('4'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
