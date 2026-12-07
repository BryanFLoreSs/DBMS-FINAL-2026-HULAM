import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/listing_photos.dart';
import 'package:hulam/pickup_map.dart';
import 'package:hulam/resident_borrowing.dart';
import 'package:hulam/resident_handover_pass.dart';
import 'package:hulam/resident_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<SupabaseClient> _mockClient(WidgetTester tester) async =>
    (await tester.runAsync(
      () async => SupabaseClient(
        'https://example.supabase.co',
        'public-anon-key',
        httpClient: MockClient((request) async => http.Response('[]', 200)),
      ),
    ))!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'compressListingPhotoBytes validates size limit and formats bytes',
    () async {
      final small = Uint8List.fromList(List<int>.filled(2048, 42));
      final compressed = await compressListingPhotoBytes(small);
      expect(compressed.bytes.length, lessThanOrEqualTo(kMaxListingPhotoBytes));
      expect(compressed.formattedSize, '2 KB');

      final oversized = Uint8List(kMaxListingPhotoBytes + 1);
      expect(
        () => compressListingPhotoBytes(oversized),
        throwsA(isA<Exception>()),
      );
    },
  );

  test('PickupCoordinates.fromRow parses valid coordinates and rejects incomplete pairs', () {
    final coords = PickupCoordinates.fromRow({
      'pickup_lat': 10.6765,
      'pickup_lng': 122.9509,
    });
    expect(coords, isNotNull);
    expect(coords!.lat, 10.6765);
    expect(coords.lng, 122.9509);
    expect(coords.formatted, '10.67650, 122.95090');

    expect(PickupCoordinates.fromRow({'pickup_lat': 10.6765}), isNull);
    expect(PickupCoordinates.fromRow({'pickup_lng': 122.9509}), isNull);
    expect(PickupCoordinates.fromRow({}), isNull);
  });

  test('parseNextOsrmStep extracts upcoming turn instruction and distance', () {
    final step = parseNextOsrmStep({
      'legs': [
        {
          'steps': [
            {
              'distance': 120.5,
              'name': 'Burgos Street',
              'maneuver': {'type': 'depart'},
            },
            {
              'distance': 85.0,
              'name': 'San Juan Street',
              'maneuver': {'type': 'turn', 'modifier': 'right'},
            },
          ],
        },
      ],
    });
    expect(step, isNotNull);
    expect(step!.instruction, 'Turn right onto San Juan Street');
    expect(step.distanceMeters, 120.5);
    expect(step.icon, Icons.turn_right_rounded);
  });

  test(
    'saveUsualPickupPin and loadUsualPickupPin persist usual spot',
    () async {
      SharedPreferences.setMockInitialValues({});
      expect(await loadUsualPickupPin(), isNull);

      await saveUsualPickupPin(
        const PickupCoordinates(lat: 10.6742, lng: 122.9482),
        label: 'San Juan Street, Bacolod',
      );
      final loaded = await loadUsualPickupPin();
      expect(loaded, isNotNull);
      expect(loaded!.coordinates.lat, 10.6742);
      expect(loaded.coordinates.lng, 122.9482);
      expect(loaded.suggestedAddress, 'San Juan Street, Bacolod');
    },
  );

  testWidgets('CreateBorrowListing requires a photo and shows map pin picker', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final client = await _mockClient(tester);
    addTearDown(() => tester.runAsync(client.dispose));

    await tester.pumpWidget(
      MaterialApp(
        theme: residentTheme(),
        home: CreateBorrowListing(client: client),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Item photos * (0/4)'), findsOneWidget);
    expect(find.text('Take photo'), findsOneWidget);
    expect(find.text('Gallery'), findsOneWidget);
    expect(find.text('Pin pickup on map'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Equipment name'),
      'Extension Ladder',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Description'),
      'Clean 8ft aluminum ladder',
    );
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create listing'));
    await tester.pumpAndSettle();

    expect(
      find.text('Add at least one photo of your equipment before listing.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'Borrower Handover Pass gates live GPS directions to approved bookings',
    (tester) async {
      final client = await _mockClient(tester);
      addTearDown(() => tester.runAsync(client.dispose));

      final pendingPass = HandoverPassData.fromRow({
        'request_id': 41,
        'listing_id': 9,
        'request_type': 'borrow',
        'request_status': 'pending',
        'requested_start_date': '2026-12-06',
        'requested_end_date': '2026-12-07',
        'equipment_listings': {
          'item_name': 'Folding Table',
          'pickup_location': 'Purok 3, Barangay 10',
          'pickup_lat': 10.6765,
          'pickup_lng': 122.9509,
        },
      }, isOwner: false);

      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: ResidentHandoverPassScreen(
            client: client,
            initialData: pendingPass,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Show directions to pickup (Live GPS)'), findsNothing);

      final approvedPass = HandoverPassData.fromRow({
        'request_id': 42,
        'listing_id': 9,
        'request_type': 'borrow',
        'request_status': 'approved',
        'requested_start_date': '2026-12-06',
        'requested_end_date': '2026-12-07',
        'equipment_transactions': {
          'transaction_status': 'awaiting_release',
          'deposit_confirmed_at': '2026-12-06T08:00:00Z',
          'deposit_amount': 100,
          'payment_status': 'paid',
        },
        'equipment_listings': {
          'item_name': 'Folding Table',
          'pickup_location': 'Purok 3, Barangay 10',
          'pickup_lat': 10.6765,
          'pickup_lng': 122.9509,
        },
      }, isOwner: false);

      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: ResidentHandoverPassScreen(
            key: const ValueKey('approved'),
            client: client,
            initialData: approvedPass,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Show directions to pickup (Live GPS)'), findsOneWidget);
    },
  );
}
