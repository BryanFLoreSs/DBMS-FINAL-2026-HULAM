import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/resident_theme.dart';
import 'package:hulam/resident_wallet.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets(
    'HulamWalletCard renders balance, trust points, and tier discount',
    (tester) async {
      const summary = ResidentWalletSummary(
        userId: 1,
        xp: 210,
        trustPoints: 120,
        balancePhp: 250,
        level: 2,
        levelTitle: 'Active Sharer',
        discountPercent: 5,
        floorXp: 150,
        nextLevelXp: 350,
        canPublishPaidRentals: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: HulamWalletCard(summary: summary),
            ),
          ),
        ),
      );

      expect(find.text('₱250'), findsOneWidget);
      expect(find.text('120 pts'), findsOneWidget);
      expect(find.text('Level 2 · 5% off'), findsOneWidget);
      expect(find.textContaining('non-refundable deposit'), findsOneWidget);
    },
  );

  testWidgets(
    'HulamWalletCard scales at 1.6x on narrow 360px screen and shows Level 1 onboarding prompt',
    (tester) async {
      const level1Summary = ResidentWalletSummary(
        userId: 2,
        xp: 50,
        trustPoints: 50,
        balancePhp: 0,
        level: 1,
        levelTitle: 'New Neighbor',
        discountPercent: 0,
        floorXp: 0,
        nextLevelXp: 150,
        canPublishPaidRentals: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
            child: Scaffold(
              body: SizedBox(
                width: 360,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: HulamWalletCard(summary: level1Summary),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Earn 100 more EXP to reach Level 2'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'showResidentWalletHistorySheet displays wallet and Trust Points ledger entries',
    (tester) async {
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            if (request.url.path == '/rest/v1/rpc/get_my_wallet_activity') {
              return http.Response(
                jsonEncode([
                  {
                    'kind': 'wallet',
                    'amount_label': '+₱190.00',
                    'description': 'Rental earning for Pressure Washer (#88)',
                    'created_at': '2026-12-08T10:00:00Z',
                    'request_id': 88,
                  },
                  {
                    'kind': 'points',
                    'amount_label': '-95 pts',
                    'description':
                        'Non-refundable deposit paid with Trust Points',
                    'created_at': '2026-12-08T09:00:00Z',
                    'request_id': 88,
                  },
                ]),
                200,
                headers: {'content-type': 'application/json'},
                request: request,
              );
            }
            throw StateError('Unexpected path: ${request.url.path}');
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      const summary = ResidentWalletSummary(
        userId: 1,
        xp: 210,
        trustPoints: 120,
        balancePhp: 190,
        level: 2,
        levelTitle: 'Active Sharer',
        discountPercent: 5,
        floorXp: 150,
        nextLevelXp: 350,
        canPublishPaidRentals: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => HulamWalletCard(
                summary: summary,
                onViewHistory: () =>
                    showResidentWalletHistorySheet(context, client, summary),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('View balance & points history'));
      await tester.pumpAndSettle();

      expect(find.text('Balance & Trust Points History'), findsOneWidget);
      expect(
        find.text('Rental earning for Pressure Washer (#88)'),
        findsOneWidget,
      );
      expect(find.text('+₱190.00'), findsOneWidget);
      expect(
        find.text('Non-refundable deposit paid with Trust Points'),
        findsOneWidget,
      );
      expect(find.text('-95 pts'), findsOneWidget);
    },
  );
}
