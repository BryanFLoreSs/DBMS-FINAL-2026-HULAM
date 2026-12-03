import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'resident_app_bar.dart';
import 'resident_theme.dart';
import 'resident_ui.dart';

/// P2P trust-centric resident Profile tab inspired by Airbnb & Carousell:
/// identity & verification badges, dual-role activity counts, quick shortcuts,
/// Barangay 10 borrowing rules, and account sign-out.
class ResidentProfileTab extends StatefulWidget {
  const ResidentProfileTab({
    super.key,
    required this.client,
    required this.authUserId,
    required this.verificationStatus,
    required this.hasIdDocument,
    required this.signingOut,
    required this.onSignOut,
    required this.onNavigateTab,
    this.verificationNotes,
    this.onOpenVerification,
    this.onRefreshVerification,
    this.appBarActions = const [],
  });

  final SupabaseClient client;
  final String authUserId;
  final String verificationStatus;
  final bool hasIdDocument;
  final String? verificationNotes;
  final bool signingOut;
  final VoidCallback onSignOut;
  final void Function(int tabIndex) onNavigateTab;
  final VoidCallback? onOpenVerification;
  final VoidCallback? onRefreshVerification;
  final List<Widget> appBarActions;

  @override
  State<ResidentProfileTab> createState() => _ResidentProfileTabState();
}

class _ResidentProfileTabState extends State<ResidentProfileTab> {
  bool _loading = true;
  String? _fullName;
  String? _email;
  String? _registeredAt;
  int _listingsCount = 0;
  int _requestsCount = 0;
  int _completedCount = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final profile = await widget.client
          .from('user_accounts')
          .select('user_id, full_name, email, registered_at')
          .eq('auth_user_id', widget.authUserId)
          .maybeSingle();

      final userId = profile?['user_id'] as int?;
      var listingsCount = 0;
      var requestsCount = 0;
      var completedCount = 0;

      if (userId != null) {
        try {
          final listings = await widget.client
              .from('equipment_listings')
              .select('listing_id')
              .eq('owner_id', userId);
          listingsCount = listings.length;
        } catch (_) {}

        try {
          final requests = await widget.client
              .from('equipment_requests')
              .select('request_id, equipment_transactions(transaction_status)')
              .eq('requester_id', userId);
          requestsCount = requests.length;
          for (final row in requests) {
            final tx = row['equipment_transactions'];
            final Object? status = tx is List && tx.isNotEmpty
                ? (tx.first is Map
                      ? (tx.first as Map)['transaction_status']
                      : null)
                : (tx is Map ? tx['transaction_status'] : null);
            if (status == 'returned') completedCount++;
          }
        } catch (_) {}
      }

