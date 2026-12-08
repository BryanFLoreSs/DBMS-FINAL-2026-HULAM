import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'resident_app_bar.dart';
import 'resident_borrower_indicators.dart';
import 'resident_theme.dart';
import 'resident_ui.dart';
import 'hulam_skeleton.dart';

/// A pending or approved borrower request shown on a listing's recent applicants
/// strip and draggable schedule calendar.
class ListingApplicantScheduleItem {
  const ListingApplicantScheduleItem({
    required this.requestId,
    required this.listingId,
    required this.requesterId,
    required this.requesterName,
    required this.requesterAvatarPath,
    required this.requestType,
    required this.requestStatus,
    required this.transactionStatus,
    required this.paymentStatus,
    required this.startDate,
    required this.endDate,
    required this.submittedAt,
    required this.trustSummary,
  });

  final int requestId;
  final int listingId;
  final int requesterId;
  final String requesterName;
  final String? requesterAvatarPath;
  final String requestType;
  final String requestStatus;
  final String? transactionStatus;
  final String? paymentStatus;
  final DateTime startDate;
  final DateTime endDate;
  final DateTime? submittedAt;
  final BorrowerTrustSummary trustSummary;

  bool get isPending => requestStatus == 'pending';
  bool get isApproved => requestStatus == 'approved';

  bool get canReschedule =>
      isPending || (isApproved && transactionStatus == 'awaiting_release');

  int get durationDays {
    final diff = endDate.difference(startDate).inDays + 1;
    return diff < 1 ? 1 : diff;
  }

  bool occupiesDate(DateTime day) {
    final d = DateUtils.dateOnly(day);
    return !d.isBefore(startDate) && !d.isAfter(endDate);
  }

  ListingApplicantScheduleItem copyWithDates(
    DateTime newStart,
    DateTime newEnd,
  ) {
    return ListingApplicantScheduleItem(
      requestId: requestId,
      listingId: listingId,
      requesterId: requesterId,
      requesterName: requesterName,
      requesterAvatarPath: requesterAvatarPath,
      requestType: requestType,
      requestStatus: requestStatus,
      transactionStatus: transactionStatus,
      paymentStatus: paymentStatus,
      startDate: DateUtils.dateOnly(newStart),
      endDate: DateUtils.dateOnly(newEnd),
      submittedAt: submittedAt,
      trustSummary: trustSummary,
    );
  }

  static ListingApplicantScheduleItem? fromRow(Map<String, dynamic> row) {
    final requestId = (row['request_id'] as num?)?.toInt();
    final listingId = (row['listing_id'] as num?)?.toInt();
    final requesterId = (row['requester_id'] as num?)?.toInt();
    final startRaw = row['requested_start_date']?.toString();
    final endRaw = row['requested_end_date']?.toString();
    if (requestId == null ||
        listingId == null ||
        requesterId == null ||
        startRaw == null ||
        endRaw == null) {
      return null;
    }
    final start = DateTime.tryParse(startRaw);
    final end = DateTime.tryParse(endRaw);
    if (start == null || end == null) return null;

    final avg = (row['borrower_avg_rating'] as num?)?.toDouble();
    final ratingCount = (row['borrower_rating_count'] as num?)?.toInt() ?? 0;
    final completedReturns =
        (row['completed_returns_count'] as num?)?.toInt() ?? 0;
    final rawName = (row['requester_name'] as String?)?.trim();

    return ListingApplicantScheduleItem(
      requestId: requestId,
      listingId: listingId,
      requesterId: requesterId,
      requesterName: (rawName != null && rawName.isNotEmpty)
          ? rawName
          : 'Neighbor #$requesterId',
      requesterAvatarPath: (row['requester_avatar_path'] as String?)?.trim(),
      requestType: (row['request_type'] as String?) ?? 'borrow',
      requestStatus: (row['request_status'] as String?) ?? 'pending',
      transactionStatus: row['transaction_status'] as String?,
      paymentStatus: row['payment_status'] as String?,
      startDate: DateUtils.dateOnly(start),
      endDate: DateUtils.dateOnly(end),
      submittedAt: DateTime.tryParse(row['submitted_at']?.toString() ?? ''),
      trustSummary: BorrowerTrustSummary(
        averageRating: avg,
        ratingCount: ratingCount,
        completedReturnsCount: completedReturns,
      ),
    );
  }
}

class _BlockedRange {
  const _BlockedRange({
    required this.availabilityId,
    required this.start,
    required this.end,
  });

  final int availabilityId;
  final DateTime start;
  final DateTime end;

  bool contains(DateTime day) {
    final d = DateUtils.dateOnly(day);
    return !d.isBefore(start) && !d.isAfter(end);
  }

  bool overlaps(DateTime rangeStart, DateTime rangeEnd) {
    return !rangeEnd.isBefore(start) && !rangeStart.isAfter(end);
  }
}

