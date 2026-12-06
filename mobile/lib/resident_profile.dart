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
    this.refreshToken = 0,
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
  final int refreshToken;
  final List<Widget> appBarActions;

  @override
  State<ResidentProfileTab> createState() => _ResidentProfileTabState();
}

class _ResidentProfileTabState extends State<ResidentProfileTab> {
  bool _loading = true;
  String? _loadError;
  String? _fullName;
  String? _email;
  String? _registeredAt;
  int _listingsCount = 0;
  int _requestsCount = 0;
  int _completedCount = 0;
  num? _borrowerAvgRating;
  int _borrowerRatingCount = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ResidentProfileTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshToken != oldWidget.refreshToken) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final profile = await widget.client
          .from('user_accounts')
          .select('user_id, full_name')
          .eq('auth_user_id', widget.authUserId)
          .maybeSingle();

      final userId = profile?['user_id'] as int?;
      var listingsCount = 0;
      var requestsCount = 0;
      var completedCount = 0;
      num? avgRating;
      var ratingCount = 0;

      if (userId != null) {
        try {
          final ratings = await widget.client.rpc<PostgrestList>(
            'get_borrower_rating_summary',
          );
          if (ratings.isNotEmpty) {
            final row = ratings.first;
            avgRating = row['average_rating'] as num?;
            ratingCount = (row['rating_count'] as int?) ?? 0;
          }
        } catch (_) {}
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
      final authUser = widget.client.auth.currentUser;
      setState(() {
        _fullName = (profile?['full_name'] as String?)?.trim();
        _email = authUser?.email;
        _registeredAt = authUser?.createdAt;
        _listingsCount = listingsCount;
        _requestsCount = requestsCount;
        _completedCount = completedCount;
        _borrowerAvgRating = avgRating;
        _borrowerRatingCount = ratingCount;
        _loadError = null;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _email = widget.client.auth.currentUser?.email;
        _loadError = 'Could not load your profile activity. Check your connection and try again.';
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

  void _showThemeSheet() {
    final theme = Theme.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ValueListenableBuilder<ThemeMode>(
          valueListenable: hulamThemeMode,
          builder: (context, current, _) => Padding(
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
                Semantics(
                  header: true,
                  child: Text(
                    'Appearance',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: HulamSpace.sm),
                for (final (mode, title, icon) in const [
                  (
                    ThemeMode.system,
                    'Match device',
                    Icons.brightness_auto_outlined,
                  ),
                  (ThemeMode.light, 'Light mode', Icons.light_mode_outlined),
                  (ThemeMode.dark, 'Dark mode', Icons.dark_mode_outlined),
                ])
                  ListTile(
                    selected: current == mode,
                    leading: Icon(icon),
                    title: Text(title),
                    trailing: current == mode
                        ? ExcludeSemantics(
                            child: Icon(
                              Icons.check_circle_rounded,
                              color: theme.colorScheme.primary,
                            ),
                          )
                        : null,
                    onTap: () {
                      setHulamThemeMode(mode);
                      Navigator.pop(sheetContext);
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showRulesSheet() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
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
              Semantics(
                header: true,
                child: Text(
                  'Barangay 10 Borrowing Rules',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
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
                text: 'All approved bookings require a refundable PayMongo GCash deposit (min ₱100). Paid rentals also include the daily fee plus a 5% (min ₱10) maintainer service fee.',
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
                      ExcludeSemantics(
                        child: CircleAvatar(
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
                      ),
                      const SizedBox(width: HulamSpace.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              displayName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (_email != null && _email!.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                _email!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                            if (memberLabel != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                memberLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: HulamSpace.md),
                  Row(
                    children: [
                      HulamStatusChip(label: idLabel, tone: idTone),
                      const SizedBox(width: HulamSpace.sm),
                      Expanded(
                        child: Semantics(
                          label:
                              _borrowerAvgRating != null &&
                                  _borrowerRatingCount > 0
                              ? 'Barangay 10, borrower rating ${_borrowerAvgRating!.toStringAsFixed(1)} out of 5 from $_borrowerRatingCount ${_borrowerRatingCount == 1 ? 'review' : 'reviews'}'
                              : 'Barangay 10',
                          excludeSemantics: true,
                          child: Text(
                            [
                              'Barangay 10',
                              if (_borrowerAvgRating != null &&
                                  _borrowerRatingCount > 0)
                                '★ ${_borrowerAvgRating!.toStringAsFixed(1)} ($_borrowerRatingCount)',
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: HulamSpace.md),

            if (_loadError case final error?) ...[
              HulamErrorBanner(message: error),
              const SizedBox(height: HulamSpace.xs),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _loading ? null : _load,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Retry'),
                ),
              ),
              const SizedBox(height: HulamSpace.sm),
            ],

            // Dual-role activity summary bar
            HulamMetricRow(
              items: [
                HulamMetricItem(
                  label: 'Listings',
                  value: _loading || _loadError != null
                      ? '–'
                      : '$_listingsCount',
                  valueColor: colors.primary,
                  onTap: () => widget.onNavigateTab(3),
                ),
                HulamMetricItem(
                  label: 'Requests',
                  value: _loading || _loadError != null
                      ? '–'
                      : '$_requestsCount',
                  valueColor: colors.primary,
                  onTap: () => widget.onNavigateTab(1),
                ),
                HulamMetricItem(
                  label: 'Completed',
                  value: _loading || _loadError != null
                      ? '–'
                      : '$_completedCount',
                  valueColor: colors.primary,
                  onTap: () => widget.onNavigateTab(1),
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
                    'Track bookings, GCash deposits, and returns',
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
                ValueListenableBuilder<ThemeMode>(
                  valueListenable: hulamThemeMode,
                  builder: (context, mode, _) {
                    final label = switch (mode) {
                      ThemeMode.light => 'Light mode',
                      ThemeMode.dark => 'Dark mode',
                      ThemeMode.system => 'Match device',
                    };
                    return ListTile(
                      leading: Icon(
                        mode == ThemeMode.dark
                            ? Icons.dark_mode_outlined
                            : mode == ThemeMode.light
                            ? Icons.light_mode_outlined
                            : Icons.brightness_auto_outlined,
                      ),
                      title: const Text('Appearance'),
                      subtitle: Text(label),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _showThemeSheet,
                    );
                  },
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
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w700,
          ),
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
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(HulamRadius.md),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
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
