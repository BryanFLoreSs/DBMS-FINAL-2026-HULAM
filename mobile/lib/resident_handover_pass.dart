import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'resident_theme.dart';
import 'resident_ui.dart';

/// Parsed view model for a HULAM booking handover, derived purely from the
/// existing `equipment_requests` and `equipment_transactions` rows.
class HandoverPassData {
  const HandoverPassData({
    required this.requestId,
    required this.itemName,
    required this.reference,
    required this.offerType,
    required this.isOwner,
    required this.startDate,
    required this.endDate,
    required this.statusLabel,
    required this.requestStatus,
    required this.transactionStatus,
    required this.depositConfirmedAt,
    required this.releasedAt,
    required this.returnDueAt,
    required this.returnedAt,
    required this.isOverdue,
  });

  factory HandoverPassData.fromRow(
    Map<String, dynamic> request, {
    required bool isOwner,
    DateTime? now,
  }) {
    final transaction = switch (request['equipment_transactions']) {
      [final Map<String, dynamic> row] => row,
      final Map<String, dynamic> row => row,
      _ => null,
    };
    final txStatus = transaction?['transaction_status'] as String?;
    final reqStatus = (request['request_status'] as String?) ?? 'pending';
    final statusLabel = switch (txStatus) {
      'awaiting_release' => 'Awaiting pickup',
      'released' => 'Released',
      'returned' => 'Returned',
      _ => switch (reqStatus) {
        'approved' => 'Approved',
        'declined' => 'Declined',
        _ => 'Pending',
      },
    };
    final offerType = request['request_type'] == 'rent'
        ? 'Rental'
        : 'Borrowing';
    final requestId = request['request_id'] as int;
    final itemName = switch (request['equipment_listings']) {
      {'item_name': final String name} => name,
      _ => null,
    };
    final returnDueAt = transaction?['return_due_at'] as String?;
    final isOverdue =
        txStatus == 'released' &&
        returnDueAt != null &&
        DateTime.parse(returnDueAt).isBefore(now ?? DateTime.now());

    return HandoverPassData(
      requestId: requestId,
      itemName: itemName,
      reference: '$offerType request #$requestId',
      offerType: offerType,
      isOwner: isOwner,
      startDate: request['requested_start_date'] as String,
      endDate: request['requested_end_date'] as String,
      statusLabel: statusLabel,
      requestStatus: reqStatus,
      transactionStatus: txStatus,
      depositConfirmedAt: transaction?['deposit_confirmed_at'] as String?,
      releasedAt: transaction?['released_at'] as String?,
      returnDueAt: returnDueAt,
      returnedAt: transaction?['returned_at'] as String?,
      isOverdue: isOverdue,
    );
  }

  final int requestId;
  final String? itemName;
  final String reference;
  final String offerType;
  final bool isOwner;
  final String startDate;
  final String endDate;
  final String statusLabel;
  final String requestStatus;
  final String? transactionStatus;
  final String? depositConfirmedAt;
  final String? releasedAt;
  final String? returnDueAt;
  final String? returnedAt;
  final bool isOverdue;

  String get displayTitle => itemName ?? reference;
  String get roleLabel => isOwner ? 'Lending' : 'Borrowing';
  bool get isDeclined => statusLabel == 'Declined';
  bool get isReturned => statusLabel == 'Returned';
  bool get isHistory => isDeclined || isReturned;

  /// Current handover step (1..4). 5 means completed (all 4 notches done).
  int get currentStep {
    if (isReturned) return 5;
    if (isDeclined) return 1;
    if (transactionStatus == 'released') return 4;
    if (transactionStatus == 'awaiting_release') {
      return depositConfirmedAt == null ? 2 : 3;
    }
    return 1;
  }

  bool get isAwaitingDeposit =>
      transactionStatus == 'awaiting_release' && depositConfirmedAt == null;

  bool get isReadyToRelease =>
      transactionStatus == 'awaiting_release' && depositConfirmedAt != null;

  bool get isYourTurn =>
      isOwner &&
      !isHistory &&
      (statusLabel == 'Pending' ||
          statusLabel == 'Approved' ||
          transactionStatus == 'awaiting_release' ||
          transactionStatus == 'released');

  bool get canDecline => isOwner && statusLabel == 'Pending';

