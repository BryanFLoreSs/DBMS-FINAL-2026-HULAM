import 'package:flutter/material.dart';

import 'resident_handover_pass.dart';
import 'resident_theme.dart';
import 'resident_ui.dart';

/// Compact overview card allowing residents to monitor active borrows,
/// rentals, overdue items, and PayMongo payments at a glance.
class ResidentDashboardSummary extends StatelessWidget {
  const ResidentDashboardSummary({
    super.key,
    required this.items,
    required this.isOwner,
    this.isVerified = true,
    this.hasIdDocument = true,
    this.onVerifyId,
  });

  final List<HandoverPassData> items;
  final bool isOwner;
  final bool isVerified;
  final bool hasIdDocument;
  final VoidCallback? onVerifyId;

  static String _peso(num value) =>
      '₱${value.toStringAsFixed(value % 1 == 0 ? 0 : 2)}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);

    final activeItems = items.where((item) => !item.isHistory).toList();
    final rentalCount = activeItems
        .where((item) => item.offerType == 'Rental')
        .length;
    final borrowCount = activeItems.length - rentalCount;
    final overdueCount = activeItems.where((item) => item.isOverdue).length;
    final unpaidRentals = activeItems
        .where(
          (item) =>
              item.offerType == 'Rental' &&
              item.transactionStatus == 'awaiting_release' &&
              item.paymentStatus != 'paid',
        )
        .length;
    final totalFees = items.fold<num>(
      0,
      (sum, item) => sum + (item.agreedRentalFee ?? 0),
    );

    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final stackTiles = textScale >= 1.5;
    final activeTile = _MetricTile(
      label: 'Active',
      value: '${activeItems.length}',
      detail: '$rentalCount rent · $borrowCount borrow',
    );
    final secondaryTile = _MetricTile(
      label: isOwner ? 'Rental volume' : 'PayMongo due',
      value: isOwner ? _peso(totalFees) : '$unpaidRentals',
      detail: isOwner
          ? '${items.where((i) => i.isReturned).length} completed'
          : (unpaidRentals == 0 ? 'All rentals settled' : 'Tap a pass to pay'),
      highlightColor: !isOwner && unpaidRentals > 0
          ? status.foreground[HulamTone.attention]
          : colors.primary,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: HulamSpace.lg),
      child: Container(
        padding: const EdgeInsets.all(HulamSpace.md),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(HulamRadius.md),
          border: Border.all(color: colors.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isOwner ? Icons.insights_outlined : Icons.dashboard_outlined,
                  size: 18,
                  color: colors.primary,
                ),
                const SizedBox(width: HulamSpace.xs + 2),
                Expanded(
                  child: Text(
                    isOwner ? 'Lending dashboard' : 'Borrow & rental dashboard',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (!isVerified) ...[
                  const SizedBox(width: HulamSpace.xs),
                  const HulamStatusChip(
                    label: 'Not verified',
                    tone: HulamTone.attention,
                  ),
                ] else if (overdueCount > 0) ...[
                  const SizedBox(width: HulamSpace.xs),
                  HulamStatusChip(
                    label: '$overdueCount overdue',
                    tone: HulamTone.danger,
                  ),
                ],
              ],
            ),
            if (!isVerified) ...[
              const SizedBox(height: HulamSpace.xs + 2),
              if (textScale >= 1.35)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasIdDocument
                          ? 'Barangay 10 ID submitted — waiting for admin approval.'
                          : 'Account not verified. Upload your Barangay 10 ID photo to borrow or list.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (onVerifyId != null)
                      TextButton(
                        onPressed: onVerifyId,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                        ),
                        child: Text(hasIdDocument ? 'Update ID' : 'Upload ID'),
                      ),
                  ],
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        hasIdDocument
                            ? 'Barangay 10 ID submitted — waiting for admin approval.'
                            : 'Account not verified. Upload your Barangay 10 ID photo to borrow or list.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (onVerifyId != null)
                      TextButton(
                        onPressed: onVerifyId,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        child: Text(hasIdDocument ? 'Update ID' : 'Upload ID'),
                      ),
                  ],
                ),
            ],
            const SizedBox(height: HulamSpace.sm + 2),
            if (stackTiles)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  activeTile,
                  const SizedBox(height: HulamSpace.sm),
                  secondaryTile,
                ],
              )
            else
              Row(
                children: [
                  Expanded(child: activeTile),
                  const SizedBox(width: HulamSpace.sm),
                  Expanded(child: secondaryTile),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.detail,
    this.highlightColor,
  });

  final String label;
  final String value;
  final String detail;
  final Color? highlightColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(HulamSpace.sm + 2),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(HulamRadius.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
              color: highlightColor ?? colors.onSurface,
            ),
          ),
          Text(
            detail,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
