import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'resident_app_bar.dart';
import 'hulam_floating_nav_bar.dart';
import 'hulam_onboarding_tour.dart';
import 'hulam_push.dart';
import 'listing_photos.dart';
import 'pickup_map.dart';
import 'resident_booking_chat.dart';
import 'resident_borrower_indicators.dart';
import 'resident_borrowing.dart';
import 'resident_date_offer.dart';
import 'resident_listing_schedule.dart';
import 'resident_notifications.dart';
import 'resident_profile.dart';
import 'resident_request_history.dart';
import 'resident_theme.dart';
import 'resident_ui.dart';
import 'hulam_skeleton.dart';

enum _OwnerListingFilter { all, live, pending, hidden, rejected }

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
  int _tabIndex =
      0; // 0 = Explore, 1 = Requests, 2 = Inbox, 3 = My listings, 4 = Profile
  HulamRoleMode _roleMode = HulamRoleMode.borrowing;
  String? _residentName;
  final Set<int> _visitedTabs = {0, 1, 2};
  int _requestsActionCount = 0;
  int _requestsActiveCount = 0;
  int _inboxActionCount = 0;
  int _requestsRefresh = 0;
  int _inboxRefresh = 0;
  int _profileRefresh = 0;
  String _editingStatus = 'active';
  String? _blockError;
  _OwnerListingFilter _listingFilter = _OwnerListingFilter.all;
  final _exploreScrollController = ScrollController();
  final _tourSearchKey = GlobalKey();
  final _tourFiltersKey = GlobalKey();
  final _tourRoleSwitchKey = GlobalKey();
  final _tourNavBarKey = GlobalKey();
  bool _tourActive = false;
  int _tourCheckGeneration = 0;
  int _unreadNotificationsCount = 0;
  Timer? _notificationsPollTimer;
  StreamSubscription<Map<String, dynamic>>? _pushTapSub;
  StreamSubscription<void>? _pushReceivedSub;

  _OwnerListingFilter _listingBucket(Map<String, dynamic> row) {
    final active = row['listing_status'] != 'inactive';
    final outcome = row['review_outcome'] as String?;
    if (!active) return _OwnerListingFilter.hidden;
    if (outcome == 'rejected') return _OwnerListingFilter.rejected;
    if (outcome == 'pending') return _OwnerListingFilter.pending;
    return _OwnerListingFilter.live;
  }

  @override
  void initState() {
    super.initState();
    _loadResidentGreetingName();
    _maybeStartFirstRunTour();
    _refreshUnreadNotifications();
    _notificationsPollTimer = Timer.periodic(
      const Duration(seconds: 45),
      (_) => _refreshUnreadNotifications(),
    );
    _listenForPush();
  }

  void _listenForPush() {
    final push = HulamPush.instance;
    unawaited(push.registerForSignedInUser(widget.client));
    _pushReceivedSub = push.received.listen(
      (_) => _refreshUnreadNotifications(),
    );
    _pushTapSub = push.taps.listen(_handlePushTap);
    final pending = push.takePendingTap();
    if (pending != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handlePushTap(pending);
      });
    }
  }

  /// Opens the screen a tapped system notification points to, or the
  /// notification center when it carries no quick action.
  Future<void> _handlePushTap(Map<String, dynamic> data) async {
    final item = residentNotificationFromPushData(data);
    final actionType = item?.actionType;
    if (item == null || actionType == null || actionType.isEmpty) {
      await _openNotifications();
      return;
    }
    unawaited(
      markResidentNotificationRead(
        widget.client,
        notificationId: item.notificationId,
      ).catchError((Object _) {}),
    );
    await _handleNotificationAction(item, actionType);
    if (mounted) _refreshUnreadNotifications();
  }

  @override
  void didUpdateWidget(covariant ResidentOwnerListings oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) {
      _maybeStartFirstRunTour();
      _refreshUnreadNotifications();
    }
  }

  Future<void> _maybeStartFirstRunTour() async {
    final gen = ++_tourCheckGeneration;
    final uid = widget.userId;
    final seen = await hasCompletedHulamOnboardingTour(uid);
    if (seen || !mounted || gen != _tourCheckGeneration) return;
    if (_editingId != null ||
        _incomingListingId != null ||
        _tabIndex != 0 ||
        _roleMode != HulamRoleMode.borrowing) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || gen != _tourCheckGeneration) return;
      setState(() => _tourActive = true);
    });
  }

  void _startOnboardingTour() {
    setState(() {
      _editingId = null;
      _incomingListingId = null;
      _roleMode = HulamRoleMode.borrowing;
      _tabIndex = 0;
      _visitedTabs.add(0);
    });
    if (_exploreScrollController.hasClients &&
        _exploreScrollController.offset > 0) {
      _exploreScrollController.jumpTo(0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _tourActive = true);
    });
  }

  void _finishOnboardingTour() {
    if (!_tourActive) return;
    setState(() => _tourActive = false);
    markHulamOnboardingTourCompleted(widget.userId);
  }

  List<HulamTourStep> _onboardingTourSteps() => [
    HulamTourStep(
      targetKey: _tourSearchKey,
      spotlightRadius: HulamRadius.pill,
      icon: Icons.search_rounded,
      title: 'Search & pick your dates',
      description: 'Look up tools in Barangay 10 by name, or tap the calendar button to check availability for the days you need.',
    ),
    HulamTourStep(
      targetKey: _tourFiltersKey,
      spotlightRadius: HulamRadius.lg,
      icon: Icons.tune_rounded,
      title: 'Filter free borrows & rentals',
      description: 'Switch between Free neighborhood borrows and daily Rentals, use quick date chips, or filter by category.',
    ),
    HulamTourStep(
      targetKey: _tourRoleSwitchKey,
      spotlightRadius: HulamRadius.pill,
      icon: Icons.swap_horiz_rounded,
      title: 'Borrow or lend anytime',
      description: 'Stay in Borrowing to find tools, or switch to Lending to list your own equipment and manage incoming requests.',
    ),
    HulamTourStep(
      targetKey: _tourNavBarKey,
      spotlightRadius: HulamRadius.pill,
      icon: Icons.explore_outlined,
      title: 'Track requests & your profile',
      description: 'Use Explore to browse, Requests to follow approvals and handovers, and Profile for ID verification, wallet, and help.',
    ),
  ];

  Future<void> _loadResidentGreetingName() async {
    try {
      final metaName =
          widget.client.auth.currentUser?.userMetadata?['full_name'] as String?;
      if (metaName != null && metaName.trim().isNotEmpty && mounted) {
        setState(() => _residentName = metaName.trim());
      }
      final row = await widget.client
          .from('user_accounts')
          .select('full_name')
          .eq('auth_user_id', widget.userId)
          .maybeSingle();
      final dbName = (row?['full_name'] as String?)?.trim();
      if (dbName != null && dbName.isNotEmpty && mounted) {
        setState(() => _residentName = dbName);
      }
    } catch (_) {
      // Greeting falls back cleanly to "neighbor" when profile name is unavailable.
    }
  }

  void _setRoleMode(HulamRoleMode mode) {
    if (_roleMode == mode) return;
    setState(() {
      _roleMode = mode;
      if (mode == HulamRoleMode.borrowing) {
        if (_tabIndex != 4) {
          _tabIndex = 0;
          _visitedTabs.add(0);
        }
      } else {
        if (_tabIndex != 4) {
          final alreadyVisited = _visitedTabs.contains(2);
          _visitedTabs.add(2);
          _tabIndex = 2;
          if (alreadyVisited) _inboxRefresh++;
        }
      }
    });
  }

  void _selectTab(int index, {bool forceRefresh = false}) {
    setState(() {
      final alreadyVisited = _visitedTabs.contains(index);
      _visitedTabs.add(index);
      _tabIndex = index;
      if (index == 0 || index == 1) {
        _roleMode = HulamRoleMode.borrowing;
      } else if (index == 2 || index == 3) {
        _roleMode = HulamRoleMode.lending;
      }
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

    final applicantsByListing = <int, List<ListingApplicantScheduleItem>>{};
    try {
      final scheduleRows = await widget.client.rpc<PostgrestList>(
        'owner_listing_applicants_and_schedule',
      );
      for (final row in scheduleRows) {
        final item = ListingApplicantScheduleItem.fromRow(row);
        if (item != null) {
          applicantsByListing.putIfAbsent(item.listingId, () => []).add(item);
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
          'applicants':
              applicantsByListing[row['listing_id']] ??
              const <ListingApplicantScheduleItem>[],
          if (reviewsByListing[row['listing_id']] case final review?) ...{
            'review_outcome': review['review_outcome'],
            'review_notes': review['notes'],
          },
        },
    ];
  }

  Future<void> _refreshUnreadNotifications() async {
    final count = await fetchUnreadNotificationCount(widget.client);
    if (!mounted || count == _unreadNotificationsCount) return;
    setState(() => _unreadNotificationsCount = count);
  }

  Future<void> _openNotifications() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ResidentNotificationsScreen(
          client: widget.client,
          onAction: _handleNotificationAction,
        ),
      ),
    );
    if (!mounted) return;
    _refreshUnreadNotifications();
  }

  Future<void> _handleNotificationAction(
    ResidentNotificationItem item,
    String actionType,
  ) async {
    switch (actionType) {
      case 'auto_arrange_dates':
      case 'open_schedule':
        final listingId = item.listingId;
        if (listingId != null) {
          await Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => ListingScheduleCalendarScreen(
                client: widget.client,
                listingId: listingId,
                listingName: item.listingName ?? 'Equipment schedule',
                openAutoAssignOnLoad: actionType == 'auto_arrange_dates',
              ),
            ),
          );
          if (!mounted) return;
          _reloadListings();
        } else {
          _selectTab(3, forceRefresh: true);
        }
      case 'open_chat':
        final requestId = item.requestId;
        if (requestId != null) {
          await Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => BookingChatScreen(
                client: widget.client,
                requestId: requestId,
                itemTitle: item.listingName ?? 'Booking chat',
                listingId: item.listingId,
                counterpartName: item.counterpartName,
              ),
            ),
          );
        } else {
          _selectTab(1, forceRefresh: true);
        }
      case 'open_listing':
        _selectTab(3, forceRefresh: true);
      case 'open_inbox':
        _selectTab(2, forceRefresh: true);
      case 'open_requests':
        _selectTab(1, forceRefresh: true);
      case 'open_profile':
        _selectTab(4, forceRefresh: true);
      case 'open_explore':
      case 'request_new_dates':
        _selectTab(0);
      case 'respond_date_offer':
        final offerId = item.offerId;
        if (offerId == null) {
          _selectTab(1, forceRefresh: true);
          return;
        }
        final accepted = await showDateOfferSheet(
          context,
          client: widget.client,
          offerId: offerId,
        );
        if (!mounted) return;
        if (accepted != null) _selectTab(1, forceRefresh: true);
      case 'open_verification':
        if (widget.onOpenVerification case final openVerification?) {
          openVerification();
        } else {
          _selectTab(4, forceRefresh: true);
        }
    }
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
        content: Text(
          'Listing created. Neighbors can see it once an admin approves it.',
        ),
      ),
    );
  }

  Future<void> _openSchedule(Map<String, dynamic> listing) async {
    final listingId = listing['listing_id'] as int;
    final listingName = listing['item_name'] as String;
    final initial =
        (listing['applicants'] as List<ListingApplicantScheduleItem>?) ??
        const [];
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ListingScheduleCalendarScreen(
          client: widget.client,
          listingId: listingId,
          listingName: listingName,
          initialItems: initial,
        ),
      ),
    );
    if (!mounted) return;
    _reloadListings();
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
    _notificationsPollTimer?.cancel();
    _pushTapSub?.cancel();
    _pushReceivedSub?.cancel();
    _exploreScrollController.dispose();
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

    final actions = <Widget>[
      ResidentNotificationBellButton(
        unreadCount: _unreadNotificationsCount,
        onPressed: _openNotifications,
      ),
    ];
    final navClearance =
        HulamFloatingNavBar.barHeight +
        HulamFloatingNavBar.bottomMargin +
        MediaQuery.paddingOf(context).bottom +
        HulamSpace.sm;
    final borrowerBadgeCount = _requestsActionCount > 0
        ? _requestsActionCount
        : _requestsActiveCount;
    final compactModeAction = Padding(
      padding: const EdgeInsets.only(right: HulamSpace.xs),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 168),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: HulamRoleModeSwitch(
              mode: _roleMode,
              onChanged: _setRoleMode,
              borrowingBadgeCount: borrowerBadgeCount,
              lendingBadgeCount: _inboxActionCount,
              compact: true,
            ),
          ),
        ),
      ),
    );
    final headerActionsWithMode = [compactModeAction, ...actions];
    final isBorrowing = _roleMode == HulamRoleMode.borrowing;
    final visibleTabIndices = isBorrowing ? const [0, 1, 4] : const [2, 3, 4];
    final navSelectedIndex = visibleTabIndices.indexOf(_tabIndex).clamp(0, 2);

    final scaffold = Scaffold(
      extendBody: true,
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
            child: HulamAnimatedTabStack(
              index: _tabIndex,
              children: [
                BrowseBorrowListings(
                  client: widget.client,
                  showBrandHeader: true,
                  appBarActions: actions,
                  isVerified: widget.verificationStatus == 'verified',
                  hasIdDocument: widget.hasIdDocument,
                  onVerifyId: widget.onOpenVerification,
                  greetingName: _residentName,
                  roleMode: _roleMode,
                  onRoleModeChanged: _setRoleMode,
                  lendingBadgeCount: _inboxActionCount,
                  activeRequestsCount: _requestsActiveCount,
                  onOpenRequests: () => _selectTab(1),
                  onRequestSent: () => _selectTab(1, forceRefresh: true),
                  scrollController: _exploreScrollController,
                  onShowGuide: _startOnboardingTour,
                  searchBarKey: _tourSearchKey,
                  filterBarKey: _tourFiltersKey,
                  roleModeSwitchKey: _tourRoleSwitchKey,
                ),
                if (_visitedTabs.contains(1))
                  ResidentRequestHistory(
                    client: widget.client,
                    authUserId: widget.userId,
                    refreshToken: _requestsRefresh,
                    appBarActions: headerActionsWithMode,
                    isVerified: widget.verificationStatus == 'verified',
                    hasIdDocument: widget.hasIdDocument,
                    onVerifyId: widget.onOpenVerification,
                    emptyActionLabel: 'Browse tools',
                    onEmptyAction: () => _selectTab(0),
                    onActionCountChanged: (count) =>
                        setState(() => _requestsActionCount = count),
                    onActiveCountChanged: (count) =>
                        setState(() => _requestsActiveCount = count),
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
                    greetingName: _residentName,
                    roleMode: _roleMode,
                    onRoleModeChanged: _setRoleMode,
                    borrowingBadgeCount: borrowerBadgeCount,
                    onAddListing: widget.signingOut ? null : _addListing,
                    onShowGuide: _startOnboardingTour,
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
                      actions: headerActionsWithMode,
                    ),
                    body: SafeArea(bottom: false, child: _listingList()),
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
                    onReplayGuide: _startOnboardingTour,
                    onDisplayNameChanged: (name) {
                      if (mounted) setState(() => _residentName = name);
                    },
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
              padding: EdgeInsets.fromLTRB(
                HulamSpace.md,
                HulamSpace.xs,
                HulamSpace.md,
                navClearance,
              ),
              child: _verificationBanner(context),
            ),
        ],
      ),
      bottomNavigationBar: HulamFloatingNavBar(
        pillKey: _tourNavBarKey,
        selectedIndex: navSelectedIndex,
        onDestinationSelected: (i) => _selectTab(visibleTabIndices[i]),
        destinations: isBorrowing
            ? [
                const HulamNavDestination(
                  icon: Icons.explore_outlined,
                  selectedIcon: Icons.explore_rounded,
                  label: 'Explore',
                ),
                HulamNavDestination(
                  icon: Icons.receipt_long_outlined,
                  selectedIcon: Icons.receipt_long_rounded,
                  label: 'Requests',
                  badgeCount: borrowerBadgeCount,
                ),
                const HulamNavDestination(
                  icon: Icons.person_outline_rounded,
                  selectedIcon: Icons.person_rounded,
                  label: 'Profile',
                ),
              ]
            : [
                HulamNavDestination(
                  icon: Icons.inbox_outlined,
                  selectedIcon: Icons.inbox_rounded,
                  label: 'Inbox',
                  badgeCount: _inboxActionCount,
                ),
                const HulamNavDestination(
                  icon: Icons.handyman_outlined,
                  selectedIcon: Icons.handyman_rounded,
                  label: 'My listings',
                ),
                const HulamNavDestination(
                  icon: Icons.person_outline_rounded,
                  selectedIcon: Icons.person_rounded,
                  label: 'Profile',
                ),
              ],
      ),
    );
    return PopScope(
      canPop: !_tourActive,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _tourActive) {
          _finishOnboardingTour();
        }
      },
      child: Stack(
        children: [
          scaffold,
          if (_tourActive)
            HulamSpotlightTourOverlay(
              steps: _onboardingTourSteps(),
              onComplete: _finishOnboardingTour,
              onSkip: _finishOnboardingTour,
            ),
        ],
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
    var rejectedCount = 0;
    if (listings != null) {
      for (final row in listings) {
        switch (_listingBucket(row)) {
          case _OwnerListingFilter.live:
            liveCount++;
          case _OwnerListingFilter.pending:
            pendingCount++;
          case _OwnerListingFilter.hidden:
            hiddenCount++;
          case _OwnerListingFilter.rejected:
            rejectedCount++;
          case _OwnerListingFilter.all:
            break;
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
                onTap: () =>
                    setState(() => _listingFilter = _OwnerListingFilter.live),
              ),
              HulamMetricItem(
                label: 'In review',
                value: '$pendingCount',
                valueColor: pendingCount > 0
                    ? HulamStatusColors.of(context)
                          .foreground[HulamTone.attention]
                    : null,
                onTap: () => setState(
                  () => _listingFilter = _OwnerListingFilter.pending,
                ),
              ),
              HulamMetricItem(
                label: 'Hidden',
                value: '$hiddenCount',
                onTap: () =>
                    setState(() => _listingFilter = _OwnerListingFilter.hidden),
              ),
            ],
          ),
          const SizedBox(height: HulamSpace.sm),
        ],
        HulamSectionHeader(
          'Your listings',
          trailing: FilledButton.icon(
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
        if (listings != null && listings.isNotEmpty) ...[
          HulamSegmentedNav<_OwnerListingFilter>(
            selected: _listingFilter,
            onChanged: (next) => setState(() => _listingFilter = next),
            segments: [
              HulamNavSegment(
                value: _OwnerListingFilter.all,
                label: 'All',
                count: listings.length,
                semanticLabel: 'All (${listings.length})',
              ),
              HulamNavSegment(
                value: _OwnerListingFilter.live,
                label: 'Live',
                count: liveCount,
                semanticLabel: 'Live ($liveCount)',
              ),
              HulamNavSegment(
                value: _OwnerListingFilter.pending,
                label: 'Review',
                count: pendingCount,
                semanticLabel: 'In review ($pendingCount)',
              ),
              HulamNavSegment(
                value: _OwnerListingFilter.hidden,
                label: 'Hidden',
                count: hiddenCount,
                semanticLabel: 'Hidden ($hiddenCount)',
              ),
            ],
          ),
          if (rejectedCount > 0 ||
              _listingFilter == _OwnerListingFilter.rejected) ...[
            const SizedBox(height: HulamSpace.xs),
            HulamFilterBar(
              children: [
                HulamFilterChip(
                  label: 'Rejected ($rejectedCount)',
                  icon: Icons.error_outline,
                  selected: _listingFilter == _OwnerListingFilter.rejected,
                  isEmpty: rejectedCount == 0,
                  onTap: () => setState(
                    () => _listingFilter = _OwnerListingFilter.rejected,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: HulamSpace.sm),
        ],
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
        final bottomPad = HulamFloatingNavBar.scrollClearance(context);
        Widget below(Widget child) => RefreshIndicator(
          onRefresh: _reloadListings,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.only(bottom: bottomPad),
            children: [header, child],
          ),
        );

        if (snapshot.connectionState != ConnectionState.done) {
          return below(
            const HulamSkeletonList(
              label: 'Loading your listings',
              count: 3,
              scrollable: false,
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
        final filteredItems = _listingFilter == _OwnerListingFilter.all
            ? items
            : [
                for (final row in items)
                  if (_listingBucket(row) == _listingFilter) row,
              ];
        if (filteredItems.isEmpty) {
          return below(
            HulamStateMessage(
              icon: Icons.filter_list_off,
              title: 'No matching listings',
              message: 'No listings in this view.',
              actionLabel: 'Show all',
              onAction: () =>
                  setState(() => _listingFilter = _OwnerListingFilter.all),
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: _reloadListings,
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.only(bottom: bottomPad),
            itemCount: filteredItems.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) return header;
              final listing = filteredItems[index - 1];
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: HulamSpace.lg),
                child: HulamFadeSlideIn(
                  index: index,
                  child: _ListingCard(
                    listing: listing,
                    client: widget.client,
                    applicants:
                        (listing['applicants']
                            as List<ListingApplicantScheduleItem>?) ??
                        const [],
                    onEdit: widget.signingOut ? null : () => _edit(listing),
                    onSchedule: widget.signingOut
                        ? null
                        : () => _openSchedule(listing),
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
                    helperMaxLines: 2,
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
                      return const HulamSkeletonList(
                        style: HulamSkeletonStyle.row,
                        count: 2,
                        label: 'Loading blocked dates',
                        padding: EdgeInsets.zero,
                        scrollable: false,
                      );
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
    required this.client,
    required this.applicants,
    required this.onEdit,
    required this.onSchedule,
    required this.onRequests,
  });

  final Map<String, dynamic> listing;
  final SupabaseClient client;
  final List<ListingApplicantScheduleItem> applicants;
  final VoidCallback? onEdit;
  final VoidCallback? onSchedule;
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
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      HulamListingThumbnail(
                        client: client,
                        listingId: listing['listing_id'] as int?,
                        size: 56,
                      ),
                      const SizedBox(width: HulamSpace.md),
                      Expanded(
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
                            const SizedBox(height: HulamSpace.xs),
                            Text(
                              listing['description'] as String,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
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
                  if (applicants.isNotEmpty) ...[
                    const SizedBox(height: HulamSpace.md),
                    _RecentApplicantsStrip(
                      client: client,
                      applicants: applicants,
                      onOpenSchedule: onSchedule,
                      onOpenRequests: onRequests,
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
                      textScale >= 1.35 || constraints.maxWidth < 330;
                  final editButton = OutlinedButton.icon(
                    onPressed: onEdit,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 42),
                      padding: const EdgeInsets.symmetric(
                        horizontal: HulamSpace.md,
                        vertical: HulamSpace.xs + 2,
                      ),
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('Edit'),
                  );
                  final scheduleButton = OutlinedButton.icon(
                    onPressed: onSchedule,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 42),
                      padding: const EdgeInsets.symmetric(
                        horizontal: HulamSpace.md,
                        vertical: HulamSpace.xs + 2,
                      ),
                    ),
                    icon: const Icon(Icons.calendar_month_outlined, size: 16),
                    label: const Text('Schedule'),
                  );
                  final requestsButton = FilledButton.tonalIcon(
                    onPressed: onRequests,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 42),
                      padding: const EdgeInsets.symmetric(
                        horizontal: HulamSpace.md,
                        vertical: HulamSpace.xs + 2,
                      ),
                    ),
                    icon: const Icon(Icons.inbox_outlined, size: 16),
                    label: Text(
                      'Incoming requests',
                      maxLines: stackButtons ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      requestsButton,
                      const SizedBox(height: HulamSpace.xs + 2),
                      Row(
                        children: [
                          Expanded(child: editButton),
                          const SizedBox(width: HulamSpace.sm),
                          Expanded(child: scheduleButton),
                        ],
                      ),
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

class _RecentApplicantsStrip extends StatelessWidget {
  const _RecentApplicantsStrip({
    required this.client,
    required this.applicants,
    this.onOpenSchedule,
    this.onOpenRequests,
  });

  final SupabaseClient client;
  final List<ListingApplicantScheduleItem> applicants;
  final VoidCallback? onOpenSchedule;
  final VoidCallback? onOpenRequests;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);

    // Prioritize pending applicants ("applying to borrow"), then recent approved.
    final pending = applicants.where((a) => a.isPending).toList();
    final source = pending.isNotEmpty ? pending : applicants;
    final visible = source.take(3).toList();
    final overflowCount = source.length - visible.length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(HulamSpace.sm + 2),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(HulamRadius.md),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.people_outline_rounded,
                size: 15,
                color: colors.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  pending.isNotEmpty
                      ? 'Recent applying to borrow (${pending.length})'
                      : 'Scheduled borrowers (${applicants.length})',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.onSurface,
                  ),
                ),
              ),
              if (overflowCount > 0)
                GestureDetector(
                  onTap: onOpenRequests,
                  child: Text(
                    '+$overflowCount more',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: HulamSpace.xs + 2),
          for (var i = 0; i < visible.length; i++) ...[
            if (i > 0)
              Divider(
                height: 12,
                color: colors.outlineVariant.withValues(alpha: 0.45),
              ),
            InkWell(
              onTap: onOpenSchedule ?? onOpenRequests,
              borderRadius: BorderRadius.circular(HulamRadius.sm),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    BorrowerAvatar(
                      name: visible[i].requesterName,
                      client: client,
                      avatarPath: visible[i].requesterAvatarPath,
                      size: 30,
                      borderColor: visible[i].isApproved
                          ? status.foreground[HulamTone.success]
                          : status.foreground[HulamTone.attention],
                      borderWidth: 1.5,
                    ),
                    const SizedBox(width: HulamSpace.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            visible[i].requesterName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            formatShortDateRange(
                              visible[i].startDate,
                              visible[i].endDate,
                            ),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: HulamSpace.xs),
                    BorrowerTrustBadge(
                      summary: visible[i].trustSummary,
                      compact: true,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