      if (!mounted) return;
      final authEmail = widget.client.auth.currentUser?.email;
      setState(() {
        _fullName = (profile?['full_name'] as String?)?.trim();
        _email = authEmail ?? (profile?['email'] as String?)?.trim();
        _registeredAt = profile?['registered_at'] as String?;
        _listingsCount = listingsCount;
        _requestsCount = requestsCount;
        _completedCount = completedCount;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _email = widget.client.auth.currentUser?.email;
        _loading = false;
      });
    }
  }

  Future<void> _refreshAll() async {
    widget.onRefreshVerification?.call();
    await _load();
  }

  static String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'H';
    if (parts.length == 1) {
      return parts.first
          .substring(0, parts.first.length >= 2 ? 2 : 1)
          .toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  static String? _memberSince(String? iso) {
    if (iso == null || iso.isEmpty) return null;
    final parsed = DateTime.tryParse(iso)?.toLocal();
    if (parsed == null) return null;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return 'Member since ${months[parsed.month - 1]} ${parsed.year}';
  }

  void _showRulesSheet() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            HulamSpace.lg,
            0,
            HulamSpace.lg,
            HulamSpace.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Barangay 10 Borrowing Rules',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: HulamSpace.sm),
              _RuleBullet(
                icon: Icons.verified_user_outlined,
                text: 'Verify any valid ID before requesting or listing equipment. Unverified residents can browse Explore read-only.',
                color: colors.primary,
              ),
              _RuleBullet(
                icon: Icons.schedule_outlined,
                text: 'Return deadline is 11:59 PM (Asia/Manila) on the final booked day. Early returns free remaining dates.',
                color: colors.primary,
              ),
              _RuleBullet(
                icon: Icons.payments_outlined,
                text: 'Free borrows have ₱0 fee. Paid rentals include a 5% (min ₱10) maintainer service fee via PayMongo GCash or in-person settlement.',
                color: colors.primary,
              ),
              _RuleBullet(
                icon: Icons.handshake_outlined,
                text: 'Any deposit refunds, late returns, or damage disputes are resolved in person with Barangay 10 mediation.',
                color: colors.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final statusColors = HulamStatusColors.of(context);
    final isVerified = widget.verificationStatus == 'verified';
    final isRejected = widget.verificationStatus == 'rejected';
    final displayName = (_fullName != null && _fullName!.isNotEmpty)
        ? _fullName!
        : 'Barangay 10 Resident';
    final memberLabel = _memberSince(_registeredAt);

    final idLabel = isVerified
        ? 'ID Verified'
        : isRejected
        ? 'ID Rejected'
        : widget.hasIdDocument
        ? 'ID Under Review'
        : 'ID Not Uploaded';
    final idTone = isVerified
        ? HulamTone.success
        : isRejected
        ? HulamTone.danger
        : HulamTone.attention;

    return Scaffold(
      appBar: ResidentAppBar(
        title: 'Profile',
        titleWidget: Row(
          children: [
            const ResidentBrandMark(size: 28),
            const SizedBox(width: HulamSpace.sm),
            Expanded(
              child: Text(
                'Profile',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge,
              ),
            ),
          ],
        ),
        actions: widget.appBarActions,
      ),
      body: RefreshIndicator(
        onRefresh: _refreshAll,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            HulamSpace.md,
            HulamSpace.md,
            HulamSpace.md,
            96,
          ),
          children: [
            // Identity & Trust Hero Card
            Container(
              padding: const EdgeInsets.all(HulamSpace.lg),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(HulamRadius.lg),
                border: Border.all(
                  color: colors.outlineVariant.withValues(alpha: 0.7),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 28,
                        backgroundColor: colors.primaryContainer,
                        foregroundColor: colors.onPrimaryContainer,
                        child: Text(
                          _initials(displayName),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: HulamSpace.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              displayName,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (_email != null && _email!.isNotEmpty)
                              Text(
                                _email!,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            if (memberLabel != null)
                              Text(
                                memberLabel,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: HulamSpace.md),
                  Wrap(
                    spacing: HulamSpace.xs,
                    runSpacing: HulamSpace.xs,
                    children: [
                      const HulamStatusChip(
                        label: 'Email verified',
                        tone: HulamTone.success,
                      ),
                      HulamStatusChip(label: idLabel, tone: idTone),
                      const HulamStatusChip(
                        label: 'Barangay 10',
                        tone: HulamTone.neutral,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: HulamSpace.md),

            // Dual-role activity strip
            Row(
              children: [
                Expanded(
                  child: _StatTile(
                    label: 'Listings',
                    value: _loading ? '–' : '$_listingsCount',
                    onTap: () => widget.onNavigateTab(3),
                  ),
                ),
                const SizedBox(width: HulamSpace.sm),
                Expanded(
                  child: _StatTile(
                    label: 'Requests',
                    value: _loading ? '–' : '$_requestsCount',
                    onTap: () => widget.onNavigateTab(1),
                  ),
                ),
                const SizedBox(width: HulamSpace.sm),
                Expanded(
                  child: _StatTile(
                    label: 'Completed',
                    value: _loading ? '–' : '$_completedCount',
                    onTap: () => widget.onNavigateTab(1),
                  ),
                ),
              ],
            ),
            const SizedBox(height: HulamSpace.lg),

            // Verification & Trust section
            _SectionLabel(label: 'Identity & Trust'),
            const SizedBox(height: HulamSpace.xs),
            _GroupedCard(
              children: [
                ListTile(
                  leading: Icon(
                    isVerified ? Icons.verified_user : Icons.badge_outlined,
                    color: statusColors.foreground[idTone],
                  ),
                  title: const Text('Valid ID verification'),
                  subtitle: Text(
                    isVerified
                        ? 'Verified resident · Ready to borrow and list'
                        : isRejected && widget.verificationNotes != null
                        ? 'Rejected: ${widget.verificationNotes}'
                        : widget.hasIdDocument
                        ? 'Uploaded · Waiting for admin review'
                        : 'Upload any valid ID photo (low MB)',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: widget.onOpenVerification,
                ),
              ],
            ),
            const SizedBox(height: HulamSpace.md),

            // Shortcuts section
            _SectionLabel(label: 'Your Activity'),
            const SizedBox(height: HulamSpace.xs),
            _GroupedCard(
              children: [
                ListTile(
                  leading: const Icon(Icons.handyman_outlined),
                  title: const Text('My equipment listings'),
                  subtitle: const Text(
                    'Manage rates, photos, and blocked dates',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => widget.onNavigateTab(3),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.inbox_outlined),
                  title: const Text('Owner inbox'),
                  subtitle: const Text('Approve requests and track handovers'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => widget.onNavigateTab(2),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.receipt_long_outlined),
                  title: const Text('Borrowing & rental history'),
                  subtitle: const Text(
                    'Open Handover Passes and GCash payments',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => widget.onNavigateTab(1),
                ),
              ],
            ),
            const SizedBox(height: HulamSpace.md),

            // Community & Account section
            _SectionLabel(label: 'Community & Account'),
            const SizedBox(height: HulamSpace.xs),
            _GroupedCard(
              children: [
                ListTile(
                  leading: const Icon(Icons.gavel_outlined),
                  title: const Text('Barangay 10 borrowing rules'),
                  subtitle: const Text(
                    'Deadlines, service fees, and mediation',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _showRulesSheet,
                ),
                const Divider(height: 1),
                ListTile(
                  enabled: !widget.signingOut,
                  leading: Icon(
                    Icons.logout,
                    color: statusColors.foreground[HulamTone.danger],
                  ),
                  title: Text(
                    widget.signingOut ? 'Signing out…' : 'Sign out',
                    style: TextStyle(
                      color: statusColors.foreground[HulamTone.danger],
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: widget.signingOut ? null : widget.onSignOut,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _GroupedCard extends StatelessWidget {
  const _GroupedCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(HulamRadius.md),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(HulamRadius.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(HulamRadius.md),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(
            vertical: HulamSpace.md,
            horizontal: HulamSpace.sm,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(HulamRadius.md),
            border: Border.all(
              color: colors.outlineVariant.withValues(alpha: 0.7),
            ),
          ),
          child: Column(
            children: [
              Text(
                value,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RuleBullet extends StatelessWidget {
  const _RuleBullet({
    required this.icon,
    required this.text,
    required this.color,
  });

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: HulamSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: HulamSpace.sm),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}
