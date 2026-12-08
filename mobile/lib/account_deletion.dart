import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'resident_theme.dart';

/// The resident's latest account deletion request, if any.
class AccountDeletionRequest {
  const AccountDeletionRequest({required this.status, this.requestedAt});

  factory AccountDeletionRequest.fromJson(Map<String, dynamic> json) =>
      AccountDeletionRequest(
        status: json['status'] as String? ?? 'pending',
        requestedAt: DateTime.tryParse(json['requested_at'] as String? ?? '')
            ?.toLocal(),
      );

  final String status;
  final DateTime? requestedAt;

  bool get isPending => status == 'pending';
}

/// Profile row that lets a resident request (or withdraw a request for)
/// deletion of their account. Administrators carry out the request.
class AccountDeletionTile extends StatefulWidget {
  const AccountDeletionTile({super.key, required this.client});

  final SupabaseClient client;

  @override
  State<AccountDeletionTile> createState() => _AccountDeletionTileState();
}

class _AccountDeletionTileState extends State<AccountDeletionTile> {
  AccountDeletionRequest? _request;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await widget.client.rpc('get_my_account_deletion_request');
      if (!mounted) return;
      final list = rows is List ? rows : const [];
      setState(() {
        _request = list.isEmpty
            ? null
            : AccountDeletionRequest.fromJson(
                Map<String, dynamic>.from(list.first as Map),
              );
        _loading = false;
      });
    } catch (_) {
      // The row still works without status; the request call reports errors.
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(
    Future<void> Function(SupabaseClient) action,
    String ok,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action(widget.client);
      await _load();
      messenger.showSnackBar(SnackBar(content: Text(ok)));
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Could not send your request. Check your connection and try again.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openRequestSheet() async {
    final reason = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _RequestDeletionSheet(),
    );
    if (reason == null || !mounted) return;
    await _run(
      (client) => client.rpc(
        'request_my_account_deletion',
        params: {'p_reason': reason.isEmpty ? null : reason},
      ),
      'Deletion request sent. An administrator will review it.',
    );
  }

  Future<void> _confirmCancel() async {
    final cancel = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cancel deletion request?'),
        content: const Text('Your account will stay open.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep request'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Cancel request'),
          ),
        ],
      ),
    );
    if (cancel != true || !mounted) return;
    await _run(
      (client) => client.rpc('cancel_my_account_deletion_request'),
      'Deletion request cancelled.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final danger = HulamStatusColors.of(context).foreground[HulamTone.danger];
    final pending = _request?.isPending ?? false;
    final requestedAt = _request?.requestedAt;
    return ListTile(
      key: const ValueKey('account_deletion_tile'),
      enabled: !_loading && !_busy,
      leading: Icon(Icons.person_remove_outlined, color: danger),
      title: Text(
        pending ? 'Deletion requested' : 'Delete my account',
        style: TextStyle(color: danger, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        _busy
            ? 'Sending…'
            : pending
            ? 'Requested ${requestedAt == null ? '' : _shortDate(requestedAt)}'
                  ' · Tap to cancel'
            : 'Ask an administrator to remove your account',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: pending ? _confirmCancel : _openRequestSheet,
    );
  }

  static String _shortDate(DateTime date) {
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
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }
}

/// Explains what deletion does and collects an optional reason. Pops with
/// the trimmed reason (possibly empty) on confirm, or null on dismiss.
class _RequestDeletionSheet extends StatefulWidget {
  const _RequestDeletionSheet();

  @override
  State<_RequestDeletionSheet> createState() => _RequestDeletionSheetState();
}

class _RequestDeletionSheetState extends State<_RequestDeletionSheet> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final danger = HulamStatusColors.of(context).foreground[HulamTone.danger];
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          HulamSpace.lg,
          0,
          HulamSpace.lg,
          HulamSpace.lg + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Delete your HULAM account?',
                style: theme.textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: HulamSpace.sm),
            Text(
              'An administrator will review your request. Before sending it:',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: HulamSpace.sm),
            for (final line in const [
              'Return any borrowed items and finish open bookings first.',
              'If you have no listings or bookings, your account and sign-in '
                  'are deleted.',
              'If you have past listings or bookings, your account is closed '
                  'and you can no longer sign in. Booking and payment records '
                  'are kept as the Privacy Policy describes.',
              'You can cancel the request until an administrator acts on it.',
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: HulamSpace.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Text('•  ', style: theme.textTheme.bodyMedium),
                    ),
                    Expanded(
                      child: Text(line, style: theme.textTheme.bodyMedium),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: HulamSpace.md),
            TextField(
              controller: _reason,
              maxLength: 500,
              maxLines: 3,
              minLines: 1,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Reason (optional)'),
            ),
            const SizedBox(height: HulamSpace.sm),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: danger),
              onPressed: () => Navigator.pop(context, _reason.text.trim()),
              child: const Text('Request deletion'),
            ),
            const SizedBox(height: HulamSpace.xs),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Keep my account'),
            ),
          ],
        ),
      ),
    );
  }
}
