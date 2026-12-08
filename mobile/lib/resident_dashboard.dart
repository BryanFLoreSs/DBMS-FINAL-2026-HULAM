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
    this.onTapOverdue,
    this.onTapUnpaid,
  });

  final List<HandoverPassData> items;
  final bool isOwner;
  final bool isVerified;
  final bool hasIdDocument;
  final VoidCallback? onVerifyId;
  final VoidCallback? onTapOverdue;
  final VoidCallback? onTapUnpaid;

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
    final totalRentalItems = items
        .where((item) => item.offerType == 'Rental')
        .length;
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
          : (unpaidRentals > 0
                ? (onTapUnpaid != null
                      ? 'Tap to view due rentals'
                      : 'Tap a pass to pay')
                : (totalRentalItems == 0
                      ? 'No rental dues'
                      : 'All rentals settled')),
      highlightColor: !isOwner && unpaidRentals > 0
          ? status.foreground[HulamTone.attention]
          : colors.primary,
      onTap: !isOwner && unpaidRentals > 0 ? onTapUnpaid : null,
      semanticHint: !isOwner && unpaidRentals > 0 && onTapUnpaid != null
          ? 'Filter to unpaid PayMongo rentals'
          : null,
    );

    Widget? headerBadge;
    if (!isVerified) {
      headerBadge = const HulamStatusChip(
        label: 'Not verified',
        tone: HulamTone.attention,
      );
    } else if (overdueCount > 0) {
      final chip = HulamStatusChip(
        label: '$overdueCount overdue',
        tone: HulamTone.danger,
      );
      headerBadge = onTapOverdue == null
          ? chip
          : Semantics(
              button: true,
              label: '$overdueCount overdue, filter overdue requests',
              child: InkWell(
                onTap: onTapOverdue,
                borderRadius: BorderRadius.circular(999),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  child: Center(widthFactor: 1, child: chip),
                ),
              ),
            );
    }

    final verifyButton = onVerifyId == null
        ? null
        : TextButton(
            onPressed: onVerifyId,
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(
                horizontal: HulamSpace.md,
                vertical: HulamSpace.sm,
              ),
            ),
            child: Text(hasIdDocument ? 'Update ID' : 'Upload ID'),
          );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: HulamSpace.lg),
      child: Container(
        padding: const EdgeInsets.all(HulamSpace.md + 2),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(HulamRadius.lg),
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.85),
          ),
          boxShadow: HulamShadows.card(colors),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stackHeader = textScale >= 1.35 || constraints.maxWidth < 340;
            final titleRow = Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    isOwner
                        ? Icons.insights_outlined
                        : Icons.dashboard_outlined,
                    size: 18,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(width: HulamSpace.xs + 2),
                Expanded(
                  child: Text(
                    isOwner ? 'Lending dashboard' : 'Borrow & rental dashboard',
                    maxLines: stackHeader ? 3 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (!stackHeader && headerBadge != null) ...[
                  const SizedBox(width: HulamSpace.xs),
                  headerBadge,
                ],
              ],
            );

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                titleRow,
                if (stackHeader && headerBadge != null) ...[
                  const SizedBox(height: HulamSpace.xs + 2),
                  headerBadge,
                ],
                if (!isVerified) ...[
                  const SizedBox(height: HulamSpace.xs + 2),
                  if (stackHeader)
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
                        if (verifyButton != null) ...[
                          const SizedBox(height: HulamSpace.xs),
                          verifyButton,
                        ],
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
                        if (verifyButton != null) ...[
                          const SizedBox(width: HulamSpace.xs),
                          verifyButton,
                        ],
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
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: activeTile),
                        VerticalDivider(
                          width: HulamSpace.md,
                          thickness: 1,
                          indent: 6,
                          endIndent: 6,
                          color: colors.outlineVariant.withValues(alpha: 0.6),
                        ),
                        Expanded(child: secondaryTile),
                      ],
                    ),
                  ),
              ],
            );
          },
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
    this.onTap,
    this.semanticHint,
  });

  final String label;
  final String value;
  final String detail;
  final Color? highlightColor;
  final VoidCallback? onTap;
  final String? semanticHint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final content = Padding(
      padding: const EdgeInsets.all(HulamSpace.sm + 2),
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
              fontFeatures: const [FontFeature.tabularFigures()],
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

    if (onTap == null) {
      return content;
    }

    return Semantics(
      button: true,
      hint: semanticHint,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(HulamRadius.sm),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(HulamRadius.sm),
          child: content,
        ),
      ),
    );
  }
}
