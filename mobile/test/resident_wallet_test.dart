import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hulam/resident_theme.dart';
import 'package:hulam/resident_wallet.dart';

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
}
