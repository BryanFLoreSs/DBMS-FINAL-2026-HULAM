import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'resident_app_bar.dart';
import 'listing_photos.dart';
import 'pickup_map.dart';
import 'resident_borrowing.dart';
import 'resident_profile.dart';
import 'resident_request_history.dart';
import 'resident_theme.dart';
import 'resident_ui.dart';

class ResidentOwnerListings extends StatefulWidget {
  const ResidentOwnerListings({
    super.key,
    required this.client,
    required this.userId,
    required this.signingOut,
    required this.onSignOut,
    this.error,
    this.verificationStatus = 'verified',
    this.hasIdDocument = true,
    this.verificationNotes,
    this.onOpenVerification,
    this.onRefreshVerification,
  });

  final SupabaseClient client;
  final String userId;
  final bool signingOut;
  final VoidCallback onSignOut;
  final String? error;
  final String verificationStatus;
  final bool hasIdDocument;
  final String? verificationNotes;
  final VoidCallback? onOpenVerification;
  final VoidCallback? onRefreshVerification;

  @override
  State<ResidentOwnerListings> createState() => _ResidentOwnerListingsState();
}

class _ResidentOwnerListingsState extends State<ResidentOwnerListings> {
  final _form = GlobalKey<FormState>();
  final _pickupLocationController = TextEditingController();
  Future<PostgrestList>? _listings;
  PostgrestList _categories = const [];
  int? _editingId;
  int? _incomingListingId;
  int? _categoryId;
  int? _originalCategoryId;
  Future<PostgrestList>? _blockedDates;
  String _name = '';
  String _description = '';
  num? _originalRate;
  String? _rateUnit;
  String? _rate;
  num? _originalDeposit;
  String? _deposit;
  String? _pickupLocation;
  String? _originalPickupLocation;
  PickupCoordinates? _pickupCoordinates;
  PickupCoordinates? _originalPickupCoordinates;
  String? _editingReviewOutcome;
  String? _editingReviewNotes;
  String? _saveError;
  bool _saving = false;
  bool _removingBlock = false;
  bool _togglingStatus = false;
  int _tabIndex = 0; // 0 = Explore, 1 = Requests, 2 = Inbox, 3 = My listings
  final Set<int> _visitedTabs = {0};
  int _requestsActionCount = 0;
  int _inboxActionCount = 0;
  int _requestsRefresh = 0;
  int _inboxRefresh = 0;
  int _profileRefresh = 0;
  String _editingStatus = 'active';
  String? _blockError;

  void _selectTab(int index, {bool forceRefresh = false}) {
    setState(() {
      final alreadyVisited = _visitedTabs.contains(index);
      _visitedTabs.add(index);
      _tabIndex = index;
      if (index == 1 && (alreadyVisited || forceRefresh)) {
        _requestsRefresh++;
      } else if (index == 2 && (alreadyVisited || forceRefresh)) {
        _inboxRefresh++;
      } else if (index == 3) {
        if (!alreadyVisited || forceRefresh || _listings == null) {
          _listings = _load();
        }
      } else if (index == 4 && (alreadyVisited || forceRefresh)) {
        _profileRefresh++;
      }
    });
  }

  Future<PostgrestList> _load() async {
    Future<Map<String, dynamic>?> findProfile() => widget.client
        .from('user_accounts')
        .select('user_id')
        .eq('auth_user_id', widget.userId)
        .eq('account_role', 'resident')
        .eq('account_status', 'active')
        .maybeSingle();
    var profile = await findProfile();
    if (profile == null) {
      try {
        await widget.client.rpc('activate_confirmed_resident');
      } on PostgrestException catch (error) {
        if (error.code == '42501') throw const _ProfileUnavailable();
        rethrow;
      }
      profile = await findProfile();
    }
    if (profile == null) throw const _ProfileUnavailable();

    final listings = await widget.client
        .from('equipment_listings')
        .select(
          'listing_id, category_id, item_name, description, pickup_location, '
          'pickup_lat, pickup_lng, '
          'offer_type, listing_status, rental_rate, rate_unit, deposit_amount',
        )
        .eq('owner_id', profile['user_id'] as int)
        .order('item_name')
        .order('listing_id');

    final categories = await loadActiveEquipmentCategories(widget.client);
    if (mounted && categories.isNotEmpty) {
      _categories = categories;
    }
    final categoryNamesById = <int, String>{
      for (final category in categories)
        if (category['category_id'] case final int id)
          if (category['category_name'] case final String name) id: name,
    };

    final reviewsByListing = <int, Map<String, dynamic>>{};
    try {
      final reviews = await widget.client.rpc<PostgrestList>(
        'my_listing_review_statuses',
      );
      for (final review in reviews) {
        final listingId = review['listing_id'];
        if (listingId is int) {
          reviewsByListing[listingId] = review;
        }
      }
    } catch (_) {
      // Graceful fallback when an environment or test mock omits the RPC.
    }

    return [
      for (final row in listings)
        {
          ...Map<String, dynamic>.of(row),
          'category_name': ?categoryNamesById[row['category_id']],
          if (reviewsByListing[row['listing_id']] case final review?) ...{
            'review_outcome': review['review_outcome'],
            'review_notes': review['notes'],
          },
        },
    ];
  }

