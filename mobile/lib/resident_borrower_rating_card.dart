import 'package:flutter/material.dart';

import 'resident_theme.dart';

/// Displays either an owner's submitted rating for a borrower or an interactive
/// 1–5 star form once an item has been returned.
class BorrowerRatingCard extends StatelessWidget {
  const BorrowerRatingCard({
    super.key,
    required this.isOwner,
    required this.submittedRating,
    required this.submittedComment,
    required this.selectedStars,
    required this.commentController,
    required this.submitting,
    required this.errorMessage,
    required this.onSelectStars,
    required this.onSubmit,
  });

  final bool isOwner;
  final int? submittedRating;
  final String? submittedComment;
  final int selectedStars;
  final TextEditingController commentController;
  final bool submitting;
  final String? errorMessage;
  final ValueChanged<int> onSelectStars;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);
    const starColor = Color(0xffd97706);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(HulamSpace.lg),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(HulamRadius.lg),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: submittedRating != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.star_rounded,
                        size: 20,
                        color: starColor,
                      ),
                    ),
                    const SizedBox(width: HulamSpace.xs),
                    Expanded(
                      child: Text(
                        isOwner
                            ? 'Your rating for this borrower'
                            : 'Owner rating',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: HulamSpace.sm),
                    Text(
                      '$submittedRating / 5',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: starColor,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: HulamSpace.xs),
                Row(
                  children: List.generate(
                    5,
                    (i) => Icon(
                      i < submittedRating!
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      size: 22,
                      color: i < submittedRating!
                          ? starColor
                          : colors.outlineVariant,
                    ),
                  ),
                ),
                if (submittedComment != null &&
                    submittedComment!.isNotEmpty) ...[
                  const SizedBox(height: HulamSpace.sm),
                  Text(
                    submittedComment!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Rate this borrower',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: HulamSpace.xs),
                Text(
                  'Help Barangay 10 neighbors know how reliably this borrower cared for and returned your item.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: HulamSpace.sm),
                Row(
                  children: List.generate(5, (index) {
                    final stars = index + 1;
                    final filled = stars <= selectedStars;
                    return IconButton(
                      onPressed: submitting ? null : () => onSelectStars(stars),
                      tooltip: '$stars ${stars == 1 ? 'star' : 'stars'}',
                      icon: Icon(
                        filled
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        size: 32,
                        color: filled ? starColor : colors.outlineVariant,
                      ),
                    );
                  }),
                ),
                const SizedBox(height: HulamSpace.sm),
                TextField(
                  controller: commentController,
                  enabled: !submitting,
                  maxLength: 500,
                  minLines: 2,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Optional note',
                    hintText: 'e.g. Returned on time and in great condition',
                  ),
                ),
                if (errorMessage != null) ...[
                  const SizedBox(height: HulamSpace.xs),
                  Text(
                    errorMessage!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: status.foreground[HulamTone.danger],
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: HulamSpace.sm),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton.icon(
                    onPressed: submitting ? null : onSubmit,
                    icon: const Icon(Icons.star_rounded, size: 18),
                    label: Text(
                      submitting ? 'Submitting…' : 'Submit borrower rating',
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
