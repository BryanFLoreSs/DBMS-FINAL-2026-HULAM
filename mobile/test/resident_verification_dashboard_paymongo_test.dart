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
      expect(smallRental.totalPayable, 210);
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
            'deposit_amount': 100,
            'service_fee': 15,
            'payment_status': 'paid',
          },
        ],
      }, isOwner: false);

      expect(largerRental.computedServiceFee, 15);
      expect(largerRental.totalPayable, 415);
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
            'deposit_amount': 100,
            'payment_status': 'unpaid',
          },
        ],
      }, isOwner: false);

      expect(freeBorrow.computedServiceFee, 0);
      expect(freeBorrow.totalPayable, 100);
      expect(freeBorrow.canPayViaPaymongo, isTrue);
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
    'ResidentDashboardSummary keeps 48dp Upload ID target on 320px at 1.6x, shows No rental dues, and triggers onTapOverdue',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final freeOverdueBorrow = HandoverPassData.fromRow({
        'request_id': 12,
        'request_type': 'borrow',
        'request_status': 'approved',
        'requested_start_date': '2026-11-01',
        'requested_end_date': '2026-11-02',
        'equipment_listings': {'item_name': 'Rake'},
        'equipment_transactions': [
          {
            'transaction_status': 'released',
            'return_due_at': '2020-01-01T15:59:00Z',
          },
        ],
      }, isOwner: false);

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
                items: [freeOverdueBorrow],
                isOwner: false,
                isVerified: false,
                hasIdDocument: false,
                onVerifyId: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No rental dues'), findsOneWidget);
      expect(
        tester.getSize(find.widgetWithText(TextButton, 'Upload ID')).height,
        greaterThanOrEqualTo(48),
      );

      var tappedOverdue = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: Scaffold(
            body: ResidentDashboardSummary(
              items: [freeOverdueBorrow],
              isOwner: false,
              isVerified: true,
              onTapOverdue: () => tappedOverdue = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('1 overdue'));
      await tester.pump();
      expect(tappedOverdue, isTrue);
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
    'BarangayIdUploadScreen uploads ID, calls submit_resident_id_document, and returns true on pop',
    (tester) async {
      final paths = <String>[];
      String? submittedDocPath;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            paths.add(request.url.path);
            if (request.url.path.startsWith(
              '/storage/v1/object/resident-ids/',
            )) {
              return _json(request, {'Key': 'resident-ids/user-55/id.jpg'});
            }
            if (request.url.path ==
                '/rest/v1/rpc/submit_resident_id_document') {
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              submittedDocPath = body['document_path'] as String?;
              return _json(request, {});
            }
            return _json(request, []);
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      bool? popResult;
      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    popResult = await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (_) => BarangayIdUploadScreen(
                          client: client,
                          userId: 'user-55',
                          verificationStatus: 'pending',
                          hasIdDocument: false,
                          pickImage: (_) async => XFile.fromData(
                            Uint8List.fromList([1, 2, 3, 4]),
                            name: 'id.jpg',
                          ),
                        ),
                      ),
                    );
                  },
                  child: const Text('Open verification'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open verification'));
      await tester.pumpAndSettle();

      expect(find.text('Not verified'), findsOneWidget);
      expect(find.text('Take Barangay ID photo'), findsOneWidget);

      await tester.tap(find.text('Take Barangay ID photo'));
      await tester.pumpAndSettle();

      expect(submittedDocPath, startsWith('user-55/barangay_id_'));
      expect(
        paths,
        contains(startsWith('/storage/v1/object/resident-ids/user-55/')),
      );
      expect(
        find.text(
          'Barangay ID uploaded. An administrator will verify your residency shortly.',
        ),
        findsOneWidget,
      );
      expect(find.text('Not verified · Pending review'), findsOneWidget);
      expect(find.text('Retake Barangay ID photo'), findsOneWidget);

      await tester.ensureVisible(find.text('Back to HULAM'));
      await tester.tap(find.text('Back to HULAM'));
      await tester.pumpAndSettle();

      expect(popResult, isTrue);
    },
  );

  testWidgets(
    'BarangayIdUploadScreen clears rejected state after re-upload and still returns true on pop',
    (tester) async {
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path.startsWith(
              '/storage/v1/object/resident-ids/',
            )) {
              return _json(request, {'Key': 'resident-ids/user-55/id.jpg'});
            }
            if (request.url.path ==
                '/rest/v1/rpc/submit_resident_id_document') {
              return _json(request, {});
            }
            return _json(request, []);
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      bool? popResult;
      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    popResult = await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (_) => BarangayIdUploadScreen(
                          client: client,
                          userId: 'user-55',
                          verificationStatus: 'rejected',
                          hasIdDocument: true,
                          verificationNotes: 'Blurry Barangay ID photo',
                          pickImage: (_) async => XFile.fromData(
                            Uint8List.fromList([5, 6, 7, 8]),
                            name: 'id_clear.jpg',
                          ),
                        ),
                      ),
                    );
                  },
                  child: const Text('Open verification'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open verification'));
      await tester.pumpAndSettle();

      expect(find.text('Not verified · Rejected'), findsOneWidget);
      expect(find.text('Reason: Blurry Barangay ID photo'), findsOneWidget);

      await tester.tap(find.text('Choose ID from gallery'));
      await tester.pumpAndSettle();

      expect(find.text('Not verified · Rejected'), findsNothing);
      expect(find.text('Reason: Blurry Barangay ID photo'), findsNothing);
      expect(find.text('Not verified · Pending review'), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      expect(popResult, isTrue);
    },
  );

  testWidgets(
    'BarangayIdUploadScreen rejects >5 MB files, handles upload failures, and scales at 1.6x text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      var attempts = 0;
      var returnOversized = true;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            attempts++;
            return _json(request, {'message': 'Storage unavailable'}, 500);
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      bool? popResult;
      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    popResult = await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (_) => BarangayIdUploadScreen(
                          client: client,
                          userId: 'user-55',
                          verificationStatus: 'pending',
                          hasIdDocument: false,
                          pickImage: (_) async => XFile.fromData(
                            Uint8List(
                              returnOversized ? 5 * 1024 * 1024 + 1 : 16,
                            ),
                            name: 'id.jpg',
                          ),
                        ),
                      ),
                    );
                  },
                  child: const Text('Open verification'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open verification'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Take Barangay ID photo'));
      await tester.tap(find.text('Take Barangay ID photo'));
      await tester.pumpAndSettle();

      expect(
        find.text('Choose a Barangay ID photo smaller than 5 MB.'),
        findsOneWidget,
      );
      expect(attempts, 0);

      returnOversized = false;
      await tester.ensureVisible(find.text('Take Barangay ID photo'));
      await tester.tap(find.text('Take Barangay ID photo'));
      await tester.pumpAndSettle();

      expect(attempts, 1);
      expect(
        find.text(
          'Could not upload your Barangay ID. Check your connection and try again.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      expect(popResult, isFalse);
    },
  );
}
