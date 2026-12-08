import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/resident_date_offer.dart';
import 'package:hulam/resident_handover_pass.dart';
import 'package:hulam/resident_notifications.dart';
import 'package:hulam/resident_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

http.Response _json(http.Request request, Object? body, {int status = 200}) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
      request: request,
    );

Map<String, dynamic> _offerRow({String status = 'open'}) => {
  'offer_id': 7,
  'listing_name': 'Offer Drill',
  'offer_status': status,
  'new_start': '2026-12-08',
  'new_end': '2026-12-10',
  'old_start': '2026-12-13',
  'old_end': '2026-12-15',
  'expires_at': '2026-12-08T09:30:00Z',
};

Future<SupabaseClient> _client(
  WidgetTester tester,
  Future<http.Response> Function(http.Request request) handler,
) async {
  final client = (await tester.runAsync(
    () async => SupabaseClient(
      'https://hulam.example.invalid',
      'sb_publishable_test',
      httpClient: MockClient(handler),
    ),
  ))!;
  addTearDown(() => tester.runAsync(client.dispose));
  return client;
}

/// Opens the sheet from a button and records what it returned.
Future<List<bool?>> _pumpSheetHost(
  WidgetTester tester,
  SupabaseClient client,
) async {
  final results = <bool?>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              results.add(
                await showDateOfferSheet(context, client: client, offerId: 7),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return results;
}

void main() {
  test('expired request maps to a closed Expired booking', () {
    final pass = HandoverPassData.fromRow({
      'request_id': 5,
      'request_type': 'borrow',
      'request_status': 'expired',
      'requested_start_date': '2026-12-01',
      'requested_end_date': '2026-12-02',
      'equipment_transactions': <Map<String, dynamic>>[],
    }, isOwner: false);

    expect(pass.statusLabel, 'Expired');
    expect(pass.isExpired, isTrue);
    expect(pass.isHistory, isTrue);
    expect(pass.turnBannerTitle, 'Closed · Request expired');
    expect(pass.activeStepHeading, 'Request expired');
    expect(pass.nextActionHint, 'View booking summary');
    expect(pass.statusTone, HulamTone.neutral);
  });

  test('offer and expiry notifications get their own action labels', () {
    ResidentNotificationItem item(String actionType) =>
        ResidentNotificationItem.fromRow({
          'notification_id': 1,
          'category': actionType == 'respond_date_offer'
              ? 'schedule'
              : 'booking_request',
          'title': 'T',
          'body': 'B',
          'action_type': actionType,
          'action_payload': {'offer_id': 7, 'listing_id': 3},
        })!;

    expect(item('respond_date_offer').primaryActionLabel, 'Review offer');
    expect(item('request_new_dates').primaryActionLabel, 'Pick new dates');
    expect(item('respond_date_offer').offerId, 7);
  });

  testWidgets('open offer shows both date ranges and Accept/Decline', (
    tester,
  ) async {
    final client = await _client(tester, (request) async {
      if (request.url.path == '/rest/v1/rpc/get_my_date_offer') {
        return _json(request, [_offerRow()]);
      }
      return _json(request, null);
    });
    await _pumpSheetHost(tester, client);

    expect(find.text('Offer Drill is available early'), findsOneWidget);
    expect(find.text('Dec 13–15'), findsOneWidget);
    expect(find.text('Dec 8–10'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Accept'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Decline'), findsOneWidget);
  });

  testWidgets('Accept calls the RPC and closes the sheet with true', (
    tester,
  ) async {
    final calls = <String>[];
    final client = await _client(tester, (request) async {
      calls.add(request.url.path);
      if (request.url.path == '/rest/v1/rpc/get_my_date_offer') {
        return _json(request, [_offerRow()]);
      }
      if (request.url.path == '/rest/v1/rpc/accept_date_offer') {
        expect(jsonDecode(request.body), {'p_offer_id': 7});
        return _json(request, null);
      }
      return _json(request, null);
    });
    final results = await _pumpSheetHost(tester, client);

    await tester.tap(find.widgetWithText(FilledButton, 'Accept'));
    await tester.pumpAndSettle();

    expect(calls, contains('/rest/v1/rpc/accept_date_offer'));
    expect(results, [true]);
    expect(find.text('Offer Drill is available early'), findsNothing);
  });

  testWidgets('Accept error shows the message and keeps the buttons', (
    tester,
  ) async {
    final client = await _client(tester, (request) async {
      if (request.url.path == '/rest/v1/rpc/get_my_date_offer') {
        return _json(request, [_offerRow()]);
      }
      if (request.url.path == '/rest/v1/rpc/accept_date_offer') {
        return _json(request, {
          'code': '22023',
          'message': 'This offer has expired',
        }, status: 400);
      }
      return _json(request, null);
    });
    final results = await _pumpSheetHost(tester, client);

    await tester.tap(find.widgetWithText(FilledButton, 'Accept'));
    await tester.pumpAndSettle();

    expect(results, isEmpty);
    expect(find.text('This offer has expired'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Accept'), findsOneWidget);
  });

  testWidgets('Decline calls the RPC and closes the sheet with false', (
    tester,
  ) async {
    final calls = <String>[];
    final client = await _client(tester, (request) async {
      calls.add(request.url.path);
      if (request.url.path == '/rest/v1/rpc/get_my_date_offer') {
        return _json(request, [_offerRow()]);
      }
      return _json(request, null);
    });
    final results = await _pumpSheetHost(tester, client);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Decline'));
    await tester.pumpAndSettle();

    expect(calls, contains('/rest/v1/rpc/decline_date_offer'));
    expect(results, [false]);
  });

  testWidgets('offer capped at midnight says "midnight tonight"', (
    tester,
  ) async {
    final client = await _client(tester, (request) async {
      if (request.url.path == '/rest/v1/rpc/get_my_date_offer') {
        return _json(request, [
          {
            ..._offerRow(),
            'expires_at': DateTime(2026, 12, 9).toUtc().toIso8601String(),
          },
        ]);
      }
      return _json(request, null);
    });
    await _pumpSheetHost(tester, client);

    expect(find.textContaining('Reply by midnight tonight.'), findsOneWidget);
    expect(find.textContaining('12:00 AM'), findsNothing);
  });

  testWidgets('closed offer says so and has no buttons', (tester) async {
    final client = await _client(tester, (request) async {
      if (request.url.path == '/rest/v1/rpc/get_my_date_offer') {
        return _json(request, [_offerRow(status: 'expired')]);
      }
      return _json(request, null);
    });
    await _pumpSheetHost(tester, client);

    expect(find.text('This offer is closed'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Accept'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'Decline'), findsNothing);
  });
}
