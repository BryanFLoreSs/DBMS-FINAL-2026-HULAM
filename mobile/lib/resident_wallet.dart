import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'hulam_formatters.dart';
import 'resident_achievements.dart';
import 'resident_theme.dart';
import 'hulam_skeleton.dart';

/// Persisted wallet, Trust Points, and level tier summary for the signed-in resident.
@immutable
class ResidentWalletSummary {
  const ResidentWalletSummary({
    required this.userId,
    required this.xp,
    required this.trustPoints,
    required this.balancePhp,
    required this.level,
    required this.levelTitle,
    required this.discountPercent,
    required this.floorXp,
    required this.nextLevelXp,
    required this.canPublishPaidRentals,
  });

  factory ResidentWalletSummary.fromRow(Map<String, dynamic> row) {
    final xp = (row['xp'] as num?)?.toInt() ?? 0;
    final tier = NeighborProgress.tierForXp(xp);
    final level = (row['level'] as num?)?.toInt() ?? tier.level;
    return ResidentWalletSummary(
      userId: (row['user_id'] as num?)?.toInt() ?? 0,
      xp: xp,
      trustPoints: (row['trust_points'] as num?)?.toInt() ?? 0,
      balancePhp: (row['balance_php'] as num?) ?? 0,
      level: level,
      levelTitle: (row['level_title'] as String?) ?? tier.levelTitle,
      discountPercent:
          (row['discount_percent'] as num?)?.toInt() ?? tier.discountPercent,
      floorXp: (row['floor_xp'] as num?)?.toInt() ?? tier.floorXp,
      nextLevelXp: (row['next_level_xp'] as num?)?.toInt() ?? tier.nextLevelXp,
      canPublishPaidRentals:
          (row['can_publish_paid_rentals'] as bool?) ?? (level >= 2),
    );
  }

  factory ResidentWalletSummary.fallbackFromProgress(
    NeighborProgress progress, {
    int userId = 0,
    num balancePhp = 0,
  }) {
    return ResidentWalletSummary(
      userId: userId,
      xp: progress.xp,
      trustPoints: progress.trustPoints,
      balancePhp: balancePhp,
      level: progress.level,
      levelTitle: progress.levelTitle,
      discountPercent: progress.discountPercent,
      floorXp: progress.levelFloorXp,
      nextLevelXp: progress.nextLevelXp,
      canPublishPaidRentals: progress.canPublishPaidRentals,
    );
  }

  final int userId;
  final int xp;
  final int trustPoints;
  final num balancePhp;
  final int level;
  final String levelTitle;
  final int discountPercent;
  final int floorXp;
  final int nextLevelXp;
  final bool canPublishPaidRentals;

  int get xpToNextLevel => (nextLevelXp - xp).clamp(0, nextLevelXp);
  String get formattedBalance => formatPeso(balancePhp);
}

/// Single entry from the resident's combined wallet & Trust Points ledger.
@immutable
class WalletActivityEntry {
  const WalletActivityEntry({
    required this.kind,
    required this.amountLabel,
    required this.description,
    this.createdAt,
    this.requestId,
  });

  factory WalletActivityEntry.fromRow(Map<String, dynamic> row) {
    return WalletActivityEntry(
      kind: (row['kind'] as String?) ?? 'wallet',
      amountLabel: (row['amount_label'] as String?) ?? '',
      description: (row['description'] as String?) ?? '',
      createdAt: row['created_at'] as String?,
      requestId: (row['request_id'] as num?)?.toInt(),
    );
  }

  final String kind;
  final String amountLabel;
  final String description;
  final String? createdAt;
  final int? requestId;
}

/// Fetches the signed-in resident's wallet summary. Returns `null` gracefully
/// when running against a test mock or environment without the RPC.
Future<ResidentWalletSummary?> fetchResidentWalletSummary(
  SupabaseClient client,
) async {
  try {
    final rows = await client.rpc<PostgrestList>('get_my_wallet_summary');
    if (rows.isEmpty) return null;
    return ResidentWalletSummary.fromRow(Map<String, dynamic>.of(rows.first));
  } catch (_) {
    return null;
  }
}

/// Fetches recent on-app balance and Trust Points ledger entries.
Future<List<WalletActivityEntry>> fetchResidentWalletActivity(
  SupabaseClient client, {
  int limit = 30,
}) async {
  try {
    final rows = await client.rpc<PostgrestList>(
      'get_my_wallet_activity',
      params: {'p_limit': limit},
    );
    return [
      for (final row in rows)
        WalletActivityEntry.fromRow(Map<String, dynamic>.of(row)),
    ];
  } catch (_) {
    return const [];
  }
}

/// Displays the resident's On-App Balance, spendable Trust Points, and tier discount.
class HulamWalletCard extends StatelessWidget {
  const HulamWalletCard({
    super.key,
    required this.summary,
    this.onViewHistory,
    this.onWithdraw,
  });

