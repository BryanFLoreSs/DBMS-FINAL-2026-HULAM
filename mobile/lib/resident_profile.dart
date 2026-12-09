import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'account_deletion.dart';
import 'hulam_theme_reveal.dart';
import 'legal/legal_content.dart';
import 'legal/legal_document_screen.dart';
import 'resident_achievements.dart';
import 'resident_app_bar.dart';
import 'resident_borrower_indicators.dart';
import 'hulam_floating_nav_bar.dart';
import 'resident_theme.dart';
import 'resident_ui.dart';
import 'resident_wallet.dart';
import 'wallet_withdrawal.dart';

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
    this.onReplayGuide,
    this.onDisplayNameChanged,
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
  final VoidCallback? onReplayGuide;
  final ValueChanged<String>? onDisplayNameChanged;
  final int refreshToken;
  final List<Widget> appBarActions;

  @override
  State<ResidentProfileTab> createState() => _ResidentProfileTabState();
}

class _ResidentProfileTabState extends State<ResidentProfileTab> {
  bool _loading = true;
  bool _uploadingAvatar = false;
  bool _updatingName = false;
  String? _loadError;
  int? _userId;
  String? _fullName;
  String? _avatarPath;
  String? _email;
  String? _registeredAt;
  int _listingsCount = 0;
  int _requestsCount = 0;
  int _completedCount = 0;
  num? _borrowerAvgRating;
  int _borrowerRatingCount = 0;
  ResidentWalletSummary? _walletSummary;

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
      Map<String, dynamic>? profile;
      var avatarColumnLoaded = true;
      try {
        profile = await widget.client
            .from('user_accounts')
            .select('user_id, full_name, avatar_path')
            .eq('auth_user_id', widget.authUserId)
            .maybeSingle();
      } catch (_) {
        avatarColumnLoaded = false;
        profile = await widget.client
            .from('user_accounts')
            .select('user_id, full_name')
            .eq('auth_user_id', widget.authUserId)
            .maybeSingle();
      }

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

      final walletSummary = await fetchResidentWalletSummary(widget.client);

      if (!mounted) return;
      final authUser = widget.client.auth.currentUser;
      setState(() {
        _userId = userId;
        _fullName = (profile?['full_name'] as String?)?.trim();
        if (avatarColumnLoaded) {
          _avatarPath = (profile?['avatar_path'] as String?)?.trim();
        }
        _email = authUser?.email;
        _registeredAt = authUser?.createdAt;
        _listingsCount = listingsCount;
        _requestsCount = requestsCount;
        _completedCount = completedCount;
        _borrowerAvgRating = avgRating;
        _borrowerRatingCount = ratingCount;
        _walletSummary = walletSummary;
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

  Future<void> _showAvatarPickerSheet() async {
    final userId = _userId;
    if (userId == null || _uploadingAvatar) return;
    final hasPhoto = _avatarPath != null && _avatarPath!.isNotEmpty;
    final choice = await showModalBottomSheet<String>(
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
                'Profile photo',
                style: Theme.of(sheetContext).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: HulamSpace.xs),
              Text(
                'Shown to neighbors when you apply to borrow or appear on a lender\'s schedule.',
                style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                  color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: HulamSpace.sm),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('Take photo'),
                onTap: () => Navigator.pop(sheetContext, 'camera'),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Choose from gallery'),
                onTap: () => Navigator.pop(sheetContext, 'gallery'),
              ),
              if (hasPhoto)
                ListTile(
                  leading: Icon(
                    Icons.delete_outline,
                    color: HulamStatusColors.of(sheetContext)
                        .foreground[HulamTone.danger],
                  ),
                  title: Text(
                    'Remove photo',
                    style: TextStyle(
                      color: HulamStatusColors.of(sheetContext)
                          .foreground[HulamTone.danger],
                    ),
                  ),
                  onTap: () => Navigator.pop(sheetContext, 'remove'),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;

    setState(() => _uploadingAvatar = true);
    try {
      if (choice == 'remove') {
        final previous = _avatarPath;
        await widget.client.rpc(
          'update_my_avatar_path',
          params: {'new_avatar_path': null},
        );
        ProfileAvatarUrlCache.invalidate(previous);
        if (previous != null && previous.isNotEmpty) {
          try {
            await widget.client.storage.from(kProfileAvatarsBucket).remove([
              previous,
            ]);
          } catch (_) {}
        }
        if (!mounted) return;
        setState(() {
          _avatarPath = null;
          _uploadingAvatar = false;
        });
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Profile photo removed.')));
        return;
      }

      final newPath = await pickAndUploadProfileAvatar(
        client: widget.client,
        userId: userId,
        source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
        previousPath: _avatarPath,
      );
      if (!mounted) return;
      setState(() {
        if (newPath != null) _avatarPath = newPath;
        _uploadingAvatar = false;
      });
      if (newPath != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Profile photo updated.')));
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _uploadingAvatar = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not update profile photo. Please try again.'),
        ),
      );
    }
  }

  Future<void> _showEditDisplayNameSheet() async {
    final userId = _userId;
    if (userId == null || _updatingName) return;

    final submitted = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) =>
          _EditDisplayNameSheet(initialName: _fullName ?? ''),
    );
    if (!mounted || submitted == null) return;
    if (submitted == (_fullName ?? '').trim()) return;

