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
}