/// Priority ordering options for the owner's Auto-Assign Dates pop-up.
enum AutoAssignPriority {
  firstCome('First-come'),
  highestRated('Highest rated'),
  shortestFirst('Shortest first');

  const AutoAssignPriority(this.label);
  final String label;
}

/// A proposed non-overlapping date assignment for a pending borrower.
class AutoAssignProposal {
  const AutoAssignProposal({
    required this.item,
    required this.proposedStart,
    required this.proposedEnd,
  });

  final ListingApplicantScheduleItem item;
  final DateTime proposedStart;
  final DateTime proposedEnd;

  bool get changed =>
      !DateUtils.isSameDay(proposedStart, item.startDate) ||
      !DateUtils.isSameDay(proposedEnd, item.endDate);
}

/// Computes the earliest conflict-free schedule for pending borrowers while
/// preserving approved bookings and owner-blocked dates.
List<AutoAssignProposal> computeAutoAssignSchedule({
  required List<ListingApplicantScheduleItem> items,
  required List<({DateTime start, DateTime end})> blockedRanges,
  DateTime? startFrom,
  int gapDays = 0,
  AutoAssignPriority priority = AutoAssignPriority.firstCome,
  int horizonDays = 180,
}) {
  final today = DateUtils.dateOnly(DateTime.now());
  final rawStart = startFrom == null ? today : DateUtils.dateOnly(startFrom);
  final searchStart = rawStart.isBefore(today) ? today : rawStart;
  final safeGap = gapDays < 0 ? 0 : gapDays;

  final occupied = <({DateTime start, DateTime end})>[
    for (final b in blockedRanges)
      (start: DateUtils.dateOnly(b.start), end: DateUtils.dateOnly(b.end)),
    for (final item in items)
      if (item.isApproved)
        (
          start: DateUtils.dateOnly(item.startDate),
          end: DateUtils.dateOnly(item.endDate),
        ),
  ];

  final pending = [
    for (final item in items)
      if (item.isPending && item.canReschedule) item,
  ];

  pending.sort((a, b) {
    switch (priority) {
      case AutoAssignPriority.firstCome:
        final aSub = a.submittedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bSub = b.submittedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final cmp = aSub.compareTo(bSub);
        return cmp != 0 ? cmp : a.requestId.compareTo(b.requestId);
      case AutoAssignPriority.highestRated:
        final aRating = a.trustSummary.averageRating ?? -1.0;
        final bRating = b.trustSummary.averageRating ?? -1.0;
        final ratingCmp = bRating.compareTo(aRating);
        if (ratingCmp != 0) return ratingCmp;
        final returnsCmp = b.trustSummary.completedReturnsCount.compareTo(
          a.trustSummary.completedReturnsCount,
        );
        if (returnsCmp != 0) return returnsCmp;
        return a.requestId.compareTo(b.requestId);
      case AutoAssignPriority.shortestFirst:
        final durCmp = a.durationDays.compareTo(b.durationDays);
        return durCmp != 0 ? durCmp : a.requestId.compareTo(b.requestId);
    }
  });

  bool overlapsAny(DateTime start, DateTime end) {
    for (final slot in occupied) {
      if (!end.isBefore(slot.start) && !start.isAfter(slot.end)) {
        return true;
      }
    }
    return false;
  }

  final proposals = <AutoAssignProposal>[];
  for (final item in pending) {
    final duration = item.durationDays < 1 ? 1 : item.durationDays;
    DateTime? chosenStart;
    DateTime? chosenEnd;
    for (var offset = 0; offset <= horizonDays; offset++) {
      final candidateStart = searchStart.add(Duration(days: offset));
      final candidateEnd = candidateStart.add(Duration(days: duration - 1));
      if (!overlapsAny(candidateStart, candidateEnd)) {
        chosenStart = candidateStart;
        chosenEnd = candidateEnd;
        occupied.add((
          start: candidateStart,
          end: candidateEnd.add(Duration(days: safeGap)),
        ));
        break;
      }
    }
    if (chosenStart != null && chosenEnd != null) {
      proposals.add(
        AutoAssignProposal(
          item: item,
          proposedStart: chosenStart,
          proposedEnd: chosenEnd,
        ),
      );
    }
  }
  return proposals;
}

String formatShortDate(DateTime date) {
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
  return '${months[date.month - 1]} ${date.day}';
}

String formatShortDateRange(DateTime start, DateTime end) {
  if (DateUtils.isSameDay(start, end)) {
    return formatShortDate(start);
  }
  if (start.month == end.month && start.year == end.year) {
    return '${formatShortDate(start)}–${end.day}';
  }
  return '${formatShortDate(start)} – ${formatShortDate(end)}';
}

String _toIsoDate(DateTime date) {
  final d = DateUtils.dateOnly(date);
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '${d.year}-$m-$day';
}

