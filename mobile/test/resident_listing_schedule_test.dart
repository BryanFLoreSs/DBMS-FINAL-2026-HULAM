import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/hulam_floating_nav_bar.dart';
import 'package:hulam/resident_borrower_indicators.dart';
import 'package:hulam/resident_listing_schedule.dart';
import 'package:hulam/resident_owner_listings.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

http.Response _jsonResponse(http.Request request, Object? body) =>
    http.Response(
      jsonEncode(body),
      200,
      request: request,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  testWidgets('BorrowerTrustBadge renders tier labels for all rating bands', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              BorrowerTrustBadge(
                summary: BorrowerTrustSummary(
                  averageRating: 4.9,
                  ratingCount: 6,
                ),
              ),
              BorrowerTrustBadge(
                summary: BorrowerTrustSummary(
                  averageRating: 4.0,
                  ratingCount: 3,
                ),
              ),
              BorrowerTrustBadge(
                summary: BorrowerTrustSummary(
                  averageRating: 2.8,
                  ratingCount: 2,
                ),
              ),
              BorrowerTrustBadge(
                summary: BorrowerTrustSummary(
                  averageRating: null,
                  ratingCount: 0,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('4.9 (6) · Trusted'), findsOneWidget);
    expect(find.text('4.0 (3) · Reliable'), findsOneWidget);
    expect(find.text('2.8 (2) · Low rating'), findsOneWidget);
    expect(find.text('New borrower'), findsOneWidget);
  });

  testWidgets(
    'My listings shows recent 3 applicants with ratings and +1 more overflow',
    (tester) async {
      const authUserId = '453831b0-1580-4efe-bd04-c8c43171c930';
      final today = DateUtils.dateOnly(DateTime.now());
      String iso(DateTime d) =>
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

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
                    'item_name': 'Cordless Drill',
                    'description': 'Ready for home repairs.',
                    'offer_type': 'borrow',
                    'listing_status': 'active',
                    'rental_rate': null,
                    'rate_unit': null,
                    'deposit_amount': 100,
                  },
                ]);
              case '/rest/v1/rpc/my_listing_review_statuses':
                return _jsonResponse(request, [
                  {
                    'listing_id': 11,
                    'review_outcome': 'approved',
                    'notes': null,
                  },
                ]);
              case '/rest/v1/rpc/owner_listing_applicants_and_schedule':
                return _jsonResponse(request, [
                  {
                    'request_id': 101,
                    'listing_id': 11,
                    'requester_id': 1,
                    'requester_name': 'Ana Santos',
                    'requester_avatar_path': null,
                    'request_type': 'borrow',
                    'request_status': 'pending',
                    'transaction_status': null,
                    'payment_status': null,
                    'requested_start_date': iso(
                      today.add(const Duration(days: 1)),
                    ),
                    'requested_end_date': iso(
                      today.add(const Duration(days: 2)),
                    ),
                    'submitted_at': today.toIso8601String(),
                    'borrower_avg_rating': 4.9,
                    'borrower_rating_count': 5,
                    'completed_returns_count': 5,
                  },
                  {
                    'request_id': 102,
                    'listing_id': 11,
                    'requester_id': 2,
                    'requester_name': 'Ben Cruz',
                    'requester_avatar_path': null,
                    'request_type': 'borrow',
                    'request_status': 'pending',
                    'transaction_status': null,
                    'payment_status': null,
                    'requested_start_date': iso(
                      today.add(const Duration(days: 3)),
                    ),
                    'requested_end_date': iso(
                      today.add(const Duration(days: 3)),
                    ),
                    'submitted_at': today.toIso8601String(),
                    'borrower_avg_rating': 3.8,
                    'borrower_rating_count': 2,
                    'completed_returns_count': 2,
                  },
                  {
                    'request_id': 103,
                    'listing_id': 11,
                    'requester_id': 3,
                    'requester_name': 'Cara Lim',
                    'requester_avatar_path': null,
                    'request_type': 'borrow',
                    'request_status': 'pending',
                    'transaction_status': null,
                    'payment_status': null,
                    'requested_start_date': iso(
                      today.add(const Duration(days: 4)),
                    ),
                    'requested_end_date': iso(
                      today.add(const Duration(days: 5)),
                    ),
                    'submitted_at': today.toIso8601String(),
                    'borrower_avg_rating': null,
                    'borrower_rating_count': 0,
                    'completed_returns_count': 0,
                  },
                  {
                    'request_id': 104,
                    'listing_id': 11,
                    'requester_id': 4,
                    'requester_name': 'Dino Reyes',
                    'requester_avatar_path': null,
                    'request_type': 'borrow',
                    'request_status': 'pending',
                    'transaction_status': null,
                    'payment_status': null,
                    'requested_start_date': iso(
                      today.add(const Duration(days: 6)),
                    ),
                    'requested_end_date': iso(
                      today.add(const Duration(days: 6)),
                    ),
                    'submitted_at': today.toIso8601String(),
                    'borrower_avg_rating': 4.5,
                    'borrower_rating_count': 1,
                    'completed_returns_count': 1,
                  },
                ]);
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
            userId: authUserId,
            signingOut: false,
            onSignOut: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lending').first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(HulamFloatingNavBar),
          matching: find.text('My listings'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Recent applying to borrow (4)'), findsOneWidget);
      expect(find.text('+1 more'), findsOneWidget);
      expect(find.text('Ana Santos'), findsOneWidget);
      expect(find.text('Ben Cruz'), findsOneWidget);
      expect(find.text('Cara Lim'), findsOneWidget);
      expect(find.text('Dino Reyes'), findsNothing);
      expect(find.text('4.9 · Trusted'), findsOneWidget);
      expect(find.text('3.8 · Reliable'), findsOneWidget);
      expect(find.text('New'), findsOneWidget);
      expect(find.text('Schedule'), findsOneWidget);
    },
  );

  testWidgets(
    'ListingScheduleCalendarScreen reschedules borrower via RPC on select + tap day',
    (tester) async {
      final today = DateUtils.dateOnly(DateTime.now());
      final initialStart = DateTime(today.year, today.month, 20);
      final targetDay = initialStart.isBefore(today)
          ? DateTime(today.year, today.month + 1, 15)
          : DateTime(today.year, today.month, 22);
      final effectiveStart = initialStart.isBefore(today)
          ? DateTime(today.year, today.month + 1, 10)
          : initialStart;
      final effectiveEnd = effectiveStart.add(const Duration(days: 1));
      String iso(DateTime d) =>
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

      Map<String, dynamic>? capturedReschedule;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            switch (request.url.path) {
              case '/rest/v1/rpc/owner_listing_applicants_and_schedule':
                return _jsonResponse(request, [
                  {
                    'request_id': 501,
                    'listing_id': 11,
                    'requester_id': 7,
                    'requester_name': 'Ana Santos',
                    'requester_avatar_path': null,
                    'request_type': 'borrow',
                    'request_status': 'pending',
                    'transaction_status': null,
                    'payment_status': null,
                    'requested_start_date': iso(effectiveStart),
                    'requested_end_date': iso(effectiveEnd),
                    'submitted_at': today.toIso8601String(),
                    'borrower_avg_rating': 4.8,
                    'borrower_rating_count': 4,
                    'completed_returns_count': 4,
                  },
                ]);
              case '/rest/v1/equipment_availability':
                return _jsonResponse(request, []);
              case '/rest/v1/rpc/owner_reschedule_booking':
                capturedReschedule =
                    jsonDecode(request.body) as Map<String, dynamic>;
                return _jsonResponse(request, null);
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
            listingId: 11,
            listingName: 'Cordless Drill',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap borrower card to select, then tap target calendar day.
      await tester.tap(find.text('Ana Santos').first);
      await tester.pumpAndSettle();

      final targetDayFinder = find.text('${targetDay.day}');
      await tester.drag(find.byType(ListView).first, const Offset(0, -240));
      await tester.pumpAndSettle();
      await tester.ensureVisible(targetDayFinder);
      await tester.pumpAndSettle();
      await tester.tap(targetDayFinder);
      await tester.pumpAndSettle();

      expect(capturedReschedule, isNotNull);
      expect(capturedReschedule!['target_request_id'], 501);
      expect(capturedReschedule!['new_start_date'], iso(targetDay));
      expect(
        capturedReschedule!['new_end_date'],
        iso(targetDay.add(const Duration(days: 1))),
      );
    },
  );

  test('computeAutoAssignSchedule avoids blocked and approved dates and honors gap & priority', () {
    final today = DateUtils.dateOnly(DateTime.now());
    final approvedItem = ListingApplicantScheduleItem(
      requestId: 1,
      listingId: 11,
      requesterId: 10,
      requesterName: 'Approved User',
      requesterAvatarPath: null,
      requestType: 'borrow',
      requestStatus: 'approved',
      transactionStatus: 'awaiting_release',
      paymentStatus: 'unpaid',
      startDate: today,
      endDate: today.add(const Duration(days: 1)), // occupies day 0..1
      submittedAt: today.subtract(const Duration(hours: 3)),
      trustSummary: const BorrowerTrustSummary(
        averageRating: null,
        ratingCount: 0,
      ),
    );
    final pendingLowRating = ListingApplicantScheduleItem(
      requestId: 2,
      listingId: 11,
      requesterId: 11,
      requesterName: 'First Applicant',
      requesterAvatarPath: null,
      requestType: 'borrow',
      requestStatus: 'pending',
      transactionStatus: null,
      paymentStatus: null,
      startDate: today.add(const Duration(days: 10)),
      endDate: today.add(const Duration(days: 11)), // 2d
      submittedAt: today.subtract(const Duration(hours: 2)),
      trustSummary: const BorrowerTrustSummary(
        averageRating: 3.5,
        ratingCount: 2,
      ),
    );
    final pendingHighRating = ListingApplicantScheduleItem(
      requestId: 3,
      listingId: 11,
      requesterId: 12,
      requesterName: 'Top Rated Applicant',
      requesterAvatarPath: null,
      requestType: 'borrow',
      requestStatus: 'pending',
      transactionStatus: null,
      paymentStatus: null,
      startDate: today.add(const Duration(days: 10)),
      endDate: today.add(const Duration(days: 10)), // 1d
      submittedAt: today.subtract(const Duration(hours: 1)),
      trustSummary: const BorrowerTrustSummary(
        averageRating: 5.0,
        ratingCount: 5,
      ),
    );

    // Blocked day 2 -> open slots start at day 3.
    final proposals = computeAutoAssignSchedule(
      items: [approvedItem, pendingLowRating, pendingHighRating],
      blockedRanges: [
        (
          start: today.add(const Duration(days: 2)),
          end: today.add(const Duration(days: 2)),
        ),
      ],
      startFrom: today,
      gapDays: 1,
      priority: AutoAssignPriority.highestRated,
    );

    expect(proposals, hasLength(2));
    // Highest-rated gets day 3 (1d), then 1-day buffer (day 4), so second gets day 5..6 (2d).
    expect(proposals[0].item.requestId, 3);
    expect(proposals[0].proposedStart, today.add(const Duration(days: 3)));
    expect(proposals[0].proposedEnd, today.add(const Duration(days: 3)));
    expect(proposals[1].item.requestId, 2);
    expect(proposals[1].proposedStart, today.add(const Duration(days: 5)));
    expect(proposals[1].proposedEnd, today.add(const Duration(days: 6)));
  });

  testWidgets(
    'ListingScheduleCalendarScreen Auto-assign pop-up previews and applies schedule via RPC',
    (tester) async {
      final today = DateUtils.dateOnly(DateTime.now());
      String iso(DateTime d) =>
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

      final rescheduledCalls = <Map<String, dynamic>>[];
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            switch (request.url.path) {
              case '/rest/v1/rpc/owner_listing_applicants_and_schedule':
                return _jsonResponse(request, [
                  {
                    'request_id': 601,
                    'listing_id': 11,
                    'requester_id': 7,
                    'requester_name': 'Carlo Reyes',
                    'requester_avatar_path': null,
                    'request_type': 'borrow',
                    'request_status': 'pending',
                    'transaction_status': null,
                    'payment_status': null,
                    'requested_start_date': iso(
                      today.add(const Duration(days: 8)),
                    ),
                    'requested_end_date': iso(
                      today.add(const Duration(days: 9)),
                    ),
                    'submitted_at': today.toIso8601String(),
                    'borrower_avg_rating': null,
                    'borrower_rating_count': 0,
                    'completed_returns_count': 0,
                  },
                ]);
              case '/rest/v1/equipment_availability':
                return _jsonResponse(request, [
                  {
                    'availability_id': 1,
                    'blocked_start_date': iso(today),
                    'blocked_end_date': iso(today),
                  },
                ]);
              case '/rest/v1/rpc/owner_reschedule_booking':
                rescheduledCalls.add(
                  jsonDecode(request.body) as Map<String, dynamic>,
                );
                return _jsonResponse(request, null);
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
            listingId: 11,
            listingName: 'Cordless Drill',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Auto-assign'), findsOneWidget);
      await tester.tap(find.text('Auto-assign'));
      await tester.pumpAndSettle();

      expect(find.text('Auto-assign dates'), findsOneWidget);
      expect(find.text('First-come'), findsOneWidget);
      expect(find.text('Highest rated'), findsOneWidget);
      expect(find.text('1-day buffer'), findsOneWidget);
      expect(find.text('Apply (1)'), findsOneWidget);

      await tester.tap(find.text('Apply (1)'));
      await tester.pumpAndSettle();

      expect(rescheduledCalls, hasLength(1));
      expect(rescheduledCalls.first['target_request_id'], 601);
      // Today is blocked, so earliest 2-day window is tomorrow..day+2.
      expect(
        rescheduledCalls.first['new_start_date'],
        iso(today.add(const Duration(days: 1))),
      );
      expect(
        rescheduledCalls.first['new_end_date'],
        iso(today.add(const Duration(days: 2))),
      );
    },
  );
}