  Future<void> _addListing() async {
    if (widget.verificationStatus != 'verified') {
      if (widget.onOpenVerification case final openVerification?) {
        openVerification();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Verify your Barangay 10 ID before adding an equipment listing.',
            ),
          ),
        );
      }
      return;
    }
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CreateBorrowListing(client: widget.client),
      ),
    );
    if (!mounted || created != true) return;
    setState(() {
      _listings = _load();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Listing created. Waiting for admin review.'),
      ),
    );
  }

  void _edit(Map<String, dynamic> listing) {
    setState(() {
      _editingId = listing['listing_id'] as int;
      _blockedDates = _loadBlockedDates(_editingId!);
      _name = listing['item_name'] as String;
      _description = listing['description'] as String;
      _originalPickupLocation =
          (listing['pickup_location'] as String?)?.trim() ?? '';
      _pickupLocation = _originalPickupLocation;
      _pickupLocationController.text = _originalPickupLocation!;
      _originalPickupCoordinates = PickupCoordinates.fromRow(listing);
      _pickupCoordinates = _originalPickupCoordinates;
      _editingStatus = (listing['listing_status'] as String?) ?? 'active';
      _originalCategoryId = listing['category_id'] as int?;
      _categoryId = _originalCategoryId;
      _originalRate = listing['rental_rate'] as num?;
      _rateUnit = listing['rate_unit'] as String?;
      _rate = _originalRate?.toString();
      _originalDeposit = (listing['deposit_amount'] as num?) ?? 100;
      _deposit = _originalDeposit?.toString();
      _editingReviewOutcome = listing['review_outcome'] as String?;
      _editingReviewNotes = listing['review_notes'] as String?;
      _saveError = null;
      _blockError = null;
    });
  }

  Future<void> _toggleListingVisibility() async {
    final id = _editingId;
    if (id == null || _togglingStatus || _saving || _removingBlock) return;
    final hiding = _editingStatus != 'inactive';
    if (hiding) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Hide this listing?'),
          content: const Text(
            'Neighbors will not see it in Explore or send new requests until you make it active again. Existing bookings stay intact.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Hide listing'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true || _editingId != id) return;
    }

    final nextStatus = hiding ? 'inactive' : 'active';
    setState(() {
      _togglingStatus = true;
      _saveError = null;
    });
    try {
      await widget.client.rpc(
        'set_my_listing_status',
        params: {'target_listing': id, 'new_status': nextStatus},
      );
      if (!mounted || _editingId != id) return;
      setState(() {
        _editingStatus = nextStatus;
        _listings = _load();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            hiding
                ? 'Listing hidden from Explore.'
                : 'Listing is active again.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted || _editingId != id) return;
      setState(() {
        _saveError = 'Could not update listing visibility. Try again.';
      });
    } finally {
      if (mounted) setState(() => _togglingStatus = false);
    }
  }

  Future<PostgrestList> _loadBlockedDates(int listingId) async {
    return await widget.client
        .from('equipment_availability')
        .select('availability_id, blocked_start_date, blocked_end_date')
        .eq('listing_id', listingId)
        .order('blocked_start_date')
        .order('blocked_end_date');
  }

  Future<void> _addBlock() async {
    final listingId = _editingId;
    if (listingId == null || _removingBlock || _saving) return;
    final today = DateUtils.dateOnly(DateTime.now());
    final dates = await showDateRangePicker(
      context: context,
      firstDate: today,
      lastDate: DateTime(today.year + 5),
    );
    if (!mounted || dates == null || _editingId != listingId) return;
    setState(() {
      _removingBlock = true;
      _blockError = null;
    });
    try {
      await widget.client.rpc(
        'add_equipment_block',
        params: {
          'target_listing': listingId,
          'start_on': dates.start.toIso8601String().substring(0, 10),
          'end_on': dates.end.toIso8601String().substring(0, 10),
        },
      );
      if (mounted) setState(() => _blockedDates = _loadBlockedDates(listingId));
    } catch (_) {
      if (mounted) {
        setState(
          () => _blockError = 'Could not block these dates. Check for an existing booking and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _removingBlock = false);
    }
  }

  Future<void> _confirmBlockRemoval(int blockId, int listingId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove blocked dates?'),
        content: const Text(
          'This removes the availability block from your listing.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _editingId != listingId) return;
    await _removeBlock(blockId, listingId);
  }

  Future<void> _removeBlock(int blockId, int listingId) async {
    if (_removingBlock || _saving || widget.signingOut) return;
    setState(() {
      _removingBlock = true;
      _blockError = null;
    });
    try {
      final removed = await widget.client
          .from('equipment_availability')
          .delete()
          .eq('availability_id', blockId)
          .eq('listing_id', listingId)
          .select('availability_id')
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _blockedDates = _loadBlockedDates(listingId);
        if (removed == null) _blockError = 'This block is no longer available.';
      });
    } catch (_) {
      if (mounted) {
        setState(() => _blockError = 'Could not remove the block. Try again.');
      }
    } finally {
      if (mounted) setState(() => _removingBlock = false);
    }
  }

  Future<void> _save() async {
    final id = _editingId;
    if (id == null ||
        _saving ||
        _removingBlock ||
        _togglingStatus ||
        !_form.currentState!.validate()) {
      return;
    }
    _form.currentState!.save();
    setState(() {
      _saving = true;
      _saveError = null;
    });

    try {
      final rate = num.tryParse(_rate ?? '');
      final deposit = num.tryParse(_deposit ?? '');
      final saved = await widget.client
          .from('equipment_listings')
          .update({
            'item_name': _name,
            'description': _description,
            if ((_pickupLocation?.trim() ?? '') !=
                (_originalPickupLocation ?? ''))
              'pickup_location': (_pickupLocation?.trim().isEmpty ?? true)
                  ? null
                  : _pickupLocation!.trim(),
            if (_pickupCoordinates != _originalPickupCoordinates) ...{
              'pickup_lat': _pickupCoordinates?.lat,
              'pickup_lng': _pickupCoordinates?.lng,
            },
            if (_categoryId != _originalCategoryId) 'category_id': _categoryId,
            if (rate != null && rate != _originalRate) 'rental_rate': rate,
            if (deposit != null && deposit != _originalDeposit)
              'deposit_amount': deposit,
          })
          .eq('listing_id', id)
          .select('listing_id')
          .maybeSingle();
      if (!mounted) return;
      if (saved == null) {
        setState(() {
          _saveError = 'You no longer have access to edit this listing.';
        });
      } else {
        setState(() {
          _editingId = null;
          _listings = _load();
        });
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Listing changes saved.')));
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _saveError = 'Could not save the listing. Try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _pickupLocationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_incomingListingId != null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          setState(() => _incomingListingId = null);
        },
        child: ResidentRequestHistory(
          client: widget.client,
          authUserId: widget.userId,
          ownerListingId: _incomingListingId,
          onBack: () => setState(() => _incomingListingId = null),
        ),
      );
    }
    if (_editingId != null) {
      final busy = _saving || _removingBlock || _togglingStatus;
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop || busy) return;
          setState(() => _editingId = null);
        },
        child: Scaffold(
          appBar: ResidentAppBar(
            title: 'Edit listing',
            leading: IconButton(
              icon: const BackButtonIcon(),
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: busy ? null : () => setState(() => _editingId = null),
            ),
          ),
          body: SafeArea(
            child: Column(
              children: [
                if (widget.error case final error?)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: _errorText(context, error),
                  ),
                Expanded(child: _editor(context)),
              ],
            ),
          ),
        ),
      );
    }

    final colors = Theme.of(context).colorScheme;
    const actions = <Widget>[];
    return Scaffold(
      body: Column(
        children: [
          if (widget.error case final error?)
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: _errorText(context, error),
              ),
            ),
          Expanded(
            child: IndexedStack(
              index: _tabIndex,
              children: [
                BrowseBorrowListings(
                  client: widget.client,
                  showBrandHeader: true,
                  appBarActions: actions,
                  isVerified: widget.verificationStatus == 'verified',
                  hasIdDocument: widget.hasIdDocument,
                  onVerifyId: widget.onOpenVerification,
                  onRequestSent: () => _selectTab(1, forceRefresh: true),
                ),
                if (_visitedTabs.contains(1))
                  ResidentRequestHistory(
                    client: widget.client,
                    authUserId: widget.userId,
                    refreshToken: _requestsRefresh,
                    appBarActions: actions,
                    isVerified: widget.verificationStatus == 'verified',
                    hasIdDocument: widget.hasIdDocument,
                    onVerifyId: widget.onOpenVerification,
                    emptyActionLabel: 'Browse tools',
                    onEmptyAction: () => _selectTab(0),
                    onActionCountChanged: (count) =>
                        setState(() => _requestsActionCount = count),
                  )
                else
                  const SizedBox.shrink(),
                if (_visitedTabs.contains(2))
                  ResidentRequestHistory(
                    client: widget.client,
                    authUserId: widget.userId,
                    allIncoming: true,
                    refreshToken: _inboxRefresh,
                    appBarActions: actions,
                    isVerified: widget.verificationStatus == 'verified',
                    hasIdDocument: widget.hasIdDocument,
                    onVerifyId: widget.onOpenVerification,
                    emptyActionLabel: 'View my listings',
                    onEmptyAction: () => _selectTab(3),
                    onActionCountChanged: (count) =>
                        setState(() => _inboxActionCount = count),
                  )
                else
                  const SizedBox.shrink(),
                if (_visitedTabs.contains(3))
                  Scaffold(
                    appBar: ResidentAppBar(
                      title: 'My listings',
                      titleWidget: Row(
                        children: [
                          const ResidentBrandMark(size: 28),
                          const SizedBox(width: HulamSpace.sm),
                          Expanded(
                            child: Text(
                              'My listings',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                        ],
                      ),
                      actions: actions,
                    ),
                    body: SafeArea(child: _listingList()),
                  )
                else
                  const SizedBox.shrink(),
                if (_visitedTabs.contains(4))
                  ResidentProfileTab(
                    client: widget.client,
                    authUserId: widget.userId,
                    verificationStatus: widget.verificationStatus,
                    hasIdDocument: widget.hasIdDocument,
                    verificationNotes: widget.verificationNotes,
                    signingOut: widget.signingOut,
                    onSignOut: widget.onSignOut,
                    onNavigateTab: _selectTab,
                    onOpenVerification: widget.onOpenVerification,
                    onRefreshVerification: widget.onRefreshVerification,
                    refreshToken: _profileRefresh,
                    appBarActions: actions,
                  )
                else
                  const SizedBox.shrink(),
              ],
            ),
          ),
          if (widget.verificationStatus != 'verified')
            Padding(
              padding: const EdgeInsets.fromLTRB(
                HulamSpace.md,
                HulamSpace.xs,
                HulamSpace.md,
                HulamSpace.sm,
              ),
              child: _verificationBanner(context),
            ),
        ],
      ),
      bottomNavigationBar: ResidentBarSurface(
        child: NavigationBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          selectedIndex: _tabIndex,
          onDestinationSelected: _selectTab,
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.explore_outlined),
              selectedIcon: Icon(Icons.explore_rounded),
              label: 'Explore',
            ),
            NavigationDestination(
              icon: Badge.count(
                count: _requestsActionCount,
                isLabelVisible: _requestsActionCount > 0,
                backgroundColor: colors.tertiary,
                textColor: colors.onTertiary,
                child: const Icon(Icons.receipt_long_outlined),
              ),
              selectedIcon: Badge.count(
                count: _requestsActionCount,
                isLabelVisible: _requestsActionCount > 0,
                backgroundColor: colors.tertiary,
                textColor: colors.onTertiary,
                child: const Icon(Icons.receipt_long_rounded),
              ),
              label: 'Requests',
            ),
            NavigationDestination(
              icon: Badge.count(
                count: _inboxActionCount,
                isLabelVisible: _inboxActionCount > 0,
                backgroundColor: colors.tertiary,
                textColor: colors.onTertiary,
                child: const Icon(Icons.inbox_outlined),
              ),
              selectedIcon: Badge.count(
                count: _inboxActionCount,
                isLabelVisible: _inboxActionCount > 0,
                backgroundColor: colors.tertiary,
                textColor: colors.onTertiary,
                child: const Icon(Icons.inbox_rounded),
              ),
              label: 'Inbox',
            ),
            const NavigationDestination(
              icon: Icon(Icons.handyman_outlined),
              selectedIcon: Icon(Icons.handyman_rounded),
              label: 'My listings',
            ),
            const NavigationDestination(
              icon: Icon(Icons.person_outline_rounded),
              selectedIcon: Icon(Icons.person_rounded),
              label: 'Profile',
            ),
          ],
        ),
      ),
    );
  }

  Widget _verificationBanner(BuildContext context) {
    final theme = Theme.of(context);
    final status = HulamStatusColors.of(context);
    final rejected = widget.verificationStatus == 'rejected';
    final tone = rejected ? HulamTone.danger : HulamTone.attention;
    final bg = status.background[tone]!;
    final fg = status.foreground[tone]!;
    final title = rejected
        ? 'Not verified · ID rejected'
        : (widget.hasIdDocument
              ? 'Not verified · Pending admin review'
              : 'Not verified');
    final subtitle = rejected && widget.verificationNotes != null
        ? 'Reason: ${widget.verificationNotes}'
        : (widget.hasIdDocument
              ? 'Your valid ID is under review.'
              : 'Upload any valid ID photo to borrow or list items.');

    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final actionButton = widget.onOpenVerification == null
        ? null
        : TextButton(
            onPressed: widget.onOpenVerification,
            style: TextButton.styleFrom(foregroundColor: fg),
            child: Text(widget.hasIdDocument ? 'Update ID' : 'Upload ID'),
          );

    return Material(
      elevation: 6,
      shadowColor: Colors.black.withValues(alpha: 0.18),
      borderRadius: BorderRadius.circular(HulamRadius.lg),
      color: bg,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(HulamRadius.lg),
          border: Border.all(color: fg.withValues(alpha: 0.28)),
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: HulamSpace.md,
          vertical: HulamSpace.sm + 2,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(
              rejected ? Icons.error_outline : Icons.verified_user_outlined,
              size: 20,
              color: fg,
            ),
            const SizedBox(width: HulamSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: fg,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: textScale >= 1.35 ? 3 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: fg),
                  ),
                  if (textScale >= 1.35 && actionButton != null) actionButton,
                ],
              ),
            ),
            if (textScale < 1.35 && actionButton != null) actionButton,
          ],
        ),
      ),
    );
  }

  Widget _ownerSummaryHeader(BuildContext context, PostgrestList? listings) {
    final busy = widget.signingOut;
    var liveCount = 0;
    var pendingCount = 0;
    var hiddenCount = 0;
    if (listings != null) {
      for (final row in listings) {
        final active = row['listing_status'] != 'inactive';
        final outcome = row['review_outcome'] as String?;
        if (!active) {
          hiddenCount++;
        } else if (outcome == 'pending') {
          pendingCount++;
        } else if (outcome != 'rejected') {
          liveCount++;
        }
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (listings != null && listings.isNotEmpty) ...[
          HulamMetricRow(
            items: [
              HulamMetricItem(
                label: 'Live now',
                value: '$liveCount',
                valueColor: HulamStatusColors.of(context)
                    .foreground[HulamTone.success],
              ),
              HulamMetricItem(
                label: 'In review',
                value: '$pendingCount',
                valueColor: pendingCount > 0
                    ? HulamStatusColors.of(context)
                          .foreground[HulamTone.attention]
                    : null,
              ),
              HulamMetricItem(label: 'Hidden', value: '$hiddenCount'),
            ],
          ),
          const SizedBox(height: HulamSpace.sm),
        ],
        HulamSectionHeader(
          'Your listings',
          trailing: FilledButton.tonalIcon(
            onPressed: busy ? null : _addListing,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(
                horizontal: HulamSpace.md,
                vertical: HulamSpace.sm,
              ),
            ),
            icon: Icon(
              widget.verificationStatus == 'verified'
                  ? Icons.add
                  : Icons.verified_user_outlined,
              size: 18,
            ),
            label: Text(
              widget.verificationStatus == 'verified'
                  ? 'Add listing'
                  : (widget.hasIdDocument ? 'Update ID' : 'Verify ID'),
            ),
          ),
        ),
      ],
    );
  }

  void _retryListings() {
    setState(() {
      _listings = _load();
    });
  }

  Future<void> _reloadListings() async {
    try {
      final fresh = await _load();
      if (!mounted) return;
      setState(() {
        _listings = Future.value(fresh);
      });
    } catch (error, stackTrace) {
      if (!mounted) return;
      setState(() {
        _listings = Future.error(error, stackTrace);
      });
    }
  }

  Widget _listingList() {
    return FutureBuilder<PostgrestList>(
      future: _listings,
      builder: (context, snapshot) {
        final listings = snapshot.hasData ? snapshot.requireData : null;
        final header = Padding(
          padding: const EdgeInsets.fromLTRB(
            HulamSpace.lg,
            HulamSpace.sm,
            HulamSpace.lg,
            0,
          ),
          child: _ownerSummaryHeader(context, listings),
        );
        Widget below(Widget child) => RefreshIndicator(
          onRefresh: _reloadListings,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: HulamSpace.xl),
            children: [header, child],
          ),
        );

        if (snapshot.connectionState != ConnectionState.done) {
          return below(
            const Padding(
              padding: EdgeInsets.all(HulamSpace.xxl),
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        }
        if (snapshot.hasError) {
          final inactive = snapshot.error is _ProfileUnavailable;
          return below(
            HulamStateMessage(
              icon: inactive ? Icons.person_off_outlined : Icons.cloud_off,
              tone: HulamTone.danger,
              title: inactive ? 'Account not active' : null,
              message: inactive
                  ? 'Your HULAM profile is not active. Contact the project owner for access.'
                  : 'Could not load your listings.',
              actionLabel: 'Try again',
              onAction: _retryListings,
            ),
          );
        }

        final items = listings!;
        if (items.isEmpty) {
          final isVerified = widget.verificationStatus == 'verified';
          return below(
            isVerified
                ? HulamStateMessage(
                    icon: Icons.handyman_outlined,
                    title: 'No listings yet',
                    message: 'You have no equipment listings yet. Add a tool your neighbors can borrow or rent.',
                    actionLabel: 'Add listing',
                    onAction: widget.signingOut ? null : _addListing,
                  )
                : HulamStateMessage(
                    icon: Icons.verified_user_outlined,
                    tone: HulamTone.attention,
                    title: 'Verify your Barangay 10 ID first',
                    message: widget.hasIdDocument
                        ? 'Your Barangay 10 ID is under admin review. Once approved, you can list equipment for neighbors.'
                        : 'Upload a clear photo of your Barangay 10 ID before listing equipment for neighbors.',
                    actionLabel: widget.onOpenVerification != null
                        ? (widget.hasIdDocument ? 'Update ID' : 'Upload ID')
                        : null,
                    onAction: widget.signingOut
                        ? null
                        : widget.onOpenVerification,
                  ),
          );
        }
        return RefreshIndicator(
          onRefresh: _reloadListings,
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: HulamSpace.xl),
            itemCount: items.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) return header;
              final listing = items[index - 1];
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: HulamSpace.lg),
                child: HulamFadeSlideIn(
                  index: index,
                  child: _ListingCard(
                    listing: listing,
                    onEdit: widget.signingOut ? null : () => _edit(listing),
                    onRequests: widget.signingOut
                        ? null
                        : () => setState(
                            () => _incomingListingId =
                                listing['listing_id'] as int,
                          ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _editor(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);
    final reviewNotes = _editingReviewNotes?.trim();
    return Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(HulamSpace.lg),
        children: [
          if (_editingReviewOutcome == 'rejected') ...[
            Semantics(
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.all(HulamSpace.md + 2),
                decoration: BoxDecoration(
                  color: status.background[HulamTone.danger],
                  borderRadius: BorderRadius.circular(HulamRadius.lg),
                  border: Border.all(
                    color: status.foreground[HulamTone.danger]!.withValues(
                      alpha: 0.35,
                    ),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 20,
                      color: status.foreground[HulamTone.danger],
                    ),
                    const SizedBox(width: HulamSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Listing rejected by admin',
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: status.foreground[HulamTone.danger],
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: HulamSpace.xs),
                          Text(
                            reviewNotes != null && reviewNotes.isNotEmpty
                                ? reviewNotes
                                : 'Update your details and photos, then let an administrator know for re-review.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: status.foreground[HulamTone.danger],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: HulamSpace.md),
          ] else if (_editingReviewOutcome == 'pending') ...[
            Container(
              padding: const EdgeInsets.all(HulamSpace.md + 2),
              decoration: BoxDecoration(
                color: status.background[HulamTone.attention],
                borderRadius: BorderRadius.circular(HulamRadius.lg),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.schedule,
                    size: 20,
                    color: status.foreground[HulamTone.attention],
                  ),
                  const SizedBox(width: HulamSpace.md),
                  Expanded(
                    child: Text(
                      'Waiting for admin review — this listing stays hidden from Explore until approved.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: status.foreground[HulamTone.attention],
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: HulamSpace.md),
          ],
          Container(
            padding: const EdgeInsets.all(HulamSpace.lg),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(HulamRadius.lg),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Listing details',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: HulamSpace.md),
                TextFormField(
                  initialValue: _name,
                  enabled: !_saving,
                  decoration: const InputDecoration(
                    labelText: 'Equipment name',
                  ),
                  textInputAction: TextInputAction.next,
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter an equipment name.'
                      : null,
                  onSaved: (value) => _name = value!.trim(),
                ),
                const SizedBox(height: HulamSpace.md),
                if (_categories.isNotEmpty) ...[
                  equipmentCategoryDropdownField(
                    key: ValueKey('owner-category-$_editingId'),
                    categories: _categories,
                    categoryId: _categoryId,
                    enabled: !_saving,
                    onChanged: (value) => setState(() => _categoryId = value),
                  ),
                  const SizedBox(height: HulamSpace.md),
                ],
                TextFormField(
                  initialValue: _description,
                  enabled: !_saving,
                  decoration: const InputDecoration(labelText: 'Description'),
                  minLines: 3,
                  maxLines: 6,
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter a description.'
                      : null,
                  onSaved: (value) => _description = value!.trim(),
                ),
                const SizedBox(height: HulamSpace.md),
                TextFormField(
                  controller: _pickupLocationController,
                  enabled: !_saving,
                  decoration: const InputDecoration(
                    labelText: 'Pickup location (optional)',
                    hintText: 'e.g. Purok 3, near Barangay 10 Hall',
                    prefixIcon: Icon(Icons.location_on_outlined),
                  ),
                  textCapitalization: TextCapitalization.sentences,
                  validator: (value) {
                    if ((value?.trim().length ?? 0) > 200) {
                      return 'Keep pickup location under 200 characters.';
                    }
                    return null;
                  },
                  onSaved: (value) => _pickupLocation = value?.trim() ?? '',
                ),
                const SizedBox(height: HulamSpace.md),
                PickupPinField(
                  coordinates: _pickupCoordinates,
                  enabled: !_saving,
                  onChanged: (coords) =>
                      setState(() => _pickupCoordinates = coords),
                  onSuggestedLandmark: (label) {
                    if (_pickupLocationController.text.trim().isEmpty) {
                      setState(() {
                        _pickupLocation = label;
                        _pickupLocationController.text = label;
                      });
                    }
                  },
                ),
                if (_rateUnit case final unit?) ...[
                  const SizedBox(height: HulamSpace.md),
                  TextFormField(
                    initialValue: _rate,
                    enabled: !_saving,
                    decoration: InputDecoration(
                      labelText: 'Rental rate',
                      prefixText: '₱ ',
                      suffixText: '/ $unit',
                      helperText: 'Rate unit: $unit',
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: (value) {
                      final input = value?.trim() ?? '';
                      if (!RegExp(r'^\d{1,10}(\.\d{1,2})?$').hasMatch(input) ||
                          (num.tryParse(input) ?? 0) <= 0) {
                        return 'Enter a positive rate with up to two decimal places.';
                      }
                      return null;
                    },
                    onSaved: (value) => _rate = value!.trim(),
                  ),
                ],
                const SizedBox(height: HulamSpace.md),
                TextFormField(
                  initialValue: _deposit ?? '100',
                  enabled: !_saving,
                  decoration: const InputDecoration(
                    labelText: 'Refundable deposit (₱)',
                    prefixText: '₱ ',
                    helperText: 'Paid via PayMongo GCash (min ₱100).',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  validator: (value) {
                    final input = value?.trim() ?? '';
                    final amount = num.tryParse(input);
                    if (!RegExp(r'^\d{1,10}(\.\d{1,2})?$').hasMatch(input) ||
                        amount == null ||
                        amount < 100) {
                      return 'Enter a deposit of at least ₱100.';
                    }
                    return null;
                  },
                  onSaved: (value) => _deposit = value!.trim(),
                ),
                if (_saveError case final error?) ...[
                  const SizedBox(height: HulamSpace.md),
                  _errorText(context, error),
                ],
                const SizedBox(height: HulamSpace.lg),
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: FilledButton(
                    onPressed:
                        _saving ||
                            _removingBlock ||
                            _togglingStatus ||
                            widget.signingOut
                        ? null
                        : _save,
                    child: Text(_saving ? 'Saving…' : 'Save changes'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: HulamSpace.md),
          Container(
            padding: const EdgeInsets.all(HulamSpace.lg),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(HulamRadius.lg),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                HulamTitleStatusHeader(
                  title: Text(
                    'Listing visibility',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  status: HulamStatusChip(
                    label: _editingStatus == 'inactive' ? 'Hidden' : 'Active',
                    tone: _editingStatus == 'inactive'
                        ? HulamTone.neutral
                        : HulamTone.success,
                    icon: _editingStatus == 'inactive'
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                ),
                const SizedBox(height: HulamSpace.xs),
                Text(
                  _editingStatus == 'inactive'
                      ? 'Hidden listings do not appear in Explore and cannot receive new requests.'
                      : 'Active listings can be browsed in Explore once approved by an admin.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: HulamSpace.md),
                OutlinedButton.icon(
                  onPressed: _saving || _removingBlock || _togglingStatus
                      ? null
                      : _toggleListingVisibility,
                  icon: Icon(
                    _editingStatus == 'inactive'
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 18,
                  ),
                  label: Text(
                    _togglingStatus
                        ? 'Updating…'
                        : _editingStatus == 'inactive'
                        ? 'Make listing active'
                        : 'Hide listing',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: HulamSpace.md),
          Container(
            padding: const EdgeInsets.all(HulamSpace.lg),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(HulamRadius.lg),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: ListingPhotos(
              key: ValueKey(_editingId),
              client: widget.client,
              listingId: _editingId!,
              editable: true,
            ),
          ),
          const SizedBox(height: HulamSpace.md),
          Container(
            padding: const EdgeInsets.all(HulamSpace.lg),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(HulamRadius.lg),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final stackHeader =
                        MediaQuery.textScalerOf(context).scale(1) >= 1.35 ||
                        constraints.maxWidth < 320;
                    final title = Text(
                      'Blocked dates',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    );
                    final action = OutlinedButton.icon(
                      onPressed: _saving || _removingBlock ? null : _addBlock,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: HulamSpace.md,
                          vertical: HulamSpace.sm,
                        ),
                      ),
                      icon: const Icon(Icons.event_busy_outlined, size: 18),
                      label: const Text('Block dates'),
                    );
                    if (stackHeader) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          title,
                          const SizedBox(height: HulamSpace.sm),
                          action,
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: title),
                        const SizedBox(width: HulamSpace.sm),
                        action,
                      ],
                    );
                  },
                ),
                const SizedBox(height: HulamSpace.xs),
                Text(
                  'Approved bookings cannot be blocked over.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: HulamSpace.md),
                if (_blockError case final error?) ...[
                  _errorText(context, error),
                  const SizedBox(height: HulamSpace.sm),
                ],
                FutureBuilder<PostgrestList>(
                  future: _blockedDates,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const LinearProgressIndicator();
                    }
                    if (snapshot.hasError) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _errorText(context, 'Could not load blocked dates.'),
                          TextButton(
                            onPressed: () => setState(
                              () => _blockedDates = _loadBlockedDates(
                                _editingId!,
                              ),
                            ),
                            child: const Text('Retry blocked dates'),
                          ),
                        ],
                      );
                    }
                    final ranges = snapshot.requireData;
                    if (ranges.isEmpty) {
                      return Container(
                        padding: const EdgeInsets.all(HulamSpace.md),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(HulamRadius.md),
                        ),
                        child: Text(
                          'No blocked dates.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      );
                    }
                    final localizations = MaterialLocalizations.of(context);
                    return Container(
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(HulamRadius.md),
                        border: Border.all(
                          color: colors.outlineVariant.withValues(alpha: 0.7),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (index, range) in ranges.indexed) ...[
                            if (index > 0)
                              Divider(
                                height: 1,
                                color: colors.outlineVariant.withValues(
                                  alpha: 0.7,
                                ),
                              ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: HulamSpace.md,
                                vertical: HulamSpace.sm,
                              ),
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  final stackRow =
                                      MediaQuery.textScalerOf(context)
                                              .scale(1) >=
                                          1.35 ||
                                      constraints.maxWidth < 310;
                                  final rangeInfo = Row(
                                    children: [
                                      Icon(
                                        Icons.calendar_today_outlined,
                                        size: 16,
                                        color: colors.onSurfaceVariant,
                                      ),
                                      const SizedBox(width: HulamSpace.sm),
                                      Expanded(
                                        child: Text(
                                          _formatDateRange(
                                            localizations,
                                            range,
                                          ),
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                      ),
                                    ],
                                  );
                                  final removeButton = TextButton(
                                    onPressed:
                                        _removingBlock ||
                                            _saving ||
                                            widget.signingOut
                                        ? null
                                        : () => _confirmBlockRemoval(
                                            range['availability_id'] as int,
                                            _editingId!,
                                          ),
                                    style: TextButton.styleFrom(
                                      foregroundColor: colors.error,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: HulamSpace.sm,
                                      ),
                                    ),
                                    child: const Text('Remove block'),
                                  );
                                  if (stackRow) {
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        rangeInfo,
                                        const SizedBox(height: HulamSpace.xs),
                                        removeButton,
                                      ],
                                    );
                                  }
                                  return Row(
                                    children: [
                                      Expanded(child: rangeInfo),
                                      const SizedBox(width: HulamSpace.sm),
                                      removeButton,
                                    ],
                                  );
                                },
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatDateRange(
    MaterialLocalizations localizations,
    Map<String, dynamic> range,
  ) {
    final rawStart = range['blocked_start_date']?.toString() ?? '';
    final rawEnd = range['blocked_end_date']?.toString() ?? '';
    final start = DateTime.tryParse(rawStart);
    final end = DateTime.tryParse(rawEnd);
    if (start == null || end == null) {
      if (rawStart.isEmpty && rawEnd.isEmpty) return 'Blocked dates';
      return rawStart == rawEnd || rawEnd.isEmpty
          ? rawStart
          : '$rawStart – $rawEnd';
    }
    final firstDay = localizations.formatMediumDate(start);
    return start == end
        ? firstDay
        : '$firstDay – ${localizations.formatMediumDate(end)}';
  }

  Widget _errorText(BuildContext context, String message) =>
      HulamErrorBanner(message: message);
}

class _ProfileUnavailable implements Exception {
  const _ProfileUnavailable();
}

class _ListingCard extends StatelessWidget {
  const _ListingCard({
    required this.listing,
    required this.onEdit,
    required this.onRequests,
  });

  final Map<String, dynamic> listing;
  final VoidCallback? onEdit;
  final VoidCallback? onRequests;

  String get _offerLabel {
    final rate = listing['rental_rate'];
    final deposit = (listing['deposit_amount'] as num?) ?? 100;
    final depStr =
        '₱${deposit.toStringAsFixed(deposit % 1 == 0 ? 0 : 2)} deposit';
    final rent = rate is num
        ? '₱${rate.toStringAsFixed(rate % 1 == 0 ? 0 : 2)}/${listing['rate_unit'] ?? 'day'}'
        : null;
    return switch (listing['offer_type']) {
      'rent' => rent != null ? '$rent · Rent · $depStr' : 'Rent · $depStr',
      'both' =>
        rent != null
            ? '$rent · Borrow or rent · $depStr'
            : 'Borrow or rent · $depStr',
      _ => 'Free to borrow · $depStr',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);
    final name = listing['item_name'] as String;
    final categoryName = (listing['category_name'] as String?)?.trim();
    final metaLabel = categoryName != null && categoryName.isNotEmpty
        ? '$categoryName · $_offerLabel'
        : _offerLabel;
    final active = listing['listing_status'] != 'inactive';
    final reviewOutcome = listing['review_outcome'] as String?;
    final reviewNotes = (listing['review_notes'] as String?)?.trim();
    final (chipLabel, chipTone, chipIcon) = !active
        ? ('Hidden', HulamTone.neutral, Icons.visibility_off_outlined)
        : switch (reviewOutcome) {
            'rejected' => ('Rejected', HulamTone.danger, Icons.error_outline),
            'pending' => (
              'Pending review',
              HulamTone.attention,
              Icons.schedule,
            ),
            _ => ('Live', HulamTone.success, Icons.check_circle_outline),
          };
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onEdit,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                HulamSpace.lg,
                HulamSpace.lg,
                HulamSpace.lg,
                HulamSpace.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HulamTitleStatusHeader(
                    title: Text(
                      name,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    status: HulamStatusChip(
                      label: chipLabel,
                      tone: chipTone,
                      icon: chipIcon,
                    ),
                  ),
                  const SizedBox(height: HulamSpace.xs),
                  Text(
                    metaLabel,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: HulamSpace.xs + 2),
                  Text(
                    listing['description'] as String,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  if (active && reviewOutcome == 'rejected') ...[
                    const SizedBox(height: HulamSpace.sm),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: HulamSpace.md,
                        vertical: HulamSpace.sm,
                      ),
                      decoration: BoxDecoration(
                        color: status.background[HulamTone.danger],
                        borderRadius: BorderRadius.circular(HulamRadius.sm),
                      ),
                      child: Text(
                        reviewNotes != null && reviewNotes.isNotEmpty
                            ? 'Admin note: $reviewNotes'
                            : 'Rejected — tap Edit to review and update.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: status.foreground[HulamTone.danger],
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ] else if (active && reviewOutcome == 'pending') ...[
                    const SizedBox(height: HulamSpace.xs + 2),
                    Text(
                      'Hidden from Explore until admin approves.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Divider(
              height: 1,
              color: colors.outlineVariant.withValues(alpha: 0.65),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                HulamSpace.md,
                HulamSpace.sm,
                HulamSpace.md,
                HulamSpace.md,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final textScale = MediaQuery.textScalerOf(context).scale(1);
                  final stackButtons =
                      textScale >= 1.35 || constraints.maxWidth < 310;
                  final editButton = OutlinedButton.icon(
                    onPressed: onEdit,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: HulamSpace.md,
                        vertical: HulamSpace.sm,
                      ),
                      side: BorderSide(color: colors.outlineVariant),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 17),
                    label: const Text('Edit'),
                  );
                  final requestsButton = FilledButton.tonalIcon(
                    onPressed: onRequests,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: HulamSpace.md,
                        vertical: HulamSpace.sm,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.inbox_outlined, size: 17),
                    label: Text(
                      'Incoming requests',
                      maxLines: stackButtons ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                  if (stackButtons) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        requestsButton,
                        const SizedBox(height: HulamSpace.sm),
                        editButton,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      editButton,
                      const SizedBox(width: HulamSpace.sm),
                      Expanded(child: requestsButton),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