/// Interactive calendar where a lender can view and arrange borrower schedules
/// by dragging borrower avatars onto dates (or tapping to select & place).
class ListingScheduleCalendarScreen extends StatefulWidget {
  const ListingScheduleCalendarScreen({
    super.key,
    required this.client,
    required this.listingId,
    required this.listingName,
    this.initialItems = const [],
    this.openAutoAssignOnLoad = false,
  });

  final SupabaseClient client;
  final int listingId;
  final String listingName;
  final List<ListingApplicantScheduleItem> initialItems;
  final bool openAutoAssignOnLoad;

  @override
  State<ListingScheduleCalendarScreen> createState() =>
      _ListingScheduleCalendarScreenState();
}

class _ListingScheduleCalendarScreenState
    extends State<ListingScheduleCalendarScreen> {
  late DateTime _visibleMonth;
  late List<ListingApplicantScheduleItem> _items;
  List<_BlockedRange> _blockedRanges = const [];
  bool _loading = true;
  bool _saving = false;
  String? _error;
  ListingApplicantScheduleItem? _selectedToPlace;
  ListingApplicantScheduleItem? _draggingItem;
  DateTime? _hoveredStartDay;
  bool _didAutoOpenAssign = false;

  @override
  void initState() {
    super.initState();
    _items = List.of(widget.initialItems);
    final now = DateUtils.dateOnly(DateTime.now());
    _visibleMonth = DateTime(now.year, now.month);
    if (_items.isNotEmpty) {
      final firstStart = _items.first.startDate;
      if (!firstStart.isBefore(now)) {
        _visibleMonth = DateTime(firstStart.year, firstStart.month);
      }
    }
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rawItems = await widget.client.rpc<PostgrestList>(
        'owner_listing_applicants_and_schedule',
        params: {'target_listing_id': widget.listingId},
      );
      final parsedItems = <ListingApplicantScheduleItem>[
        for (final row in rawItems) ?ListingApplicantScheduleItem.fromRow(row),
      ];

      final blockedRows = await widget.client
          .from('equipment_availability')
          .select('availability_id, blocked_start_date, blocked_end_date')
          .eq('listing_id', widget.listingId)
          .order('blocked_start_date');

      final parsedBlocks = <_BlockedRange>[];
      for (final row in blockedRows) {
        final id = (row['availability_id'] as num?)?.toInt();
        final s = DateTime.tryParse(
          row['blocked_start_date']?.toString() ?? '',
        );
        final e = DateTime.tryParse(row['blocked_end_date']?.toString() ?? '');
        if (id != null && s != null && e != null) {
          parsedBlocks.add(
            _BlockedRange(
              availabilityId: id,
              start: DateUtils.dateOnly(s),
              end: DateUtils.dateOnly(e),
            ),
          );
        }
      }

      if (!mounted) return;
      setState(() {
        _items = parsedItems;
        _blockedRanges = parsedBlocks;
        if (_selectedToPlace != null) {
          final stillExists = parsedItems
              .where((i) => i.requestId == _selectedToPlace!.requestId)
              .firstOrNull;
          _selectedToPlace = (stillExists != null && stillExists.canReschedule)
              ? stillExists
              : null;
        }
        _loading = false;
      });
      if (widget.openAutoAssignOnLoad && !_didAutoOpenAssign) {
        _didAutoOpenAssign = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final hasPending = _items.any((i) => i.isPending && i.canReschedule);
          if (hasPending) {
            _openAutoAssignDialog();
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'No pending borrowers need date arrangement right now.',
                ),
              ),
            );
          }
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load the latest schedule. Pull or tap refresh.';
        _loading = false;
      });
    }
  }

  bool _isBlockedDay(DateTime day) {
    for (final b in _blockedRanges) {
      if (b.contains(day)) return true;
    }
    return false;
  }

  bool _canPlaceOnStart(ListingApplicantScheduleItem item, DateTime startDay) {
    if (!item.canReschedule) return false;
    final start = DateUtils.dateOnly(startDay);
    final end = start.add(Duration(days: item.durationDays - 1));
    final today = DateUtils.dateOnly(DateTime.now());
    if (end.isBefore(today)) return false;

    for (final block in _blockedRanges) {
      if (block.overlaps(start, end)) return false;
    }
    for (final other in _items) {
      if (other.requestId == item.requestId) continue;
      if (!other.isApproved) continue;
      if (!end.isBefore(other.startDate) && !start.isAfter(other.endDate)) {
        return false;
      }
    }
    return true;
  }

  Future<void> _rescheduleItem(
    ListingApplicantScheduleItem item,
    DateTime newStart,
    DateTime newEnd,
  ) async {
    if (_saving) return;
    final start = DateUtils.dateOnly(newStart);
    final end = DateUtils.dateOnly(newEnd);
    if (DateUtils.isSameDay(start, item.startDate) &&
        DateUtils.isSameDay(end, item.endDate)) {
      setState(() => _selectedToPlace = null);
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.client.rpc(
        'owner_reschedule_booking',
        params: {
          'target_request_id': item.requestId,
          'new_start_date': _toIsoDate(start),
          'new_end_date': _toIsoDate(end),
        },
      );
      if (!mounted) return;
      setState(() {
        _items = [
          for (final current in _items)
            if (current.requestId == item.requestId)
              current.copyWithDates(start, end)
            else
              current,
        ];
        _selectedToPlace = null;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Scheduled ${item.requesterName} for ${formatShortDateRange(start, end)}.',
          ),
        ),
      );
    } on PostgrestException catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.message.isNotEmpty
                ? error.message
                : 'Could not move that booking to those dates.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not update schedule. Please try again.'),
        ),
      );
    }
  }

  Future<void> _approvePending(ListingApplicantScheduleItem item) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.client.rpc(
        'advance_equipment_request',
        params: {'target_request_id': item.requestId, 'action': 'approve'},
      );
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Approved ${item.requesterName} (${formatShortDateRange(item.startDate, item.endDate)}).',
          ),
        ),
      );
      await _load();
    } on PostgrestException catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.message.isNotEmpty
                ? error.message
                : 'Could not approve this request.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not approve this request.')),
      );
    }
  }

  Future<void> _declinePending(ListingApplicantScheduleItem item) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.client.rpc(
        'decline_equipment_request',
        params: {'target_request_id': item.requestId},
      );
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Declined ${item.requesterName}\'s request.')),
      );
      await _load();
    } on PostgrestException catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.message.isNotEmpty
                ? error.message
                : 'Could not decline this request.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not decline this request.')),
      );
    }
  }

  Future<void> _pickCustomRange(ListingApplicantScheduleItem item) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final initialStart = item.startDate.isBefore(today)
        ? today
        : item.startDate;
    final initialEnd = item.endDate.isBefore(initialStart)
        ? initialStart
        : item.endDate;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
      initialDateRange: DateTimeRange(start: initialStart, end: initialEnd),
      helpText: 'Arrange ${item.requesterName}\'s dates',
    );
    if (picked == null || !mounted) return;
    await _rescheduleItem(item, picked.start, picked.end);
  }

  Future<void> _openAutoAssignDialog() async {
    final pendingCount = _items
        .where((i) => i.isPending && i.canReschedule)
        .length;
    if (pendingCount == 0 || _saving) return;

    final today = DateUtils.dateOnly(DateTime.now());
    var startFrom = today;
    var gapDays = 0;
    var priority = AutoAssignPriority.firstCome;

    final blockedTuples = [
      for (final b in _blockedRanges) (start: b.start, end: b.end),
    ];

    final confirmed = await showDialog<List<AutoAssignProposal>>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final theme = Theme.of(context);
            final colors = theme.colorScheme;
            final proposals = computeAutoAssignSchedule(
              items: _items,
              blockedRanges: blockedTuples,
              startFrom: startFrom,
              gapDays: gapDays,
              priority: priority,
            );
            final changedCount = proposals.where((p) => p.changed).length;

            return AlertDialog(
              title: Row(
                children: [
                  Icon(
                    Icons.auto_fix_high_rounded,
                    color: colors.primary,
                    size: 22,
                  ),
                  const SizedBox(width: HulamSpace.sm),
                  const Expanded(child: Text('Auto-assign dates')),
                ],
              ),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Automatically place pending borrowers into the earliest open dates while keeping approved bookings and blocked dates untouched.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: HulamSpace.md),
                      Text(
                        'Order by',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: HulamSpace.xs),
                      HulamFilterBar(
                        children: [
                          for (final option in AutoAssignPriority.values)
                            HulamFilterChip(
                              label: option.label,
                              selected: priority == option,
                              onTap: () =>
                                  setDialogState(() => priority = option),
                            ),
                        ],
                      ),
                      const SizedBox(height: HulamSpace.md),
                      Text(
                        'Turnaround gap',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: HulamSpace.xs),
                      HulamFilterBar(
                        children: [
                          HulamFilterChip(
                            label: 'Back-to-back',
                            selected: gapDays == 0,
                            onTap: () => setDialogState(() => gapDays = 0),
                          ),
                          HulamFilterChip(
                            label: '1-day buffer',
                            selected: gapDays == 1,
                            onTap: () => setDialogState(() => gapDays = 1),
                          ),
                        ],
                      ),
                      const SizedBox(height: HulamSpace.md),
                      Row(
                        children: [
                          Text(
                            'Start from',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: startFrom,
                                firstDate: today,
                                lastDate: today.add(const Duration(days: 180)),
                              );
                              if (picked != null) {
                                setDialogState(
                                  () => startFrom = DateUtils.dateOnly(picked),
                                );
                              }
                            },
                            icon: const Icon(Icons.event_outlined, size: 16),
                            label: Text(
                              DateUtils.isSameDay(startFrom, today)
                                  ? 'Today (${formatShortDateRange(startFrom, startFrom)})'
                                  : formatShortDateRange(startFrom, startFrom),
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: HulamSpace.lg),
                      Text(
                        'Preview (${proposals.length})',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: HulamSpace.sm),
                      if (proposals.isEmpty)
                        Text(
                          'No open slots found within the next 6 months.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.error,
                          ),
                        )
                      else
                        for (final p in proposals) ...[
                          Container(
                            margin: const EdgeInsets.only(
                              bottom: HulamSpace.xs,
                            ),
                            padding: const EdgeInsets.all(HulamSpace.sm),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(
                                HulamRadius.md,
                              ),
                              border: Border.all(
                                color: p.changed
                                    ? colors.primary.withValues(alpha: 0.45)
                                    : colors.outlineVariant,
                              ),
                            ),
                            child: Row(
                              children: [
                                BorrowerAvatar(
                                  client: widget.client,
                                  name: p.item.requesterName,
                                  avatarPath: p.item.requesterAvatarPath,
                                  size: 32,
                                ),
                                const SizedBox(width: HulamSpace.sm),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        p.item.requesterName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                      Text(
                                        p.changed
                                            ? '${formatShortDateRange(p.item.startDate, p.item.endDate)} → ${formatShortDateRange(p.proposedStart, p.proposedEnd)}'
                                            : '${formatShortDateRange(p.proposedStart, p.proposedEnd)} · Already optimal',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: p.changed
                                                  ? colors.primary
                                                  : colors.onSurfaceVariant,
                                              fontWeight: p.changed
                                                  ? FontWeight.w600
                                                  : FontWeight.w400,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: changedCount == 0
                      ? null
                      : () => Navigator.pop(dialogContext, proposals),
                  child: Text(
                    changedCount == 0 ? 'No changes' : 'Apply ($changedCount)',
                  ),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed == null || !mounted) return;
    final toApply = confirmed.where((p) => p.changed).toList();
    if (toApply.isEmpty) return;

    setState(() {
      _saving = true;
      _error = null;
      _selectedToPlace = null;
    });

    var appliedCount = 0;
    String? firstError;
    for (final proposal in toApply) {
      try {
        await widget.client.rpc(
          'owner_reschedule_booking',
          params: {
            'target_request_id': proposal.item.requestId,
            'new_start_date': _toIsoDate(proposal.proposedStart),
            'new_end_date': _toIsoDate(proposal.proposedEnd),
          },
        );
        appliedCount++;
      } on PostgrestException catch (error) {
        firstError ??= error.message.isNotEmpty
            ? error.message
            : 'Could not reschedule ${proposal.item.requesterName}.';
      } catch (_) {
        firstError ??= 'Could not reschedule ${proposal.item.requesterName}.';
      }
    }

    if (!mounted) return;
    setState(() => _saving = false);
    await _load();
    if (!mounted) return;

    final message = firstError == null
        ? 'Auto-assigned dates for $appliedCount ${appliedCount == 1 ? 'borrower' : 'borrowers'}.'
        : 'Assigned $appliedCount of ${toApply.length} borrowers. $firstError';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _openDaySheet(
    DateTime day,
    List<ListingApplicantScheduleItem> dayItems,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);
    final blocked = _isBlockedDay(day);

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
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
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${formatShortDate(day)}, ${day.year}',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (blocked)
                    const HulamStatusChip(
                      label: 'Blocked',
                      tone: HulamTone.neutral,
                      icon: Icons.block_rounded,
                    ),
                ],
              ),
              const SizedBox(height: HulamSpace.md),
              if (dayItems.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: HulamSpace.md),
                  child: Text(
                    blocked ? 'This date is blocked on your listing.' : 'Open date — drag any borrower avatar onto this day to schedule them.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                )
              else
                for (final item in dayItems)
                  Container(
                    margin: const EdgeInsets.only(bottom: HulamSpace.sm),
                    padding: const EdgeInsets.all(HulamSpace.md),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(HulamRadius.md),
                      border: Border.all(
                        color: item.isApproved
                            ? status.foreground[HulamTone.success]!.withValues(
                                alpha: 0.4,
                              )
                            : status.foreground[HulamTone.attention]!
                                  .withValues(alpha: 0.4),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            BorrowerAvatar(
                              name: item.requesterName,
                              client: widget.client,
                              avatarPath: item.requesterAvatarPath,
                              size: 40,
                              borderColor: item.isApproved
                                  ? status.foreground[HulamTone.success]
                                  : status.foreground[HulamTone.attention],
                              borderWidth: 2,
                            ),
                            const SizedBox(width: HulamSpace.sm),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.requesterName,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${formatShortDateRange(item.startDate, item.endDate)} · ${item.durationDays} ${item.durationDays == 1 ? 'day' : 'days'}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            HulamStatusChip(
                              label: item.isApproved ? 'Approved' : 'Pending',
                              tone: item.isApproved
                                  ? HulamTone.success
                                  : HulamTone.attention,
                            ),
                          ],
                        ),
                        const SizedBox(height: HulamSpace.sm),
                        BorrowerTrustBadge(summary: item.trustSummary),
                        if (item.canReschedule || item.isPending) ...[
                          const SizedBox(height: HulamSpace.md),
                          Wrap(
                            spacing: HulamSpace.sm,
                            runSpacing: HulamSpace.xs,
                            children: [
                              if (item.canReschedule)
                                OutlinedButton.icon(
                                  onPressed: () {
                                    Navigator.pop(sheetContext);
                                    _pickCustomRange(item);
                                  },
                                  icon: const Icon(
                                    Icons.calendar_month_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('Change dates'),
                                ),
                              if (item.isPending) ...[
                                FilledButton.icon(
                                  onPressed: () {
                                    Navigator.pop(sheetContext);
                                    _approvePending(item);
                                  },
                                  icon: const Icon(
                                    Icons.check_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('Approve'),
                                ),
                                TextButton(
                                  onPressed: () {
                                    Navigator.pop(sheetContext);
                                    _declinePending(item);
                                  },
                                  child: Text(
                                    'Decline',
                                    style: TextStyle(
                                      color:
                                          status.foreground[HulamTone.danger],
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  bool _isInHoverPreview(DateTime day) {
    final active = _draggingItem;
    final hover = _hoveredStartDay;
    if (active == null || hover == null) return false;
    final d = DateUtils.dateOnly(day);
    final end = hover.add(Duration(days: active.durationDays - 1));
    return !d.isBefore(hover) && !d.isAfter(end);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final monthTitle =
        '${months[_visibleMonth.month - 1]} ${_visibleMonth.year}';
    final daysInMonth = DateUtils.getDaysInMonth(
      _visibleMonth.year,
      _visibleMonth.month,
    );
    final firstWeekdayOffset =
        DateTime(_visibleMonth.year, _visibleMonth.month, 1).weekday % 7;
    final totalCells = firstWeekdayOffset + daysInMonth;
    final rows = (totalCells / 7).ceil();
    final today = DateUtils.dateOnly(DateTime.now());

    return Scaffold(
      appBar: ResidentAppBar(
        title: '${widget.listingName} schedule',
        actions: [
          IconButton(
            tooltip: 'Refresh schedule',
            onPressed: _loading || _saving ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            HulamSpace.lg,
            HulamSpace.md,
            HulamSpace.lg,
            HulamSpace.xxl,
          ),
          children: [
            if (_error != null) ...[
              HulamErrorBanner(message: _error!),
              const SizedBox(height: HulamSpace.md),
            ],

            // Draggable borrowers tray
            Container(
              padding: const EdgeInsets.all(HulamSpace.md),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(HulamRadius.lg),
                border: Border.all(color: colors.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.drag_indicator_rounded,
                        size: 18,
                        color: colors.primary,
                      ),
                      const SizedBox(width: HulamSpace.xs),
                      Expanded(
                        child: Text(
                          'Borrowers to arrange (${_items.length})',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (_items.any((i) => i.isPending && i.canReschedule) &&
                          !_saving)
                        TextButton.icon(
                          onPressed: _openAutoAssignDialog,
                          icon: const Icon(
                            Icons.auto_fix_high_rounded,
                            size: 16,
                          ),
                          label: const Text('Auto-assign'),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: HulamSpace.sm,
                            ),
                          ),
                        ),
                      if (_saving)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _selectedToPlace != null
                        ? 'Tap any open day on the calendar to move ${_selectedToPlace!.requesterName} (${_selectedToPlace!.durationDays}d), or tap again to cancel.'
                        : 'Press & drag a borrower\'s avatar onto a calendar day to arrange their schedule, or tap to select.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: HulamSpace.md),
                  if (_loading && _items.isEmpty)
                    const HulamSkeletonList(
                      style: HulamSkeletonStyle.row,
                      count: 3,
                      label: 'Loading borrower requests',
                      padding: EdgeInsets.zero,
                      scrollable: false,
                    )
                  else if (_items.isEmpty)
                    Text(
                      'No active or pending borrower requests for this listing yet.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    )
                  else
                    SizedBox(
                      height: 108,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _items.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(width: HulamSpace.sm),
                        itemBuilder: (context, index) {
                          final item = _items[index];
                          final selected =
                              _selectedToPlace?.requestId == item.requestId;
                          final card = _DraggableBorrowerChip(
                            item: item,
                            client: widget.client,
                            selected: selected,
                            onTap: item.canReschedule
                                ? () => setState(() {
                                    _selectedToPlace = selected ? null : item;
                                  })
                                : null,
                          );
                          if (!item.canReschedule || _saving) return card;
                          return LongPressDraggable<
                            ListingApplicantScheduleItem
                          >(
                            data: item,
                            delay: const Duration(milliseconds: 140),
                            onDragStarted: () => setState(() {
                              _draggingItem = item;
                              _selectedToPlace = null;
                            }),
                            onDragEnd: (_) => setState(() {
                              _draggingItem = null;
                              _hoveredStartDay = null;
                            }),
                            feedback: Material(
                              color: Colors.transparent,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: HulamSpace.sm,
                                  vertical: HulamSpace.xs,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.surface,
                                  borderRadius: BorderRadius.circular(
                                    HulamRadius.pill,
                                  ),
                                  border: Border.all(
                                    color: colors.primary,
                                    width: 2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.25,
                                      ),
                                      blurRadius: 12,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    BorrowerAvatar(
                                      name: item.requesterName,
                                      client: widget.client,
                                      avatarPath: item.requesterAvatarPath,
                                      size: 34,
                                      borderColor: colors.primary,
                                      borderWidth: 2,
                                    ),
                                    const SizedBox(width: HulamSpace.xs),
                                    Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.requesterName,
                                          style: theme.textTheme.labelMedium
                                              ?.copyWith(
                                                fontWeight: FontWeight.w800,
                                              ),
                                        ),
                                        Text(
                                          '${item.durationDays} ${item.durationDays == 1 ? 'day' : 'days'}',
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                color: colors.primary,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            childWhenDragging: Opacity(
                              opacity: 0.35,
                              child: card,
                            ),
                            child: card,
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: HulamSpace.md),

            // Month calendar card
            Container(
              padding: const EdgeInsets.all(HulamSpace.md),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(HulamRadius.lg),
                border: Border.all(color: colors.outlineVariant),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Previous month',
                        onPressed: () => setState(() {
                          _visibleMonth = DateTime(
                            _visibleMonth.year,
                            _visibleMonth.month - 1,
                          );
                        }),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      Expanded(
                        child: Text(
                          monthTitle,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Next month',
                        onPressed: () => setState(() {
                          _visibleMonth = DateTime(
                            _visibleMonth.year,
                            _visibleMonth.month + 1,
                          );
                        }),
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: HulamSpace.xs),
                  Wrap(
                    spacing: HulamSpace.md,
                    runSpacing: HulamSpace.xs,
                    alignment: WrapAlignment.center,
                    children: [
                      _LegendDot(
                        color: status.foreground[HulamTone.success]!,
                        label: 'Approved',
                      ),
                      _LegendDot(
                        color: status.foreground[HulamTone.attention]!,
                        label: 'Pending',
                      ),
                      _LegendDot(color: colors.outline, label: 'Blocked'),
                    ],
                  ),
                  const SizedBox(height: HulamSpace.md),
                  Row(
                    children: [
                      for (final label in const [
                        'Sun',
                        'Mon',
                        'Tue',
                        'Wed',
                        'Thu',
                        'Fri',
                        'Sat',
                      ])
                        Expanded(
                          child: Center(
                            child: Text(
                              label,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: HulamSpace.xs),
                  for (var row = 0; row < rows; row++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          for (var col = 0; col < 7; col++)
                            Expanded(
                              child: _buildDayCell(
                                context: context,
                                cellIndex: row * 7 + col,
                                offset: firstWeekdayOffset,
                                daysInMonth: daysInMonth,
                                today: today,
                              ),
                            ),
                        ],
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

  Widget _buildDayCell({
    required BuildContext context,
    required int cellIndex,
    required int offset,
    required int daysInMonth,
    required DateTime today,
  }) {
    final dayNumber = cellIndex - offset + 1;
    if (dayNumber < 1 || dayNumber > daysInMonth) {
      return const SizedBox(height: 58);
    }

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);
    final date = DateTime(_visibleMonth.year, _visibleMonth.month, dayNumber);
    final isToday = DateUtils.isSameDay(date, today);
    final isPast = date.isBefore(today);
    final blocked = _isBlockedDay(date);
    final dayItems = _items.where((i) => i.occupiesDate(date)).toList();
    final inPreview = _isInHoverPreview(date);
    final hoverValid =
        _draggingItem != null &&
        _hoveredStartDay != null &&
        _canPlaceOnStart(_draggingItem!, _hoveredStartDay!);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: DragTarget<ListingApplicantScheduleItem>(
        onWillAcceptWithDetails: (details) {
          if (_hoveredStartDay != date) {
            setState(() => _hoveredStartDay = date);
          }
          return _canPlaceOnStart(details.data, date);
        },
        onLeave: (_) {
          if (_hoveredStartDay == date) {
            setState(() => _hoveredStartDay = null);
          }
        },
        onAcceptWithDetails: (details) {
          setState(() => _hoveredStartDay = null);
          final item = details.data;
          final end = date.add(Duration(days: item.durationDays - 1));
          _rescheduleItem(item, date, end);
        },
        builder: (context, candidateData, rejectedData) {
          Color bg = colors.surfaceContainerLow;
          Color border = colors.outlineVariant.withValues(alpha: 0.6);

          if (blocked) {
            bg = colors.surfaceContainerHighest.withValues(alpha: 0.6);
          } else if (dayItems.any((i) => i.isApproved)) {
            bg = status.background[HulamTone.success]!.withValues(alpha: 0.55);
            border = status.foreground[HulamTone.success]!.withValues(
              alpha: 0.5,
            );
          } else if (dayItems.isNotEmpty) {
            bg = status.background[HulamTone.attention]!.withValues(
              alpha: 0.55,
            );
            border = status.foreground[HulamTone.attention]!.withValues(
              alpha: 0.5,
            );
          }

          if (inPreview) {
            bg = hoverValid
                ? status.background[HulamTone.success]!
                : status.background[HulamTone.danger]!;
            border = hoverValid
                ? status.foreground[HulamTone.success]!
                : status.foreground[HulamTone.danger]!;
          } else if (isToday) {
            border = colors.primary;
          }

          return InkWell(
            onTap: _saving
                ? null
                : () {
                    final pendingPlacement = _selectedToPlace;
                    if (pendingPlacement != null) {
                      if (_canPlaceOnStart(pendingPlacement, date)) {
                        final end = date.add(
                          Duration(days: pendingPlacement.durationDays - 1),
                        );
                        _rescheduleItem(pendingPlacement, date, end);
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Those dates conflict with a blocked date or approved booking.',
                            ),
                          ),
                        );
                      }
                      return;
                    }
                    _openDaySheet(date, dayItems);
                  },
            borderRadius: BorderRadius.circular(HulamRadius.md),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              height: 58,
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(HulamRadius.md),
                border: Border.all(
                  color: border,
                  width: inPreview || isToday ? 1.8 : 1,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '$dayNumber',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: isToday ? FontWeight.w900 : FontWeight.w700,
                      color: isPast
                          ? colors.onSurfaceVariant.withValues(alpha: 0.5)
                          : (isToday ? colors.primary : colors.onSurface),
                    ),
                  ),
                  if (dayItems.isNotEmpty)
                    SizedBox(
                      height: 24,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          BorrowerAvatar(
                            name: dayItems.first.requesterName,
                            client: widget.client,
                            avatarPath: dayItems.first.requesterAvatarPath,
                            size: 22,
                            borderColor: dayItems.first.isApproved
                                ? status.foreground[HulamTone.success]
                                : status.foreground[HulamTone.attention],
                            borderWidth: 1.5,
                          ),
                          if (dayItems.length > 1) ...[
                            const SizedBox(width: 1),
                            Text(
                              '+${dayItems.length - 1}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ],
                      ),
                    )
                  else if (blocked)
                    Icon(
                      Icons.block_rounded,
                      size: 13,
                      color: colors.onSurfaceVariant.withValues(alpha: 0.6),
                    )
                  else
                    const SizedBox(height: 14),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DraggableBorrowerChip extends StatelessWidget {
  const _DraggableBorrowerChip({
    required this.item,
    required this.client,
    required this.selected,
    this.onTap,
  });

  final ListingApplicantScheduleItem item;
  final SupabaseClient client;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);
    final ring = item.isApproved
        ? status.foreground[HulamTone.success]!
        : status.foreground[HulamTone.attention]!;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(HulamRadius.md),
      child: Container(
        width: 224,
        padding: const EdgeInsets.all(HulamSpace.sm + 2),
        decoration: BoxDecoration(
          color: selected
              ? colors.primaryContainer.withValues(alpha: 0.45)
              : colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(HulamRadius.md),
          border: Border.all(
            color: selected ? colors.primary : colors.outlineVariant,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                BorrowerAvatar(
                  name: item.requesterName,
                  client: client,
                  avatarPath: item.requesterAvatarPath,
                  size: 34,
                  borderColor: ring,
                  borderWidth: 2,
                ),
                const SizedBox(width: HulamSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.requesterName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${formatShortDateRange(item.startDate, item.endDate)} · ${item.durationDays}d',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (item.canReschedule)
                  Icon(
                    Icons.drag_indicator_rounded,
                    size: 16,
                    color: colors.onSurfaceVariant,
                  ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: BorrowerTrustBadge(
                      summary: item.trustSummary,
                      compact: true,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  item.isApproved ? 'Approved' : 'Pending',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: ring,
                    fontWeight: FontWeight.w800,
                    fontSize: 10.5,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
