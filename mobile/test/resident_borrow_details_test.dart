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
}