  final ResidentWalletSummary summary;
  final VoidCallback? onViewHistory;

  /// Opens the cash-out flow. Hidden when `null`.
  final VoidCallback? onWithdraw;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);
    final largeText = MediaQuery.textScalerOf(context).scale(1) >= 1.4;

    final balanceBox = Container(
      width: largeText ? double.infinity : null,
      padding: const EdgeInsets.all(HulamSpace.md),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(HulamRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'On-App Balance',
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            summary.formattedBalance,
            style: theme.textTheme.titleLarge?.copyWith(
              color: colors.primary,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );

    final pointsBox = Container(
      width: largeText ? double.infinity : null,
      padding: const EdgeInsets.all(HulamSpace.md),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(HulamRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Trust Points',
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${summary.trustPoints} pts',
            style: theme.textTheme.titleLarge?.copyWith(
              color: colors.secondary,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );

    return Container(
      padding: const EdgeInsets.all(HulamSpace.lg),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(HulamRadius.lg),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.85),
        ),
        boxShadow: HulamShadows.card(colors),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: HulamSpace.sm,
            runSpacing: HulamSpace.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.account_balance_wallet_outlined,
                    size: 18,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Balance & Trust Points',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: status.background[HulamTone.info],
                  borderRadius: BorderRadius.circular(HulamRadius.pill),
                ),
                child: Text(
                  'Level ${summary.level} · ${summary.discountPercent}% off',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: status.foreground[HulamTone.info],
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: HulamSpace.md),
          if (largeText) ...[
            balanceBox,
            const SizedBox(height: HulamSpace.sm),
            pointsBox,
          ] else
            Row(
              children: [
                Expanded(child: balanceBox),
                const SizedBox(width: HulamSpace.sm),
                Expanded(child: pointsBox),
              ],
            ),
          const SizedBox(height: HulamSpace.sm),
          Text(
            'Use Trust Points (1 pt = ₱1) as a non-refundable deposit. Tier discount (${summary.discountPercent}%) applies to deposits and rental fees.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          if (!summary.canPublishPaidRentals) ...[
            const SizedBox(height: HulamSpace.xs + 2),
            Text(
              'Earn ${(150 - summary.xp).clamp(0, 150)} more EXP to reach Level 2 and unlock paid rental listings.',
              style: theme.textTheme.labelSmall?.copyWith(
                color: status.foreground[HulamTone.attention],
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (onViewHistory != null || onWithdraw != null) ...[
            const SizedBox(height: HulamSpace.xs),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: HulamSpace.sm,
              children: [
                if (onViewHistory != null)
                  TextButton.icon(
                    onPressed: onViewHistory,
                    icon: const Icon(Icons.history_rounded, size: 18),
                    label: const Text('View balance & points history'),
                  ),
                if (onWithdraw != null)
                  FilledButton.tonalIcon(
                    onPressed: onWithdraw,
                    icon: const Icon(Icons.payments_outlined, size: 18),
                    label: const Text('Withdraw'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Opens a bottom sheet showing the resident's recent balance and Trust Points ledger.
Future<void> showResidentWalletHistorySheet(
  BuildContext context,
  SupabaseClient client,
  ResidentWalletSummary summary,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final colors = theme.colorScheme;
      final status = HulamStatusColors.of(sheetContext);

      return SafeArea(
        child: DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          expand: false,
          builder: (context, scrollController) => Padding(
            padding: const EdgeInsets.fromLTRB(
              HulamSpace.lg,
              0,
              HulamSpace.lg,
              HulamSpace.lg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Balance & Trust Points History',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Balance: ${summary.formattedBalance} · Trust Points: ${summary.trustPoints} pts · Level ${summary.level} (${summary.discountPercent}% off)',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: HulamSpace.md),
                Expanded(
                  child: FutureBuilder<List<WalletActivityEntry>>(
                    future: fetchResidentWalletActivity(client),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const HulamSkeletonList(
                          style: HulamSkeletonStyle.row,
                          label: 'Loading history',
                          padding: EdgeInsets.zero,
                        );
                      }
                      final entries = snapshot.data ?? const [];
                      if (entries.isEmpty) {
                        return Center(
                          child: Text(
                            'No balance or Trust Points activity yet. Complete verifications, listings, or returns to earn rewards.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        );
                      }
                      return ListView.separated(
                        controller: scrollController,
                        itemCount: entries.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          final isPositive = !entry.amountLabel.startsWith('-');
                          final tone = isPositive
                              ? HulamTone.success
                              : HulamTone.attention;
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              entry.kind == 'points'
                                  ? Icons.stars_rounded
                                  : Icons.account_balance_wallet_outlined,
                              color: status.foreground[tone],
                            ),
                            title: Text(entry.description),
                            trailing: Text(
                              entry.amountLabel,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: status.foreground[tone],
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