  (String label, String rpcAction)? get ownerPrimaryAction {
    if (!isOwner) return null;
    return switch (statusLabel) {
      'Pending' || 'Approved' => ('Approve request', 'approve'),
      'Awaiting pickup' =>
        depositConfirmedAt == null
            ? ('Confirm deposit received', 'confirm_deposit')
            : ('Release item now', 'release'),
      'Released' => ('Mark item returned', 'return'),
      _ => null,
    };
  }

  HulamTone get statusTone {
    if (isOverdue || isDeclined) return HulamTone.danger;
    if (isReturned) return HulamTone.success;
    if (isYourTurn) return HulamTone.attention;
    return HulamTone.info;
  }

  String get turnBannerTitle {
    if (isOverdue) return 'Overdue · Past return deadline';
    if (isReturned) return 'Completed · Returned';
    if (isDeclined) return 'Closed · Request declined';
    if (isOwner) return 'Your turn · Step $currentStep of 4';
    return 'Waiting on owner · Step $currentStep of 4';
  }

  String get activeStepHeading {
    if (isOverdue) {
      return isOwner ? 'Item is overdue for return' : 'Return is overdue';
    }
    if (isReturned) return 'Handover completed';
    if (isDeclined) return 'Request declined';
    return switch (currentStep) {
      1 =>
        isOwner ? 'Approve or decline request' : 'Waiting for owner approval',
      2 => isOwner ? 'In-person deposit' : 'Settle deposit in person',
      3 => isOwner ? 'Release item for pickup' : 'Ready for pickup',
      _ => isOwner ? 'Track return' : 'Item in your care',
    };
  }

  String get activeStepBody {
    if (isOverdue) {
      return isOwner
          ? 'The 11:59 PM return deadline has passed. Follow up with your neighbor and mark the item returned once it is back in hand.'
          : 'The 11:59 PM return deadline has passed. Return the item to the owner as soon as possible so they can close this booking.';
    }
    if (isReturned) {
      return 'This equipment has been returned and any remaining dates are free again.';
    }
    if (isDeclined) {
      return 'This request was declined. You can browse other available Barangay 10 listings anytime.';
    }
    return switch (currentStep) {
      1 =>
        isOwner
            ? 'Approving reserves these dates and opens the in-person deposit step.'
            : 'Your request has been sent. Once the owner approves, you can arrange the in-person deposit.',
      2 =>
        isOwner
            ? 'Deposits are settled face-to-face. Confirm receipt once your neighbor hands it over to unlock item release.'
            : 'Hand over the agreed deposit to the owner in person. They will confirm receipt here to unlock pickup.',
      3 =>
        isOwner
            ? 'Deposit is confirmed. Tap below once you hand the item over for pickup.'
            : 'Deposit is confirmed. Meet the owner in person so they can record item release.',
      _ =>
        isOwner
            ? 'Tap below as soon as the item is returned. Returning early frees remaining dates.'
            : 'Return the item before 11:59 PM on the last booked day. The owner will mark it returned here.',
    };
  }
}

/// 4-segment progress meter matching the locked High-Contrast Field Pass design.
class HulamNotchMeter extends StatelessWidget {
  const HulamNotchMeter({
    super.key,
    required this.currentStep,
    this.isOverdue = false,
    this.isDeclined = false,
    this.onDarkHeader = false,
    this.height = 6,
  });

  final int currentStep;
  final bool isOverdue;
  final bool isDeclined;
  final bool onDarkHeader;
  final double height;

