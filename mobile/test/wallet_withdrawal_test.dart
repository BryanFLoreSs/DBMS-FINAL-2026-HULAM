import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/resident_theme.dart';
import 'package:hulam/wallet_withdrawal.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

http.Response _json(Object body, http.Request request, {int status = 200}) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
      request: request,
    );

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

Future<void> _openSheet(
  WidgetTester tester,
  SupabaseClient client,
  num balance,
  List<bool> results,
) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: residentTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => results.add(
              await showWalletWithdrawSheet(
                context,
                client,
                balancePhp: balance,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  test('normalizePhMobile accepts local and +63 formats', () {
    expect(normalizePhMobile('0917 123 4567'), '09171234567');
    expect(normalizePhMobile('+63 917-123-4567'), '09171234567');
    expect(normalizePhMobile('639171234567'), '09171234567');
    expect(normalizePhMobile('12345'), isNull);
    expect(normalizePhMobile('0817123456'), isNull);
  });

  testWidgets('validates then submits a GCash withdrawal', (tester) async {
    Map<String, dynamic>? submitted;
    final client = await _client(tester, (request) async {
      switch (request.url.path) {
        case '/rest/v1/rpc/get_my_wallet_withdrawals':
          return _json(const [], request);
        case '/rest/v1/rpc/request_my_wallet_withdrawal':
          submitted = jsonDecode(request.body) as Map<String, dynamic>;
          return _json(1, request);
      }
      throw StateError('Unexpected path: ${request.url.path}');
    });
    final results = <bool>[];
    await _openSheet(tester, client, 500, results);

    expect(find.text('Withdraw balance'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '600');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Account name'),
      'Juan Dela Cruz',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Mobile number'),
      '+63 917 123 4567',
    );
    await tester.tap(find.text('Request withdrawal'));
    await tester.pumpAndSettle();
    expect(find.text('More than your balance'), findsOneWidget);
    expect(submitted, isNull);

    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '250');
    await tester.tap(find.text('Request withdrawal'));
    await tester.pumpAndSettle();

    expect(submitted, {
      'p_amount': 250,
      'p_payout_method': 'gcash',
      'p_account_name': 'Juan Dela Cruz',
      'p_account_number': '09171234567',
    });
    expect(results, [true]);
    expect(find.text('Withdraw balance'), findsNothing);
  });

  testWidgets('shows server error message when request is refused', (
    tester,
  ) async {
    final client = await _client(tester, (request) async {
      switch (request.url.path) {
        case '/rest/v1/rpc/get_my_wallet_withdrawals':
          return _json(const [], request);
        case '/rest/v1/rpc/request_my_wallet_withdrawal':
          return _json(
            {
              'code': '22023',
              'message': 'Amount is more than your On-App Balance',
            },
            request,
            status: 400,
          );
      }
      throw StateError('Unexpected path: ${request.url.path}');
    });
    final results = <bool>[];
    await _openSheet(tester, client, 300, results);

    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '300');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Account name'),
      'Juan',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Mobile number'),
      '09171234567',
    );
    await tester.tap(find.text('Request withdrawal'));
    await tester.pumpAndSettle();

    expect(
      find.text('Amount is more than your On-App Balance'),
      findsOneWidget,
    );
    expect(results, isEmpty);
  });

  testWidgets('pending withdrawal can be cancelled', (tester) async {
    var cancelled = false;
    final client = await _client(tester, (request) async {
      switch (request.url.path) {
        case '/rest/v1/rpc/get_my_wallet_withdrawals':
          return _json([
            {
              'withdrawal_id': 7,
              'amount_php': 200,
              'payout_method': 'maya',
              'account_name': 'Juan',
              'account_number_last4': '4567',
              'status': 'pending',
              'requested_at': '2026-12-09T08:00:00Z',
            },
            {
              'withdrawal_id': 6,
              'amount_php': 150,
              'payout_method': 'gcash',
              'account_name': 'Juan',
              'account_number_last4': '4567',
              'status': 'paid',
              'payout_reference': 'GC-0001',
              'requested_at': '2026-12-01T08:00:00Z',
            },
          ], request);
        case '/rest/v1/rpc/cancel_my_wallet_withdrawal':
          cancelled = true;
          return http.Response('', 204, request: request);
      }
      throw StateError('Unexpected path: ${request.url.path}');
    });
    final results = <bool>[];
    await _openSheet(tester, client, 0, results);

    expect(find.textContaining('is being processed'), findsOneWidget);
    expect(find.text('Request withdrawal'), findsNothing);
    expect(find.text('Ref: GC-0001'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel withdrawal'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel withdrawal'));
    await tester.pumpAndSettle();

    expect(cancelled, isTrue);
    expect(results, [true]);
  });

  testWidgets('balance below minimum explains instead of showing form', (
    tester,
  ) async {
    final client = await _client(tester, (request) async {
      if (request.url.path == '/rest/v1/rpc/get_my_wallet_withdrawals') {
        return _json(const [], request);
      }
      throw StateError('Unexpected path: ${request.url.path}');
    });
    await _openSheet(tester, client, 40, <bool>[]);

    expect(find.textContaining('You need at least'), findsOneWidget);
    expect(find.text('Request withdrawal'), findsNothing);
  });
}
