import 'package:flutter_test/flutter_test.dart';
import 'package:hulam/resident_achievements.dart';

void main() {
  test('XP bar shows progress within the current level and stays clamped', () {
    // Verified + borrowed + listed (250 quest XP) + 3 listings (60 bonus).
    final progress = NeighborProgress.compute(
      isVerified: true,
      listingsCount: 3,
      requestsCount: 9,
      completedCount: 0,
    );

    expect(progress.xp, 310);
    expect(progress.level, 2);
    expect(progress.levelFloorXp, 150);
    expect(progress.nextLevelXp, 350);
    expect(progress.xpToNextLevel, 40);
    // (310 - 150) / (350 - 150) = 0.8, not the lifetime ratio 310 / 350.
    expect(progress.progress, closeTo(0.8, 0.0001));

    final maxed = NeighborProgress.compute(
      isVerified: true,
      listingsCount: 20,
      requestsCount: 20,
      completedCount: 20,
    );
    expect(maxed.progress, 1.0);
    expect(maxed.xpToNextLevel, 0);
  });

  test(
    'tier discount scales per level and spending trust points keeps level',
    () {
      final lvl1 = NeighborProgress.compute(
        isVerified: true,
        listingsCount: 0,
        requestsCount: 0,
        completedCount: 0,
      );
      expect(lvl1.level, 1);
      expect(lvl1.discountPercent, 0);
      expect(lvl1.trustPoints, 5);
      expect(lvl1.canPublishPaidRentals, isFalse);

      final rebalancedFallback = NeighborProgress.compute(
        isVerified: true,
        listingsCount: 3,
        requestsCount: 9,
        completedCount: 0,
      );
      expect(rebalancedFallback.xp, 310);
      expect(rebalancedFallback.trustPoints, 26);

      final lvl2 = NeighborProgress.compute(
        isVerified: true,
        listingsCount: 0,
        requestsCount: 1,
        completedCount: 0,
        persistedXp: 150,
        trustPoints: 40,
      );
      expect(lvl2.level, 2);
      expect(lvl2.discountPercent, 5);
      expect(lvl2.trustPoints, 40);
      expect(lvl2.canPublishPaidRentals, isTrue);

      final lvl3 = NeighborProgress.compute(
        isVerified: true,
        listingsCount: 0,
        requestsCount: 1,
        completedCount: 0,
        persistedXp: 350,
        trustPoints: 0,
      );
      expect(lvl3.level, 3);
      expect(lvl3.discountPercent, 10);

      final lvl4 = NeighborProgress.compute(
        isVerified: true,
        listingsCount: 0,
        requestsCount: 1,
        completedCount: 0,
        persistedXp: 500,
        trustPoints: 25,
      );
      expect(lvl4.level, 4);
      expect(lvl4.discountPercent, 15);
    },
  );
}