  @override
  Widget build(BuildContext context) {
    final status = HulamStatusColors.of(context);
    final semanticLabel = isDeclined
        ? 'Request declined'
        : isOverdue
        ? 'Step 4 of 4, overdue'
        : currentStep >= 5
        ? 'Completed, 4 of 4 steps done'
        : 'Step $currentStep of 4';

    return Semantics(
      label: semanticLabel,
      child: Row(
        children: List.generate(4, (index) {
          final stepNum = index + 1;
          Color color;
          if (isDeclined) {
            color = stepNum == 1
                ? (onDarkHeader
                      ? const Color(0xfff4b3a7)
                      : status.foreground[HulamTone.danger]!)
                : (onDarkHeader
                      ? Colors.white.withValues(alpha: 0.22)
                      : const Color(0xffe3e8e4));
          } else if (stepNum < currentStep) {
            color = onDarkHeader
                ? const Color(0xff6ad499)
                : status.foreground[HulamTone.success]!;
          } else if (stepNum == currentStep) {
            if (isOverdue) {
              color = onDarkHeader
                  ? const Color(0xfff4b3a7)
                  : status.foreground[HulamTone.danger]!;
            } else {
              color = onDarkHeader ? const Color(0xfffdebcf) : forest;
            }
          } else {
            color = onDarkHeader
                ? Colors.white.withValues(alpha: 0.22)
                : const Color(0xffe3e8e4);
          }

          return Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: index < 3 ? 6 : 0),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: SizedBox(height: height),
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// Full Field Pass hero screen for completing or tracking a booking handover.
class ResidentHandoverPassScreen extends StatefulWidget {
  const ResidentHandoverPassScreen({
    super.key,
    required this.client,
    required this.initialData,
  });

  final SupabaseClient client;
  final HandoverPassData initialData;

  @override
  State<ResidentHandoverPassScreen> createState() =>
      _ResidentHandoverPassScreenState();
}

class _ResidentHandoverPassScreenState
    extends State<ResidentHandoverPassScreen> {
  late HandoverPassData _data = widget.initialData;
  bool _busy = false;
  String? _errorMessage;
  bool _changed = false;

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    try {
      final row = await widget.client
          .from('equipment_requests')
          .select(
            'request_id, request_type, request_status, requested_start_date, '
            'requested_end_date, equipment_transactions(transaction_status, '
            'released_at, return_due_at, returned_at, deposit_confirmed_at), '
            'equipment_listings(item_name)',
          )
          .eq('request_id', _data.requestId)
          .single();
      if (!mounted) return;
      setState(() {
        _data = HandoverPassData.fromRow(row, isOwner: _data.isOwner);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not refresh handover status. Check your connection and try again.';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _advance(String action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    try {
      await widget.client.rpc(
        'advance_equipment_request',
        params: {'target_request_id': _data.requestId, 'action': action},
      );
      _changed = true;
      final row = await widget.client
          .from('equipment_requests')
          .select(
            'request_id, request_type, request_status, requested_start_date, '
            'requested_end_date, equipment_transactions(transaction_status, '
            'released_at, return_due_at, returned_at, deposit_confirmed_at), '
            'equipment_listings(item_name)',
          )
          .eq('request_id', _data.requestId)
          .single();
      if (!mounted) return;
      setState(() {
        _data = HandoverPassData.fromRow(row, isOwner: _data.isOwner);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not complete that step. Check your connection, dates, and deposit status, then try again.';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decline() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Decline this request?'),
        content: const Text(
          'Your neighbor will see that this request was declined.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Decline'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    try {
      await widget.client.rpc(
        'decline_equipment_request',
        params: {'target_request_id': _data.requestId},
      );
      _changed = true;
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not decline the request. Please try again.';
        _busy = false;
      });
    }
  }

  String _formatDate(BuildContext context, String value) =>
      MaterialLocalizations.of(context).formatMediumDate(DateTime.parse(value));

  String _formatTimestamp(BuildContext context, String value) {
    final loc = MaterialLocalizations.of(context);
    final localTime = DateTime.parse(value).toLocal();
    final time = loc.formatTimeOfDay(
      TimeOfDay.fromDateTime(localTime),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '${loc.formatMediumDate(localTime)} · $time';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = HulamStatusColors.of(context);
    final data = _data;
    final primaryAction = data.ownerPrimaryAction;
    final tone = data.statusTone;
    final topBg = status.background[tone]!;
    final topFg = status.foreground[tone]!;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) {
          Navigator.pop(context, _changed);
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xfff3f4f2),
        body: SafeArea(
          child: Column(
            children: [
              // High-Contrast Field Pass Header
              Container(
                width: double.infinity,
                color: forest,
                padding: const EdgeInsets.fromLTRB(
                  HulamSpace.lg,
                  HulamSpace.sm,
                  HulamSpace.lg,
                  HulamSpace.xl,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        TextButton.icon(
                          onPressed: _busy
                              ? null
                              : () => Navigator.pop(context, _changed),
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xffd7e8df),
                            minimumSize: const Size(48, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                          ),
                          icon: const Icon(Icons.arrow_back_rounded, size: 18),
                          label: const Text('Back'),
                        ),
                        const Spacer(),
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: HulamSpace.md,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.24),
                              ),
                            ),
                            child: Text(
                              '${data.roleLabel} · ${data.offerType}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: HulamSpace.sm),
                    HulamNotchMeter(
                      currentStep: data.currentStep,
                      isOverdue: data.isOverdue,
                      isDeclined: data.isDeclined,
                      onDarkHeader: true,
                    ),
                    const SizedBox(height: HulamSpace.md),
                    Text(
                      data.displayTitle,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: HulamSpace.md),
                    Row(
                      children: [
                        Expanded(
                          child: _HeaderMetaCard(
                            label: 'Booked dates',
                            value:
                                '${_formatDate(context, data.startDate)} – ${_formatDate(context, data.endDate)}',
                          ),
                        ),
                        const SizedBox(width: HulamSpace.sm),
                        Expanded(
                          child: _HeaderMetaCard(
                            label: 'Reference',
                            value: data.reference,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              // Overlapping sheet body with strict 1 → 2 → 3 → 4 chronological flow
              Expanded(
                child: Transform.translate(
                  offset: const Offset(0, -14),
                  child: Container(
                    width: double.infinity,
                    decoration: const BoxDecoration(
                      color: Color(0xfff3f4f2),
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(22),
                      ),
                    ),
                    child: RefreshIndicator(
                      onRefresh: _refresh,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(
                          HulamSpace.lg,
                          HulamSpace.lg,
                          HulamSpace.lg,
                          HulamSpace.xl,
                        ),
                        children: [
                          // Completed steps above the active step (chronological order)
                          if (!data.isDeclined && data.currentStep > 1)
                            _CompletedStepPill(
                              title: '1. Request approved',
                              subtitle: 'Approved',
                            ),
                          if (!data.isDeclined && data.currentStep > 2) ...[
                            const SizedBox(height: HulamSpace.sm),
                            _CompletedStepPill(
                              title: '2. In-person deposit confirmed',
                              subtitle: data.depositConfirmedAt != null
                                  ? _formatTimestamp(
                                      context,
                                      data.depositConfirmedAt!,
                                    )
                                  : 'Confirmed',
                            ),
                          ],
                          if (!data.isDeclined && data.currentStep > 3) ...[
                            const SizedBox(height: HulamSpace.sm),
                            _CompletedStepPill(
                              title: '3. Item released',
                              subtitle: data.releasedAt != null
                                  ? _formatTimestamp(context, data.releasedAt!)
                                  : 'Released',
                            ),
                          ],
                          if (!data.isDeclined && data.currentStep > 1)
                            const SizedBox(height: HulamSpace.md),

                          // Active Step + Fused Lock Bridge Card
                          Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: data.isOverdue
                                    ? status.foreground[HulamTone.danger]!
                                    : forest,
                                width: 2,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Semantics(
                                  liveRegion: true,
                                  child: Container(
                                    width: double.infinity,
                                    color: topBg,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: HulamSpace.md + 2,
                                      vertical: HulamSpace.sm + 2,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          data.isOverdue
                                              ? Icons.warning_amber_rounded
                                              : HulamStatusChip.defaultIcon(
                                                  tone,
                                                ),
                                          size: 16,
                                          color: topFg,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            data.turnBannerTitle,
                                            style: theme.textTheme.labelMedium
                                                ?.copyWith(
                                                  color: topFg,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(HulamSpace.lg),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        data.activeStepHeading,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w800,
                                            ),
                                      ),
                                      const SizedBox(height: HulamSpace.xs + 2),
                                      Text(
                                        data.activeStepBody,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              color: theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                      ),
                                      if (data.returnDueAt
                                          case final String due) ...[
                                        const SizedBox(height: HulamSpace.sm),
                                        Text(
                                          'Return due ${_formatTimestamp(context, due)}',
                                          style: theme.textTheme.labelMedium
                                              ?.copyWith(
                                                color: data.isOverdue
                                                    ? status
                                                          .foreground[HulamTone
                                                          .danger]
                                                    : theme
                                                          .colorScheme
                                                          .onSurfaceVariant,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ],
                                      if (data.returnedAt
                                          case final String returned) ...[
                                        const SizedBox(height: HulamSpace.xs),
                                        Text(
                                          'Returned ${_formatTimestamp(context, returned)}',
                                          style: theme.textTheme.labelMedium
                                              ?.copyWith(
                                                color:
                                                    status.foreground[HulamTone
                                                        .success],
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ],
                                      if (_errorMessage
                                          case final String err) ...[
                                        const SizedBox(height: HulamSpace.md),
                                        Semantics(
                                          liveRegion: true,
                                          child: Container(
                                            width: double.infinity,
                                            padding: const EdgeInsets.all(
                                              HulamSpace.md,
                                            ),
                                            decoration: BoxDecoration(
                                              color: status
                                                  .background[HulamTone.danger],
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            child: Text(
                                              err,
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                    color:
                                                        status
                                                            .foreground[HulamTone
                                                            .danger],
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                          ),
                                        ),
                                      ],
                                      if (primaryAction case (
                                        final label,
                                        final action,
                                      )) ...[
                                        const SizedBox(height: HulamSpace.md),
                                        SizedBox(
                                          width: double.infinity,
                                          height: 52,
                                          child: FilledButton(
                                            onPressed: _busy
                                                ? null
                                                : () => _advance(action),
                                            style: FilledButton.styleFrom(
                                              backgroundColor: forest,
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(13),
                                              ),
                                            ),
                                            child: Text(
                                              _busy ? 'Saving…' : label,
                                            ),
                                          ),
                                        ),
                                      ] else if (!data.isHistory) ...[
                                        const SizedBox(height: HulamSpace.md),
                                        SizedBox(
                                          width: double.infinity,
                                          height: 48,
                                          child: OutlinedButton.icon(
                                            onPressed: _busy ? null : _refresh,
                                            icon: const Icon(
                                              Icons.refresh_rounded,
                                              size: 18,
                                            ),
                                            label: Text(
                                              _busy
                                                  ? 'Refreshing…'
                                                  : 'Refresh handover status',
                                            ),
                                          ),
                                        ),
                                      ],
                                      if (data.canDecline) ...[
                                        const SizedBox(height: HulamSpace.sm),
                                        SizedBox(
                                          width: double.infinity,
                                          height: 48,
                                          child: OutlinedButton(
                                            onPressed: _busy ? null : _decline,
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: status
                                                  .foreground[HulamTone.danger],
                                            ),
                                            child: const Text(
                                              'Decline request',
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                // Fused Lock Bridge for Step 2 (Deposit → Locked Release)
                                if (data.isAwaitingDeposit)
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: HulamSpace.md + 2,
                                      vertical: HulamSpace.md,
                                    ),
                                    decoration: const BoxDecoration(
                                      color: Color(0xfff7f9f7),
                                      border: Border(
                                        top: BorderSide(
                                          color: Color(0xffbfc9c2),
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(
                                          Icons.lock_outline_rounded,
                                          size: 18,
                                          color: Color(0xff505e56),
                                        ),
                                        const SizedBox(width: HulamSpace.sm),
                                        Expanded(
                                          child: Text(
                                            '3. Release item is locked until the owner confirms deposit receipt.',
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  color: const Color(
                                                    0xff4b5952,
                                                  ),
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),

                          // Upcoming steps below the active card
                          if (!data.isDeclined && data.currentStep < 4) ...[
                            const SizedBox(height: HulamSpace.md),
                            _UpcomingStepTile(
                              stepNumber: 4,
                              title: '4. Mark returned',
                              subtitle: 'Due 11:59 PM on the last booked day. Early return frees remaining dates.',
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderMetaCard extends StatelessWidget {
  const _HeaderMetaCard({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: HulamSpace.md,
      vertical: HulamSpace.sm,
    ),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: const Color(0xffc2dacd)),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelLarge
              ?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}

class _CompletedStepPill extends StatelessWidget {
  const _CompletedStepPill({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final status = HulamStatusColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: HulamSpace.md,
        vertical: HulamSpace.sm + 2,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xffc7e2d1)),
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: status.background[HulamTone.success],
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              Icons.check_rounded,
              size: 16,
              color: status.foreground[HulamTone.success],
            ),
          ),
          const SizedBox(width: HulamSpace.sm + 2),
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          Text(
            subtitle,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _UpcomingStepTile extends StatelessWidget {
  const _UpcomingStepTile({
    required this.stepNumber,
    required this.title,
    required this.subtitle,
  });

  final int stepNumber;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(HulamSpace.md + 2),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xffdde3de)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xffeaeeeb),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            '$stepNumber',
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(width: HulamSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.labelLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