    setState(() => _updatingName = true);
    try {
      final result = await widget.client.rpc(
        'update_my_display_name',
        params: {'new_full_name': submitted},
      );
      final savedName = (result is String && result.trim().isNotEmpty)
          ? result.trim()
          : submitted;

      try {
        await widget.client.auth.updateUser(
          UserAttributes(data: {'full_name': savedName}),
        );
      } catch (_) {
        // Non-fatal: DB full_name is already updated.
      }

      if (!mounted) return;
      setState(() {
        _fullName = savedName;
        _updatingName = false;
      });
      widget.onDisplayNameChanged?.call(savedName);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Display name updated.')));
    } on PostgrestException catch (error) {
      if (!mounted) return;
      setState(() => _updatingName = false);
      final message = error.code == '22023' && error.message.isNotEmpty
          ? error.message
          : 'Could not update display name. Please try again.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _updatingName = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not update display name. Please try again.'),
        ),
      );
    }
  }

  Future<void> _refreshAll() async {
    widget.onRefreshVerification?.call();
    await _load();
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
                      Navigator.pop(sheetContext);
                      HulamThemeRevealHost.switchTheme(this.context, mode);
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
                  style: theme.textTheme.titleLarge,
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

    return Stack(
      children: [
        Scaffold(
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
            actions: [...widget.appBarActions, const SizedBox(width: 48)],
          ),
          body: RefreshIndicator(
            onRefresh: _refreshAll,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                HulamSpace.lg,
                HulamSpace.md,
                HulamSpace.lg,
                HulamFloatingNavBar.scrollClearance(context),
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
                          Semantics(
                            button: true,
                            label: 'Change profile photo',
                            child: InkWell(
                              onTap: _uploadingAvatar
                                  ? null
                                  : _showAvatarPickerSheet,
                              borderRadius: BorderRadius.circular(32),
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  BorrowerAvatar(
                                    name: displayName,
                                    client: widget.client,
                                    avatarPath: _avatarPath,
                                    size: 56,
                                    borderColor: colors.primary.withValues(
                                      alpha: 0.45,
                                    ),
                                    borderWidth: 2,
                                  ),
                                  Positioned(
                                    right: -2,
                                    bottom: -2,
                                    child: Container(
                                      width: 22,
                                      height: 22,
                                      decoration: BoxDecoration(
                                        color: colors.primary,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: colors.surface,
                                          width: 2,
                                        ),
                                      ),
                                      child: _uploadingAvatar
                                          ? Padding(
                                              padding: const EdgeInsets.all(4),
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: colors.onPrimary,
                                              ),
                                            )
                                          : Icon(
                                              Icons.camera_alt_rounded,
                                              size: 12,
                                              color: colors.onPrimary,
                                            ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: HulamSpace.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        displayName,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleLarge
                                            ?.copyWith(
                                              fontWeight: FontWeight.w800,
                                            ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    IconButton(
                                      tooltip: 'Edit display name',
                                      constraints: const BoxConstraints(
                                        minWidth: 48,
                                        minHeight: 48,
                                      ),
                                      onPressed:
                                          (_userId == null || _updatingName)
                                          ? null
                                          : _showEditDisplayNameSheet,
                                      icon: _updatingName
                                          ? SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: colors.primary,
                                              ),
                                            )
                                          : Icon(
                                              Icons.edit_outlined,
                                              size: 20,
                                              color: colors.primary,
                                            ),
                                    ),
                                  ],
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
                      Wrap(
                        spacing: HulamSpace.sm,
                        runSpacing: HulamSpace.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          HulamStatusChip(label: idLabel, tone: idTone),
                          BorrowerTrustBadge(
                            summary: BorrowerTrustSummary(
                              averageRating: _borrowerAvgRating?.toDouble(),
                              ratingCount: _borrowerRatingCount,
                              completedReturnsCount: _completedCount,
                            ),
                          ),
                          Text(
                            'Barangay 10',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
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

                // Gamified Neighbor Journey, Wallet & Achievement Badges
                Builder(
                  builder: (context) {
                    final neighborProgress = NeighborProgress.compute(
                      isVerified: isVerified,
                      listingsCount: _listingsCount,
                      requestsCount: _requestsCount,
                      completedCount: _completedCount,
                      averageRating: _borrowerAvgRating?.toDouble(),
                      persistedXp: _walletSummary?.xp,
                      trustPoints: _walletSummary?.trustPoints,
                    );
                    final effectiveWallet =
                        _walletSummary ??
                        ResidentWalletSummary.fallbackFromProgress(
                          neighborProgress,
                          userId: _userId ?? 0,
                        );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _SectionLabel(label: 'Wallet & Rewards'),
                        const SizedBox(height: HulamSpace.xs),
                        HulamWalletCard(
                          summary: effectiveWallet,
                          onViewHistory: () => showResidentWalletHistorySheet(
                            context,
                            widget.client,
                            effectiveWallet,
                          ),
                          onWithdraw: _walletSummary == null
                              ? null
                              : () async {
                                  final changed = await showWalletWithdrawSheet(
                                    context,
                                    widget.client,
                                    balancePhp: _walletSummary!.balancePhp,
                                  );
                                  if (changed && mounted) await _load();
                                },
                        ),
                        const SizedBox(height: HulamSpace.lg),
                        const _SectionLabel(label: 'Neighbor Journey'),
                        const SizedBox(height: HulamSpace.xs),
                        HulamNeighborJourneyCard(progress: neighborProgress),
                      ],
                    );
                  },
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
                      subtitle: const Text(
                        'Approve requests and track handovers',
                      ),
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
                    if (widget.onReplayGuide case final onReplayGuide?) ...[
                      ListTile(
                        leading: const Icon(Icons.help_outline_rounded),
                        title: const Text('App guide & quick tour'),
                        subtitle: const Text(
                          'Replay the interactive walkthrough',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: onReplayGuide,
                      ),
                      const Divider(height: 1),
                    ],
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
                      leading: const Icon(Icons.privacy_tip_outlined),
                      title: const Text('Privacy Policy'),
                      subtitle: Text(privacyPolicy.summary),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () =>
                          LegalDocumentScreen.open(context, privacyPolicy),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.description_outlined),
                      title: const Text('Terms and Conditions'),
                      subtitle: Text(termsAndConditions.summary),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () =>
                          LegalDocumentScreen.open(context, termsAndConditions),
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
                    AccountDeletionTile(client: widget.client),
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
        ),
        Positioned(
          top: MediaQuery.paddingOf(context).top,
          right: HulamSpace.sm,
          child: const HulamPullCordSwitch(restLength: 16),
        ),
      ],
    );
  }
}

class _EditDisplayNameSheet extends StatefulWidget {
  const _EditDisplayNameSheet({required this.initialName});

  final String initialName;

  @override
  State<_EditDisplayNameSheet> createState() => _EditDisplayNameSheetState();
}

class _EditDisplayNameSheetState extends State<_EditDisplayNameSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  static String _normalize(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ');

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.pop(context, _normalize(_controller.text));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          HulamSpace.lg,
          0,
          HulamSpace.lg,
          MediaQuery.viewInsetsOf(context).bottom + HulamSpace.lg,
        ),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Edit display name',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: HulamSpace.xs),
                Text(
                  'Shown to neighbors on your listings, requests, and chats.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: HulamSpace.md),
                TextFormField(
                  controller: _controller,
                  autofocus: true,
                  maxLength: 120,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'Display name',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                  onFieldSubmitted: (_) => _submit(),
                  validator: (value) {
                    final raw = value ?? '';
                    if (RegExp(r'[\x00-\x1F\x7F]').hasMatch(raw)) {
                      return 'Display name contains invalid characters.';
                    }
                    final normalized = _normalize(raw);
                    if (normalized.length < 2) {
                      return 'Display name must be at least 2 characters.';
                    }
                    if (normalized.length > 120) {
                      return 'Display name must be 120 characters or fewer.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: HulamSpace.md),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: HulamSpace.sm),
                    FilledButton(onPressed: _submit, child: const Text('Save')),
                  ],
                ),
              ],
            ),
          ),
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
        borderRadius: BorderRadius.circular(HulamRadius.lg),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.85)),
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
