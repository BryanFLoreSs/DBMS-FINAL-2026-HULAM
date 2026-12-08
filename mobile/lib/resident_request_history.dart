import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'hulam_formatters.dart';
import 'listing_photos.dart';
import 'resident_app_bar.dart';
import 'resident_borrower_indicators.dart';
import 'resident_dashboard.dart';
import 'resident_handover_pass.dart';
import 'hulam_floating_nav_bar.dart';
import 'resident_theme.dart';
import 'resident_ui.dart';

enum _ActivityQueueTab { all, yourTurn, waiting, overdue, unpaid, history }

class ResidentRequestHistory extends StatefulWidget {
  const ResidentRequestHistory({
    super.key,
    required this.client,
    required this.authUserId,
    this.onBack,
    this.ownerListingId,
    this.allIncoming = false,
    this.appBarActions,
    this.refreshToken = 0,
    this.isVerified = true,
    this.hasIdDocument = true,
    this.onVerifyId,
    this.onEmptyAction,
    this.emptyActionLabel,
    this.onActionCountChanged,
    this.greetingName,
    this.roleMode = HulamRoleMode.lending,
    this.onRoleModeChanged,
    this.borrowingBadgeCount = 0,
    this.onAddListing,
    this.onActiveCountChanged,
  });

  final SupabaseClient client;
  final String authUserId;
  final VoidCallback? onBack;
  final int? ownerListingId;
  final bool allIncoming;
  final List<Widget>? appBarActions;
  final int refreshToken;
  final bool isVerified;
  final bool hasIdDocument;
  final VoidCallback? onVerifyId;
  final VoidCallback? onEmptyAction;
  final String? emptyActionLabel;
  final ValueChanged<int>? onActionCountChanged;
  final String? greetingName;
  final HulamRoleMode roleMode;
  final ValueChanged<HulamRoleMode>? onRoleModeChanged;
  final int borrowingBadgeCount;
  final VoidCallback? onAddListing;
  final ValueChanged<int>? onActiveCountChanged;

  @override
  State<ResidentRequestHistory> createState() => _ResidentRequestHistoryState();
}

class _ResidentRequestHistoryState extends State<ResidentRequestHistory> {
  late Future<PostgrestList> _requests = _load();
  PostgrestList? _lastRows;
  static const _pageSize = 50;
  final List<int?> _pageStarts = [null];
  final TextEditingController _search = TextEditingController();
  String _searchQuery = '';
  bool _declining = false;
  _ActivityQueueTab _tab = _ActivityQueueTab.all;
  int? _lastReportedActionCount;
  int? _lastReportedActiveCount;

