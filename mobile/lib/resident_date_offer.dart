import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'resident_listing_schedule.dart';
import 'resident_theme.dart';

/// Opens the early-dates offer for [offerId] in a bottom sheet.
///
/// Returns true when the borrower accepted, false when they declined, and
/// null when they closed the sheet without answering.
Future<bool?> showDateOfferSheet(
  BuildContext context, {
  required SupabaseClient client,
  required int offerId,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => DateOfferSheet(client: client, offerId: offerId),
  );
}

/// One early-dates offer as returned by `get_my_date_offer`.
class DateOffer {
  const DateOffer({
    required this.listingName,
    required this.status,
    required this.newStart,
    required this.newEnd,
    required this.oldStart,
    required this.oldEnd,
    required this.expiresAt,
  });

  final String listingName;
  final String status;
  final DateTime newStart;
  final DateTime newEnd;
  final DateTime oldStart;
  final DateTime oldEnd;
  final DateTime expiresAt;

  bool get isOpen => status == 'open';

  static DateOffer? fromRow(Map<String, dynamic> row) {
    DateTime? date(String key) => DateTime.tryParse('${row[key] ?? ''}');
    final newStart = date('new_start');
    final newEnd = date('new_end');
    final oldStart = date('old_start');
    final oldEnd = date('old_end');
    final expiresAt = date('expires_at');
    if (newStart == null ||
        newEnd == null ||
        oldStart == null ||
        oldEnd == null ||
        expiresAt == null) {
      return null;
    }
    return DateOffer(
      listingName: (row['listing_name'] as String?)?.trim() ?? 'This item',
      status: (row['offer_status'] as String?) ?? 'void',
      newStart: newStart,
      newEnd: newEnd,
      oldStart: oldStart,
      oldEnd: oldEnd,
      expiresAt: expiresAt.toLocal(),
    );
  }
}

class DateOfferSheet extends StatefulWidget {
  const DateOfferSheet({
    super.key,
    required this.client,
    required this.offerId,
  });

  final SupabaseClient client;
  final int offerId;

  @override
  State<DateOfferSheet> createState() => _DateOfferSheetState();
}

class _DateOfferSheetState extends State<DateOfferSheet> {
  late Future<DateOffer?> _offer = _load();
  String? _actionError;
  String? _busyAction;

  Future<DateOffer?> _load() async {
    final rows = await widget.client.rpc(
      'get_my_date_offer',
      params: {'p_offer_id': widget.offerId},
    );
    if (rows is List && rows.isNotEmpty && rows.first is Map) {
      return DateOffer.fromRow(Map<String, dynamic>.from(rows.first as Map));
    }
    return null;
  }

  Future<void> _respond(String rpc, {required bool accepted}) async {
    setState(() {
      _busyAction = rpc;
      _actionError = null;
    });
    try {
      await widget.client.rpc(rpc, params: {'p_offer_id': widget.offerId});
      if (!mounted) return;
      Navigator.of(context).pop(accepted);
    } on PostgrestException catch (error) {
      if (!mounted) return;
      setState(() {
        _busyAction = null;
        _actionError = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busyAction = null;
        _actionError = 'Could not send your answer. Check your connection.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          HulamSpace.xl,
          0,
          HulamSpace.xl,
          HulamSpace.xl,
        ),
        child: FutureBuilder<DateOffer?>(
          future: _offer,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.all(HulamSpace.xxl),
                child: Center(
                  child: CircularProgressIndicator(
                    semanticsLabel: 'Loading offer',
                  ),
                ),
              );
            }
            if (snapshot.hasError) {
              return _Message(
                text: 'Could not load this offer.',
                actionLabel: 'Try again',
                onAction: () => setState(() => _offer = _load()),
              );
            }
            final offer = snapshot.data;
            if (offer == null) {
              return const _Message(text: 'This offer is no longer available.');
            }
            return _OfferBody(
              offer: offer,
              busyAction: _busyAction,
              error: _actionError,
              onAccept: () => _respond('accept_date_offer', accepted: true),
              onDecline: () => _respond('decline_date_offer', accepted: false),
            );
          },
        ),
      ),
    );
  }
}

class _OfferBody extends StatelessWidget {
  const _OfferBody({
    required this.offer,
    required this.busyAction,
    required this.error,
    required this.onAccept,
    required this.onDecline,
  });

  final DateOffer offer;
  final String? busyAction;
  final String? error;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final busy = busyAction != null;
    final expires = offer.expiresAt;
    final deadline = expires.hour == 0 && expires.minute == 0
        ? 'midnight tonight'
        : TimeOfDay.fromDateTime(expires).format(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${offer.listingName} is available early',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: HulamSpace.sm),
        Text(
          offer.isOpen
              ? 'It came back early. Move your booking to start today? '
                    'It keeps the same number of days. Reply by $deadline.'
              : 'This offer is closed',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: HulamSpace.lg),
        _DateRow(
          label: 'Your booking',
          value: formatShortDateRange(offer.oldStart, offer.oldEnd),
        ),
        const SizedBox(height: HulamSpace.sm),
        _DateRow(
          label: 'New dates',
          value: formatShortDateRange(offer.newStart, offer.newEnd),
          emphasize: true,
        ),
        if (error case final message?) ...[
          const SizedBox(height: HulamSpace.md),
          Semantics(
            liveRegion: true,
            child: Text(message, style: TextStyle(color: colors.error)),
          ),
        ],
        if (offer.isOpen) ...[
          const SizedBox(height: HulamSpace.xl),
          SizedBox(
            height: 48,
            child: FilledButton(
              onPressed: busy ? null : onAccept,
              child: busyAction == 'accept_date_offer'
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Accept'),
            ),
          ),
          const SizedBox(height: HulamSpace.sm),
          SizedBox(
            height: 48,
            child: OutlinedButton(
              onPressed: busy ? null : onDecline,
              child: busyAction == 'decline_date_offer'
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Decline'),
            ),
          ),
        ],
      ],
    );
  }
}

class _DateRow extends StatelessWidget {
  const _DateRow({
    required this.label,
    required this.value,
    this.emphasize = false,
  });

  final String label;
  final String value;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Row(
        children: [
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
          Text(
            value,
            style: emphasize
                ? theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.primary,
                  )
                : theme.textTheme.titleMedium,
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.actionLabel, this.onAction});

  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: HulamSpace.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: HulamSpace.md),
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}
