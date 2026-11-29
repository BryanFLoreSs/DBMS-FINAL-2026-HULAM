import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/resident_dashboard.dart';
import 'package:hulam/resident_handover_pass.dart';
import 'package:hulam/resident_theme.dart';
import 'package:hulam/resident_verification.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

http.Response _json(http.Request request, Object body, [int status = 200]) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
      request: request,
    );

void main() {
  test(
    'HandoverPassData computes 5% (min PHP 10) service fee and PayMongo gate',
    () {
      final smallRental = HandoverPassData.fromRow({
        'request_id': 1,
        'request_type': 'rent',
        'request_status': 'approved',
        'requested_start_date': '2030-05-01',
        'requested_end_date': '2030-05-01',
        'equipment_listings': {'item_name': 'Step Ladder'},
        'equipment_transactions': [
          {
            'transaction_status': 'awaiting_release',
            'return_due_at': '2030-05-01T15:59:00Z',
            'agreed_rental_fee': 100,
            'payment_status': 'unpaid',
          },
        ],
      }, isOwner: false);

      expect(smallRental.computedServiceFee, 10);
      expect(smallRental.totalPayable, 110);
      expect(smallRental.canPayViaPaymongo, isTrue);

      final largerRental = HandoverPassData.fromRow({
        'request_id': 2,
        'request_type': 'rent',
        'request_status': 'approved',
        'requested_start_date': '2030-05-01',
        'requested_end_date': '2030-05-03',
        'equipment_listings': {'item_name': 'Pressure Washer'},
        'equipment_transactions': [
          {
            'transaction_status': 'awaiting_release',
            'return_due_at': '2030-05-03T15:59:00Z',
            'agreed_rental_fee': 300,
            'service_fee': 15,
            'payment_status': 'paid',
          },
        ],
      }, isOwner: false);

      expect(largerRental.computedServiceFee, 15);
      expect(largerRental.totalPayable, 315);
      expect(largerRental.canPayViaPaymongo, isFalse);

      final freeBorrow = HandoverPassData.fromRow({
        'request_id': 3,
        'request_type': 'borrow',
        'request_status': 'approved',
        'requested_start_date': '2030-05-01',
        'requested_end_date': '2030-05-01',
        'equipment_listings': {'item_name': 'Hammer'},
        'equipment_transactions': [
          {
            'transaction_status': 'awaiting_release',
            'return_due_at': '2030-05-01T15:59:00Z',
            'agreed_rental_fee': null,
            'payment_status': 'waived',
          },
        ],
      }, isOwner: false);

      expect(freeBorrow.computedServiceFee, 0);
      expect(freeBorrow.canPayViaPaymongo, isFalse);
    },
  );

  testWidgets(
    'ResidentDashboardSummary shows Not verified badge, active split, and PayMongo due count',
    (tester) async {
      final rental = HandoverPassData.fromRow({
        'request_id': 10,
        'request_type': 'rent',
        'request_status': 'approved',
        'requested_start_date': '2030-05-01',
        'requested_end_date': '2030-05-02',
        'equipment_listings': {'item_name': 'Grass Cutter'},
        'equipment_transactions': [
          {
            'transaction_status': 'awaiting_release',
            'return_due_at': '2030-05-02T15:59:00Z',
            'agreed_rental_fee': 200,
            'service_fee': 10,
            'payment_status': 'unpaid',
          },
        ],
      }, isOwner: false);

      var tappedVerify = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: Scaffold(
            body: ResidentDashboardSummary(
              items: [rental],
              isOwner: false,
              isVerified: false,
              hasIdDocument: false,
              onVerifyId: () => tappedVerify = true,
            ),
          ),
        ),
      );

      expect(find.text('Borrow & rental dashboard'), findsOneWidget);
      expect(find.text('Not verified'), findsOneWidget);
      expect(find.text('1 rent · 0 borrow'), findsOneWidget);
      expect(find.text('Tap a pass to pay'), findsOneWidget);

      await tester.tap(find.text('Upload ID'));
      await tester.pump();
      expect(tappedVerify, isTrue);
    },
  );

  testWidgets(
    'ResidentDashboardSummary stacks metrics and ID upload prompt cleanly at 1.6x text scale',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final rental = HandoverPassData.fromRow({
        'request_id': 11,
        'request_type': 'rent',
        'request_status': 'approved',
        'requested_start_date': '2030-05-01',
        'requested_end_date': '2030-05-02',
        'equipment_listings': {'item_name': 'Grass Cutter'},
        'equipment_transactions': [
          {
            'transaction_status': 'awaiting_release',
            'return_due_at': '2030-05-02T15:59:00Z',
            'agreed_rental_fee': 200,
            'service_fee': 10,
            'payment_status': 'unpaid',
          },
        ],
      }, isOwner: false);

      var tappedVerify = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: ResidentDashboardSummary(
                items: [rental],
                isOwner: false,
                isVerified: false,
                hasIdDocument: false,
                onVerifyId: () => tappedVerify = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Not verified'), findsOneWidget);
      expect(find.text('1 rent · 0 borrow'), findsOneWidget);
      expect(find.text('Tap a pass to pay'), findsOneWidget);

      await tester.tap(find.text('Upload ID'));
      await tester.pump();
      expect(tappedVerify, isTrue);
    },
  );

  testWidgets(
    'ResidentVerificationGate enters app with non-blocking Not verified banner for unverified resident',
    (tester) async {
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path.endsWith('/user_accounts')) {
              return _json(request, {
                'user_id': 55,
                'full_name': 'New Neighbor',
                'account_role': 'resident',
                'account_status': 'active',
                'verification_status': 'pending',
                'id_document_path': null,
                'verification_notes': null,
              });
            }
            return _json(request, []);
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: ResidentVerificationGate(
            client: client,
            userId: 'user-55',
            signingOut: false,
            onSignOut: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Resident enters main Explore navigation while seeing Not verified banner.
      expect(find.text('Explore'), findsOneWidget);
      expect(find.text('Not verified'), findsOneWidget);
      expect(find.text('Upload ID'), findsOneWidget);
    },
  );

  testWidgets(
    'ResidentVerificationGate routes active System Admin directly to MobileAdminScreen',
    (tester) async {
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path.endsWith('/user_accounts')) {
              return _json(request, {
                'user_id': 1,
                'full_name': 'Bryan Admin',
                'account_role': 'administrator',
                'account_status': 'active',
                'verification_status': 'verified',
              });
            }
            return _json(request, []);
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: ResidentVerificationGate(
            client: client,
            userId: 'admin-1',
            signingOut: false,
            onSignOut: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('HULAM Admin'), findsOneWidget);
      expect(find.text('Bryan Admin · System Admin'), findsOneWidget);
      expect(find.text('Accounts'), findsOneWidget);
    },
  );

  testWidgets(
    'ResidentVerificationGate shows retryable error when account lookup fails',
    (tester) async {
      var attempts = 0;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path.endsWith('/user_accounts')) {
              attempts++;
              if (attempts == 1) {
                return _json(request, {'message': 'Temporary outage'}, 500);
              }
              return _json(request, {
                'user_id': 1,
                'full_name': 'Bryan Admin',
                'account_role': 'administrator',
                'account_status': 'active',
                'verification_status': 'verified',
              });
            }
            return _json(request, []);
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: ResidentVerificationGate(
            client: client,
            userId: 'admin-1',
            signingOut: false,
            onSignOut: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Connection needed'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('HULAM Admin'), findsOneWidget);
      expect(attempts, 2);
    },
  );

  testWidgets(
    'BarangayIdUploadScreen shows rejection reason, validates 5MB limit, uploads ID, and handles 1.8x text scale',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final rpcCalls = <String>[];
      var uploadedToStorage = false;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path.contains('/storage/v1/object/resident-ids/')) {
              uploadedToStorage = true;
              return _json(request, {'Key': 'resident-ids/u1/id.jpg'});
            }
            if (request.url.path.endsWith('/rpc/submit_resident_id_document')) {
              rpcCalls.add(request.body);
              return _json(request, {});
            }
            return _json(request, {});
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      var pickAttempt = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
          home: BarangayIdUploadScreen(
            client: client,
            userId: 'u1',
            verificationStatus: 'rejected',
            hasIdDocument: true,
            verificationNotes: 'Photo is blurry. Retake in bright lighting.',
            onPickImage: (_) async {
              pickAttempt++;
              if (pickAttempt == 1) {
                return XFile.fromData(
                  Uint8List(5 * 1024 * 1024 + 1),
                  name: 'too_big.jpg',
                );
              }
              return XFile.fromData(
                Uint8List.fromList([1, 2, 3, 4]),
                name: 'valid_id.jpg',
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Not verified · Rejected'), findsOneWidget);
      expect(
        find.text('Reason: Photo is blurry. Retake in bright lighting.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      // Oversized file shows inline error banner without uploading.
      final retakeButton = find.text('Retake Barangay ID photo');
      await tester.ensureVisible(retakeButton);
      await tester.tap(retakeButton);
      await tester.pumpAndSettle();
      expect(
        find.text('Choose a Barangay ID photo smaller than 5 MB.'),
        findsOneWidget,
      );
      expect(uploadedToStorage, isFalse);

      // Valid file uploads to resident-ids and calls submit_resident_id_document.
      await tester.ensureVisible(retakeButton);
      await tester.tap(retakeButton);
      await tester.pumpAndSettle();
      expect(uploadedToStorage, isTrue);
      expect(rpcCalls, hasLength(1));
      expect(
        find.text(
          'Barangay ID uploaded. An administrator will verify your residency shortly.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