  bool get _isOwnerView => widget.allIncoming || widget.ownerListingId != null;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ResidentRequestHistory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshToken != oldWidget.refreshToken) {
      _pageStarts
        ..clear()
        ..add(null);
      _reload();
    }
  }

  Future<void> _reload() async {
    if (_lastRows == null) {
      final requests = _load();
      setState(() {
        _requests = requests;
      });
      try {
        await requests;
      } catch (_) {
        // The FutureBuilder displays the error and retry action.
      }
      return;
    }
    try {
      final fresh = await _load();
      if (!mounted) return;
      setState(() {
        _lastRows = fresh;
        _requests = Future<PostgrestList>.value(fresh);
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not refresh requests. Try again.')),
      );
    }
  }

  void _changePage({int? after}) {
    setState(() {
      if (after == null) {
        _pageStarts.removeLast();
      } else {
        _pageStarts.add(after);
      }
      _lastRows = null;
      _requests = _load();
    });
  }

  Future<PostgrestList> _load() async {
    final after = _pageStarts.last;
    final ownerListingId = widget.ownerListingId;
    int? residentId;
    if (ownerListingId == null) {
      final profile = await widget.client
          .from('user_accounts')
          .select('user_id')
          .eq('auth_user_id', widget.authUserId)
          .eq('account_role', 'resident')
          .eq('account_status', 'active')
          .single();
      residentId = profile['user_id'] as int;
    }

    final query = widget.client
        .from('equipment_requests')
        .select(kHandoverRequestSelect);
    final filtered = ownerListingId != null
        ? query.eq('listing_id', ownerListingId)
        : widget.allIncoming
        ? query.neq('requester_id', residentId!)
        : query.eq('requester_id', residentId!);
    final page = after == null ? filtered : filtered.lt('request_id', after);
    final pageRows = await page
        .order('request_id', ascending: false)
        .limit(_pageSize + 1);

    final ids = [
      for (final row in pageRows)
        if (row['request_id'] is int) row['request_id'] as int,
    ];
    final namesByRequest = <int, String>{};
    final ratingsByRequest = <int, Map<String, dynamic>>{};
    if (ids.isNotEmpty) {
      try {
        final names = await widget.client.rpc<PostgrestList>(
          'booking_counterpart_names',
          params: {'target_request_ids': ids},
        );
        for (final entry in names) {
          final reqId = entry['request_id'];
          final name = entry['counterpart_name'];
          if (reqId is int && name is String && name.trim().isNotEmpty) {
            namesByRequest[reqId] = name.trim();
          }
        }
      } catch (_) {
        // Graceful fallback when an environment or test mock omits the RPC.
      }
      try {
        final ratings = await widget.client.rpc<PostgrestList>(
          'booking_borrower_ratings',
          params: {'target_request_ids': ids},
        );
        for (final entry in ratings) {
          final reqId = entry['request_id'];
          if (reqId is int) {
            ratingsByRequest[reqId] = entry;
          }
        }
      } catch (_) {
        // Graceful fallback when an environment or test mock omits the RPC.
      }
    }

    final result = <Map<String, dynamic>>[
      for (final row in pageRows)
        {
          ...Map<String, dynamic>.of(row),
          if (namesByRequest[row['request_id']] case final String name)
            'counterpart_name': name,
          if (ratingsByRequest[row['request_id']]
              case final Map<String, dynamic> rating) ...{
            'borrower_avg_rating': rating['borrower_avg_rating'],
            'borrower_rating_count': rating['borrower_rating_count'],
            'booking_rating': rating['booking_rating'],
          },
        },
    ];
    _lastRows = result;
    return result;
  }

  Future<void> _openPass(HandoverPassData data) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ResidentHandoverPassScreen(
          client: widget.client,
          initialData: data,
        ),
      ),
    );
    if (changed == true && mounted) {
      await _reload();
    }
  }

  String _formatDateRange(
    MaterialLocalizations localizations,
    String startDate,
    String endDate,
  ) {
    final parsedStart = DateTime.tryParse(startDate);
    final start = parsedStart != null
        ? localizations.formatMediumDate(parsedStart)
        : startDate;
    if (startDate == endDate) return start;
    final parsedEnd = DateTime.tryParse(endDate);
    final end = parsedEnd != null
        ? localizations.formatMediumDate(parsedEnd)
        : endDate;
    return '$start – $end';
  }

  bool _matchesSearch(HandoverPassData item, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final title = item.displayTitle.toLowerCase();
    final ref = item.reference.toLowerCase();
    final id = '${item.requestId}';
    final counterpart = (item.counterpartName ?? '').toLowerCase();
    final status = item.statusLabel.toLowerCase();
    final overdueToken = item.isOverdue ? 'overdue' : '';
    final paymentToken = item.paymentStatus == 'paid'
        ? 'paid paymongo'
        : item.canPayViaPaymongo
        ? 'unpaid paymongo due'
        : '';
    return title.contains(q) ||
        ref.contains(q) ||
        id == q ||
        '#$id' == q ||
        counterpart.contains(q) ||
        status.contains(q) ||
        overdueToken.contains(q) ||
        paymentToken.contains(q);
  }

  Future<void> _confirmRequestRpc({
    required int requestId,
    required String title,
    required String content,
    required String confirmLabel,
    required String rpcName,
    required String successMessage,
    required String errorMessage,
  }) async {
    if (_declining) return;
    setState(() => _declining = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(content),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep request'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(confirmLabel),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      await widget.client.rpc(
        rpcName,
        params: {'target_request_id': requestId},
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(successMessage)));
      await _reload();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(errorMessage)));
      await _reload();
    } finally {
      if (mounted) setState(() => _declining = false);
    }
  }

  Future<void> _decline(HandoverPassData item) {
    final loc = MaterialLocalizations.of(context);
    final range = _formatDateRange(loc, item.startDate, item.endDate);
    final requester = item.counterpartName?.trim();
    final requesterPart = (requester != null && requester.isNotEmpty)
        ? "$requester's request for "
        : 'this request for ';
    return _confirmRequestRpc(
      requestId: item.requestId,
      title: 'Decline this request?',
      content: 'Decline $requesterPart${item.displayTitle} ($range)?',
      confirmLabel: 'Decline',
      rpcName: 'decline_equipment_request',
      successMessage: 'Request declined.',
      errorMessage: 'Could not decline the request.',
    );
  }

  Future<void> _cancel(HandoverPassData item) {
    final loc = MaterialLocalizations.of(context);
    final range = _formatDateRange(loc, item.startDate, item.endDate);
    return _confirmRequestRpc(
      requestId: item.requestId,
      title: 'Cancel this request?',
      content:
          'Cancel your request for ${item.displayTitle} ($range)? This frees the dates immediately.',
      confirmLabel: 'Cancel request',
      rpcName: 'cancel_equipment_request',
      successMessage: 'Request cancelled.',
      errorMessage: 'Could not cancel the request.',
    );
  }

  Future<void> _advance(int requestId, String action) async {
    if (_declining) return;
    setState(() => _declining = true);
    try {
      await widget.client.rpc(
        'advance_equipment_request',
        params: {'target_request_id': requestId, 'action': action},
      );
      if (!mounted) return;
      final successMessage = switch (action) {
        'approve' => 'Request approved. Awaiting deposit before pickup.',
        'confirm_deposit' => 'Deposit confirmed. Ready to release.',
        'release' => 'Item marked released.',
        'return' => 'Return recorded.',
        _ => 'Action saved.',
      };
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(successMessage)));
      await _reload();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Action could not be completed. Check dates, availability and deposit status, then retry.',
            ),
          ),
        );
        await _reload();
      }
    } finally {
      if (mounted) setState(() => _declining = false);
    }
  }

  int _sortPriority(HandoverPassData item) {
    if (item.isOverdue) return 0;
    if (item.isYourTurn) return 1;
    if (!item.isHistory) return 2;
    return 3;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isOwner = _isOwnerView;
    final useLendingHero =
        widget.allIncoming &&
        widget.onBack == null &&
        widget.onRoleModeChanged != null;

    Widget buildLendingHero(BuildContext context) => HulamExploreHero(
      title: hulamTimeGreeting(fullName: widget.greetingName),
      subtitle: 'Incoming requests',
      tone: HulamHeroTone.lending,
      topInset: MediaQuery.paddingOf(context).top,
      topBar: Row(
        children: [
          const ResidentBrandMark(size: 30),
          const SizedBox(width: HulamSpace.sm + 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'HULAM',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                  ),
                ),
                Text(
                  'Barangay 10',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            flex: 2,
            child: Align(
              alignment: Alignment.centerRight,
              child: HulamRoleModeSwitch(
                mode: widget.roleMode,
                onChanged: widget.onRoleModeChanged!,
                borrowingBadgeCount: widget.borrowingBadgeCount,
                compact: true,
              ),
            ),
          ),
          ...?widget.appBarActions,
        ],
      ),
      searchBar: HulamSearchBar(
        controller: _search,
        semanticLabel: 'Search requests',
        hintText: 'Search item, borrower, or #id…',
        onChanged: (value) => setState(() => _searchQuery = value),
        onClear: () => setState(() => _searchQuery = ''),
      ),
    );

    return Scaffold(
      appBar: useLendingHero
          ? null
          : ResidentAppBar(
              title: isOwner ? 'Incoming requests' : 'My requests',
              titleWidget: widget.onBack == null
                  ? Row(
                      children: [
                        const ResidentBrandMark(size: 28),
                        const SizedBox(width: HulamSpace.sm),
                        Expanded(
                          child: Text(
                            isOwner ? 'Incoming requests' : 'My requests',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                      ],
                    )
                  : null,
              leading: widget.onBack == null
                  ? null
                  : IconButton(
                      icon: const BackButtonIcon(),
                      tooltip: MaterialLocalizations.of(context)
                          .backButtonTooltip,
                      onPressed: _declining ? null : widget.onBack,
                    ),
              actions: widget.appBarActions,
            ),
      body: SafeArea(
        top: !useLendingHero,
        bottom: false,
        child: FutureBuilder<PostgrestList>(
          future: _requests,
          initialData: _lastRows,
          builder: (context, snapshot) {
            final rows = _lastRows ?? snapshot.data;
            if (snapshot.connectionState != ConnectionState.done &&
                rows == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError && rows == null) {
              return HulamStateMessage(
                icon: Icons.cloud_off,
                tone: HulamTone.danger,
                message: 'Could not load requests.',
                actionLabel: 'Retry',
                onAction: _reload,
              );
            }
            if (rows == null) {
              return const Center(child: CircularProgressIndicator());
            }
            final hasNext = rows.length > _pageSize;
            final pageRows = hasNext ? rows.sublist(0, _pageSize) : rows;
            final allItems =
                pageRows
                    .map(
                      (row) => HandoverPassData.fromRow(row, isOwner: isOwner),
                    )
                    .toList()
                  ..sort((a, b) {
                    final priority = _sortPriority(a)
                        .compareTo(_sortPriority(b));
                    if (priority != 0) return priority;
                    // Pending requests follow strict FIFO (oldest request first).
                    if (a.requestStatus == 'pending' &&
                        b.requestStatus == 'pending') {
                      return a.requestId.compareTo(b.requestId);
                    }
                    return b.requestId.compareTo(a.requestId);
                  });

            // Compute per-listing FIFO queue position for pending requests.
            final pendingByListing = <int, List<HandoverPassData>>{};
            for (final item in allItems) {
              if (item.requestStatus == 'pending' && item.listingId != null) {
                pendingByListing
                    .putIfAbsent(item.listingId!, () => [])
                    .add(item);
              }
            }
            final fifoPosition = <int, int>{};
            for (final group in pendingByListing.values) {
              group.sort((a, b) => a.requestId.compareTo(b.requestId));
              for (var i = 0; i < group.length; i++) {
                fifoPosition[group[i].requestId] = i + 1;
              }
            }

            final yourTurnCount = allItems.where((i) => i.isYourTurn).length;
            final activeCount = allItems.where((i) => !i.isHistory).length;
            if (widget.onActionCountChanged != null &&
                _lastReportedActionCount != yourTurnCount) {
              _lastReportedActionCount = yourTurnCount;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) widget.onActionCountChanged?.call(yourTurnCount);
              });
            }
            if (widget.onActiveCountChanged != null &&
                _lastReportedActiveCount != activeCount) {
              _lastReportedActiveCount = activeCount;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) widget.onActiveCountChanged?.call(activeCount);
              });
            }
            final waitingCount = allItems
                .where((i) => !i.isHistory && !i.isYourTurn)
                .length;
            final overdueCount = allItems
                .where((i) => !i.isHistory && i.isOverdue)
                .length;
            final unpaidCount = isOwner
                ? 0
                : allItems.where((i) => i.canPayViaPaymongo).length;
            final historyCount = allItems.where((i) => i.isHistory).length;

            final tabFiltered = switch (_tab) {
              _ActivityQueueTab.all => allItems,
              _ActivityQueueTab.yourTurn =>
                allItems.where((i) => i.isYourTurn).toList(),
              _ActivityQueueTab.waiting =>
                allItems.where((i) => !i.isHistory && !i.isYourTurn).toList(),
              _ActivityQueueTab.overdue =>
                allItems.where((i) => !i.isHistory && i.isOverdue).toList(),
              _ActivityQueueTab.unpaid =>
                allItems.where((i) => i.canPayViaPaymongo).toList(),
              _ActivityQueueTab.history =>
                allItems.where((i) => i.isHistory).toList(),
            };
            final visibleItems = _searchQuery.trim().isEmpty
                ? tabFiltered
                : tabFiltered
                      .where((item) => _matchesSearch(item, _searchQuery))
                      .toList();
            final hasSearch = _searchQuery.trim().isNotEmpty;

            return RefreshIndicator(
              onRefresh: _reload,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  0,
                  useLendingHero ? 0 : HulamSpace.md,
                  0,
                  HulamFloatingNavBar.scrollClearance(context),
                ),
                children: [
                  if (useLendingHero) ...[
                    buildLendingHero(context),
                    const SizedBox(height: HulamSpace.sm),
                    if (widget.onAddListing case final onAdd?) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: HulamSpace.lg,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: onAdd,
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 44),
                                ),
                                icon: const Icon(Icons.add_rounded, size: 18),
                                label: const Text('List equipment'),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: HulamSpace.sm + 2),
                    ],
                  ],
                  if (allItems.isNotEmpty || !widget.isVerified) ...[
                    ResidentDashboardSummary(
                      items: allItems,
                      isOwner: isOwner,
                      isVerified: widget.isVerified,
                      hasIdDocument: widget.hasIdDocument,
                      onVerifyId: widget.onVerifyId,
                      onTapOverdue: overdueCount > 0
                          ? () =>
                                setState(() => _tab = _ActivityQueueTab.overdue)
                          : null,
                      onTapUnpaid: !isOwner && unpaidCount > 0
                          ? () =>
                                setState(() => _tab = _ActivityQueueTab.unpaid)
                          : null,
                    ),
                    const SizedBox(height: HulamSpace.md),
                  ],
                  if (allItems.isNotEmpty) ...[
                    if (!useLendingHero)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: HulamSpace.lg,
                        ),
                        child: HulamSearchBar(
                          controller: _search,
                          semanticLabel: 'Search requests',
                          hintText: isOwner
                              ? 'Search item, borrower, or #id…'
                              : 'Search item, owner, or #id…',
                          onChanged: (value) =>
                              setState(() => _searchQuery = value),
                          onClear: () => setState(() => _searchQuery = ''),
                        ),
                      ),
                    if (hasSearch) ...[
                      const SizedBox(height: HulamSpace.xs),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: HulamSpace.lg,
                        ),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            '${visibleItems.length} ${visibleItems.length == 1 ? 'result' : 'results'}',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: HulamSpace.sm),
                    _QueueFilterBar(
                      selected: _tab,
                      allCount: allItems.length,
                      yourTurnCount: yourTurnCount,
                      waitingCount: waitingCount,
                      overdueCount: overdueCount,
                      unpaidCount: unpaidCount,
                      showUnpaid: !isOwner,
                      historyCount: historyCount,
                      onChanged: (next) => setState(() => _tab = next),
                    ),
                    const SizedBox(height: HulamSpace.md),
                  ],
                  if (visibleItems.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: HulamSpace.lg,
                      ),
                      child: HulamStateMessage(
                        icon: allItems.isEmpty
                            ? Icons.event_note_outlined
                            : hasSearch
                            ? Icons.search_off
                            : Icons.filter_list_off,
                        title: allItems.isEmpty
                            ? 'No bookings yet'
                            : 'No matching requests',
                        message: allItems.isEmpty
                            ? (_pageStarts.length == 1
                                  ? 'No requests yet.'
                                  : 'No older requests found.')
                            : hasSearch
                            ? 'No requests match "${_searchQuery.trim()}".'
                            : 'No requests in this view.',
                        actionLabel: allItems.isEmpty
                            ? widget.emptyActionLabel
                            : (hasSearch
                                  ? 'Clear search and filters'
                                  : 'Show all'),
                        onAction: allItems.isEmpty
                            ? widget.onEmptyAction
                            : () {
                                _search.clear();
                                setState(() {
                                  _searchQuery = '';
                                  _tab = _ActivityQueueTab.all;
                                });
                              },
                      ),
                    )
                  else
                    for (final item in visibleItems) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: HulamSpace.lg,
                        ),
                        child: _passCard(
                          item,
                          fifoRank: fifoPosition[item.requestId],
                        ),
                      ),
                      const SizedBox(height: HulamSpace.md),
                    ],
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: HulamSpace.lg,
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: HulamSpace.sm,
                      children: [
                        if (_pageStarts.length > 1)
                          ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: TextButton(
                              onPressed: _declining
                                  ? null
                                  : () => _changePage(),
                              child: const Text('Newer requests'),
                            ),
                          ),
                        if (hasNext)
                          ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: TextButton(
                              onPressed: _declining
                                  ? null
                                  : () => _changePage(
                                      after: pageRows.last['request_id'] as int,
                                    ),
                              child: const Text('Older requests'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _passCard(HandoverPassData item, {int? fifoRank}) {
    final localizations = MaterialLocalizations.of(context);
    String formatTimestamp(String value) {
      final parsed = DateTime.tryParse(value);
      if (parsed == null) return value;
      final localTime = parsed.toLocal();
      final time = localizations.formatTimeOfDay(
        TimeOfDay.fromDateTime(localTime),
        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
      );
      return '${localizations.formatMediumDate(localTime)} · $time';
    }

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final tone = item.statusTone;
    final stripBg = status.background[tone]!;
    final stripFg = status.foreground[tone]!;
    final dangerFg = status.foreground[HulamTone.danger]!;
    final successFg = status.foreground[HulamTone.success]!;
    final attentionFg = status.foreground[HulamTone.attention]!;
    final borderColor = item.isOverdue
        ? dangerFg
        : item.isYourTurn
        ? colors.primary
        : colors.outlineVariant;

    final primaryAction = item.ownerPrimaryAction;
    final dateRangeText = _formatDateRange(
      localizations,
      item.startDate,
      item.endDate,
    );
    final hasRentalTotal =
        item.offerType == 'Rental' &&
        item.agreedRentalFee != null &&
        item.agreedRentalFee! > 0 &&
        item.formattedTotalPayable != null;
    final paymentSummary = !hasRentalTotal
        ? null
        : item.paymentStatus == 'paid'
        ? 'Paid via PayMongo · Total ${item.formattedTotalPayable} (incl. ${item.formattedServiceFee} fee)'
        : item.transactionStatus == 'awaiting_release'
        ? 'PayMongo due · Total ${item.formattedTotalPayable} (incl. ${item.formattedServiceFee} fee)'
        : 'Total ${item.formattedTotalPayable} (incl. ${item.formattedServiceFee} fee)';

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(HulamRadius.lg),
        side: BorderSide(
          color: item.isOverdue
              ? borderColor
              : colors.outlineVariant.withValues(alpha: 0.7),
          width: 1,
        ),
      ),
      child: InkWell(
        onTap: () => _openPass(item),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Subtle semantic status header strip
            Container(
              width: double.infinity,
              color: stripBg.withValues(alpha: 0.65),
              padding: const EdgeInsets.symmetric(
                horizontal: HulamSpace.lg,
                vertical: HulamSpace.sm,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final textScale = MediaQuery.textScalerOf(context).scale(1);
                  final stackStrip =
                      textScale >= 1.35 || constraints.maxWidth < 300;
                  final bannerRow = Row(
                    children: [
                      Icon(
                        item.isOverdue
                            ? Icons.warning_amber_rounded
                            : HulamStatusChip.defaultIcon(tone),
                        size: 16,
                        color: stripFg,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          item.turnBannerTitle,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: stripFg,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (!stackStrip) ...[
                        const SizedBox(width: HulamSpace.xs),
                        Text(
                          item.roleLabel,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: stripFg,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  );
                  if (!stackStrip) return bannerRow;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      bannerRow,
                      const SizedBox(height: 2),
                      Text(
                        item.roleLabel,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: stripFg,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(HulamSpace.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      HulamListingThumbnail(
                        client: widget.client,
                        listingId: item.listingId,
                        size: 52,
                      ),
                      const SizedBox(width: HulamSpace.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            HulamTitleStatusHeader(
                              title: Text(
                                item.displayTitle,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              status: HulamStatusChip(
                                label: item.statusLabel,
                                tone: tone,
                              ),
                            ),
                            if (item.itemName != null) ...[
                              const SizedBox(height: HulamSpace.xs),
                              Wrap(
                                spacing: HulamSpace.xs + 2,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(item.reference, style: muted),
                                  if (fifoRank != null)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.primaryContainer
                                            .withValues(alpha: 0.75),
                                        borderRadius: BorderRadius.circular(
                                          HulamRadius.pill,
                                        ),
                                      ),
                                      child: Text(
                                        'Queue #$fifoRank',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: colors.onPrimaryContainer,
                                              fontWeight: FontWeight.w700,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (item.counterpartLabel != null ||
                      item.formattedAgreedFee != null) ...[
                    const SizedBox(height: 2),
                    Wrap(
                      spacing: HulamSpace.xs,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          [
                            ?item.counterpartLabel,
                            ?item.formattedAgreedFee,
                          ].join(' · '),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (item.isOwner) ...[
                          BorrowerTrustBadge(
                            summary: BorrowerTrustSummary(
                              averageRating: item.borrowerAvgRating?.toDouble(),
                              ratingCount: item.borrowerRatingCount,
                            ),
                            compact: true,
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: status.background[HulamTone.success],
                              borderRadius: BorderRadius.circular(
                                HulamRadius.pill,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.verified_user_rounded,
                                  size: 11,
                                  color: status.foreground[HulamTone.success],
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  'ID Verified',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: status.foreground[HulamTone.success],
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                  if (item.isOwner && !item.isHistory) ...[
                    const SizedBox(height: HulamSpace.xs),
                    Builder(
                      builder: (context) {
                        final settled =
                            item.paymentStatus == 'paid' ||
                            item.depositConfirmedAt != null;
                        final depTone = settled
                            ? HulamTone.success
                            : HulamTone.attention;
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Icon(
                                settled
                                    ? Icons.verified_rounded
                                    : Icons.schedule_rounded,
                                size: 13,
                                color: status.foreground[depTone],
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                settled
                                    ? 'Deposit ${item.formattedDeposit} · Collected'
                                    : 'Deposit ${item.formattedDeposit} · Pending',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: status.foreground[depTone],
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                  if (paymentSummary != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      paymentSummary,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: item.paymentStatus == 'paid'
                            ? successFg
                            : item.transactionStatus == 'awaiting_release'
                            ? attentionFg
                            : colors.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: HulamSpace.sm),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          Icons.calendar_today_outlined,
                          size: 16,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: HulamSpace.sm),
                      Expanded(
                        child: Text(
                          dateRangeText,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (item.returnDueAt case final String due) ...[
                    const SizedBox(height: HulamSpace.sm),
                    Text(
                      item.isOverdue
                          ? 'Overdue · Return due ${formatTimestamp(due)}'
                          : 'Return due ${formatTimestamp(due)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: item.isOverdue
                            ? dangerFg
                            : colors.onSurfaceVariant,
                        fontWeight: item.isOverdue
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ] else if (item.isOverdue) ...[
                    const SizedBox(height: HulamSpace.sm),
                    Text(
                      'Overdue',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: dangerFg,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  if (item.releasedAt case final String released) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Released ${formatTimestamp(released)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (item.returnedAt case final String returned) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Returned ${formatTimestamp(returned)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (primaryAction != null ||
                      item.canDecline ||
                      item.canCancel) ...[
                    const SizedBox(height: HulamSpace.md),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final textScale = MediaQuery.textScalerOf(context)
                            .scale(1);
                        final stackActions =
                            primaryAction != null &&
                            item.canDecline &&
                            (textScale >= 1.35 || constraints.maxWidth < 340);

                        Widget? primaryButton;
                        if (primaryAction case (final label, final action)) {
                          primaryButton = ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: FilledButton(
                              onPressed: _declining
                                  ? null
                                  : () => _advance(item.requestId, action),
                              child: Text(label),
                            ),
                          );
                        }
                        final declineButton = item.canDecline
                            ? ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                child: OutlinedButton(
                                  onPressed: _declining
                                      ? null
                                      : () => _decline(item),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: colors.error,
                                  ),
                                  child: const Text('Decline'),
                                ),
                              )
                            : null;
                        final cancelButton = item.canCancel
                            ? ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                child: OutlinedButton(
                                  onPressed: _declining
                                      ? null
                                      : () => _cancel(item),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: colors.error,
                                  ),
                                  child: const Text('Cancel request'),
                                ),
                              )
                            : null;

                        if (stackActions) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ?primaryButton,
                              const SizedBox(height: HulamSpace.sm),
                              ?declineButton,
                              if (cancelButton != null) ...[
                                const SizedBox(height: HulamSpace.sm),
                                cancelButton,
                              ],
                            ],
                          );
                        }

                        return Row(
                          children: [
                            if (primaryButton != null)
                              Expanded(child: primaryButton),
                            if (primaryButton != null && declineButton != null)
                              const SizedBox(width: HulamSpace.sm),
                            if (declineButton != null)
                              Flexible(child: declineButton),
                            if (cancelButton != null)
                              Expanded(child: cancelButton),
                          ],
                        );
                      },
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
              padding: const EdgeInsets.symmetric(
                horizontal: HulamSpace.lg,
                vertical: HulamSpace.sm + 2,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      primaryAction != null
                          ? 'Open handover pass'
                          : item.nextActionHint,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: item.isOverdue ? dangerFg : colors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: HulamSpace.sm),
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      size: 16,
                      color: item.isOverdue ? dangerFg : colors.primary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QueueFilterBar extends StatelessWidget {
  const _QueueFilterBar({
    required this.selected,
    required this.allCount,
    required this.yourTurnCount,
    required this.waitingCount,
    required this.overdueCount,
    required this.unpaidCount,
    required this.showUnpaid,
    required this.historyCount,
    required this.onChanged,
  });

  final _ActivityQueueTab selected;
  final int allCount;
  final int yourTurnCount;
  final int waitingCount;
  final int overdueCount;
  final int unpaidCount;
  final bool showUnpaid;
  final int historyCount;
  final ValueChanged<_ActivityQueueTab> onChanged;

  @override
  Widget build(BuildContext context) {
    final showOverdue =
        overdueCount > 0 || selected == _ActivityQueueTab.overdue;
    final showPayDue =
        (showUnpaid && unpaidCount > 0) || selected == _ActivityQueueTab.unpaid;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HulamSegmentedNav<_ActivityQueueTab>(
          padding: const EdgeInsets.symmetric(horizontal: HulamSpace.lg),
          selected: selected,
          onChanged: onChanged,
          segments: [
            HulamNavSegment(
              value: _ActivityQueueTab.all,
              label: 'All',
              count: allCount,
              semanticLabel: 'All ($allCount)',
            ),
            HulamNavSegment(
              value: _ActivityQueueTab.yourTurn,
              label: 'Action',
              count: yourTurnCount,
              semanticLabel: 'Action needed ($yourTurnCount)',
            ),
            HulamNavSegment(
              value: _ActivityQueueTab.waiting,
              label: 'Waiting',
              count: waitingCount,
              semanticLabel: 'Waiting ($waitingCount)',
            ),
            HulamNavSegment(
              value: _ActivityQueueTab.history,
              label: 'History',
              count: historyCount,
              semanticLabel: 'History ($historyCount)',
            ),
          ],
        ),
        if (showOverdue || showPayDue) ...[
          const SizedBox(height: HulamSpace.xs),
          HulamFilterBar(
            padding: const EdgeInsets.symmetric(horizontal: HulamSpace.lg),
            children: [
              if (showOverdue)
                HulamFilterChip(
                  label: 'Overdue ($overdueCount)',
                  icon: Icons.warning_amber_rounded,
                  selected: selected == _ActivityQueueTab.overdue,
                  onTap: () => onChanged(_ActivityQueueTab.overdue),
                ),
              if (showPayDue)
                HulamFilterChip(
                  label: 'Pay due ($unpaidCount)',
                  icon: Icons.payments_outlined,
                  selected: selected == _ActivityQueueTab.unpaid,
                  onTap: () => onChanged(_ActivityQueueTab.unpaid),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
