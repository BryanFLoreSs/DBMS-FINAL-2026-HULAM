import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'resident_app_bar.dart';
import 'resident_theme.dart';
import 'resident_ui.dart';

/// Secure phone-native Admin console for both System Admins (`administrator`)
/// and Web Admins (`web_admin`), backed by the same Supabase RBAC policies.
class MobileAdminScreen extends StatefulWidget {
  const MobileAdminScreen({
    super.key,
    required this.client,
    required this.adminUserId,
    required this.adminName,
    required this.accountRole,
    required this.signingOut,
    required this.onSignOut,
  });

  final SupabaseClient client;
  final int adminUserId;
  final String adminName;
  final String accountRole;
  final bool signingOut;
  final VoidCallback onSignOut;

  @override
  State<MobileAdminScreen> createState() => _MobileAdminScreenState();
}

class _MobileAdminScreenState extends State<MobileAdminScreen> {
  int _tab =
      0; // 0 = Listings, 1 = Transactions, 2 = Accounts (System Admin only)
  String _listingFilter = 'pending'; // 'pending' or 'all'
  String _accountFilter = 'all'; // 'all', 'pending_id', 'web_admin'
  bool _loading = true;
  bool _acting = false;
  String? _error;
  PostgrestList _rows = const [];
  Map<String, dynamic>? _feeSummary;

  bool get _isSystemAdmin => widget.accountRole == 'administrator';

  static String _reviewOutcomeOf(Map<String, dynamic> row) {
    final reviews = row['listing_reviews'];
    return reviews is List && reviews.isNotEmpty
        ? (reviews.first as Map)['review_outcome'] as String? ?? 'pending'
        : 'pending';
  }

  static String _reviewLabel(String outcome) => switch (outcome) {
    'approved' => 'Approved',
    'rejected' => 'Rejected',
    _ => 'Pending review',
  };

  static String _offerLabel(Map<String, dynamic> row) {
    final rate = num.tryParse('${row['rental_rate'] ?? ''}');
    final unit = (row['rate_unit'] as String?) ?? 'day';
    final formattedRate = rate == null ? '' : '${_peso(rate)}/$unit';
    return switch (row['offer_type']) {
      'rent' => formattedRate.isEmpty ? 'Rent' : '$formattedRate · Rent',
      'both' =>
        formattedRate.isEmpty
            ? 'Borrow or rent'
            : '$formattedRate · Borrow or rent',
      _ => 'Free to borrow',
    };
  }

  static (String, HulamTone) _transactionBadge(Map<String, dynamic> row) {
    final status = '${row['transaction_status'] ?? ''}';
    final dueRaw = row['return_due_at'] as String?;
    final due = dueRaw == null ? null : DateTime.tryParse(dueRaw);
    final isOverdue =
        status == 'released' && due != null && due.isBefore(DateTime.now());
    if (isOverdue) return ('Overdue', HulamTone.danger);
    return switch (status) {
      'awaiting_release' => ('Awaiting pickup', HulamTone.attention),
      'released' => ('With borrower', HulamTone.info),
      'returned' => ('Returned', HulamTone.success),
      _ => (status.isEmpty ? 'Unknown' : status, HulamTone.neutral),
    };
  }

  static String _paymentLabel(String? status) => switch (status) {
    'paid' => 'Paid (PayMongo)',
    'pending' => 'Payment pending',
    'failed' => 'Payment failed',
    'waived' => 'Free borrow',
    _ => 'Unpaid',
  };

  Future<bool> _confirmAction({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result == true;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (_tab == 0) {
        final data = await widget.client
            .from('equipment_listings')
            .select(
              'listing_id, item_name, description, offer_type, rental_rate, '
              'rate_unit, listing_status, owner:user_accounts(full_name), '
              'listing_reviews(review_outcome, notes)',
            )
            .order('listing_id', ascending: false)
            .limit(100);
        if (!mounted) return;
        setState(() {
          _rows = data;
          _loading = false;
        });
      } else if (_tab == 1) {
        final data = await widget.client
            .from('equipment_transactions')
            .select(
              'transaction_id, transaction_status, agreed_rental_fee, '
              'service_fee, payment_status, return_due_at, '
              'equipment_requests(request_type, requester:user_accounts(full_name), '
              'equipment_listings(item_name))',
            )
            .order('transaction_id', ascending: false)
            .limit(50);
        Map<String, dynamic>? summary;
        try {
          final res = await widget.client.rpc('admin_service_fee_summary');
          if (res is List && res.isNotEmpty && res.first is Map) {
            summary = Map<String, dynamic>.from(res.first as Map);
          } else if (res is Map) {
            summary = Map<String, dynamic>.from(res);
          }
        } catch (_) {}
        if (!mounted) return;
        setState(() {
          _rows = data;
          _feeSummary = summary;
          _loading = false;
        });
      } else if (_isSystemAdmin) {
        final data = await widget.client
            .from('user_accounts')
            .select(
              'user_id, full_name, account_role, account_status, '
              'verification_status, id_document_path, verification_notes',
            )
            .inFilter('account_role', ['resident', 'web_admin'])
            .order('user_id', ascending: false)
            .limit(100);
        if (!mounted) return;
        setState(() {
          _rows = data;
          _loading = false;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load records. Pull down or tap Refresh.';
        _loading = false;
      });
    }
  }

  Future<String?> _promptReason(String title, String hint) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Submit'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _runAction(Future<void> Function() op, String success) async {
    if (_acting) return;
    setState(() => _acting = true);
    try {
      await op();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(success)));
      await _load();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Action failed. Please try again.')),
      );
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _reviewListing(Map<String, dynamic> row, String outcome) async {
    String? notes;
    if (outcome == 'rejected') {
      notes = await _promptReason(
        'Reject "${row['item_name']}"',
        'Reason for rejection (required)',
      );
      if (notes == null || notes.isEmpty) return;
    }
    await _runAction(
      () => widget.client.from('listing_reviews').insert({
        'listing_id': row['listing_id'],
        'administrator_id': widget.adminUserId,
        'review_outcome': outcome,
        'notes': notes,
      }),
      outcome == 'approved'
          ? '${row['item_name']} approved.'
          : '${row['item_name']} rejected.',
    );
  }

  Future<void> _openIdDoc(String path) async {
    try {
      final url = await widget.client.storage
          .from('resident-ids')
          .createSignedUrl(path, 600);
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open Barangay ID photo.')),
      );
    }
  }

  static String _peso(num? value) {
    final v = value ?? 0;
    return '₱${v.toStringAsFixed(v % 1 == 0 ? 0 : 2)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final roleLabel = _isSystemAdmin ? 'System Admin' : 'Web Admin';

    return Scaffold(
      appBar: ResidentAppBar(
        title: 'HULAM Admin',
        titleWidget: Row(
          children: [
            const ResidentBrandMark(size: 32),
            const SizedBox(width: HulamSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('HULAM Admin', style: theme.textTheme.titleMedium),
                  Text(
                    '${widget.adminName} · $roleLabel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading || _acting ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
          TextButton(
            onPressed: widget.signingOut ? null : widget.onSignOut,
            child: const Text('Sign out'),
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? HulamStateMessage(
                icon: Icons.cloud_off,
                tone: HulamTone.danger,
                message: _error!,
                actionLabel: 'Retry',
                onAction: _load,
              )
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.all(HulamSpace.md),
                  children: [
                    if (_tab == 1 && _feeSummary != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: HulamSpace.md),
                        padding: const EdgeInsets.all(HulamSpace.md),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(HulamRadius.md),
                          border: Border.all(color: colors.outlineVariant),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Maintainer fees collected',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                  Text(
                                    _peso(
                                      num.tryParse(
                                        '${_feeSummary!['collected_service_fees'] ?? 0}',
                                      ),
                                    ),
                                    style: theme.textTheme.titleLarge?.copyWith(
                                      color: colors.primary,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Pending fees',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                  Text(
                                    _peso(
                                      num.tryParse(
                                        '${_feeSummary!['pending_service_fees'] ?? 0}',
                                      ),
                                    ),
                                    style: theme.textTheme.titleLarge?.copyWith(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (_tab == 0 && _rows.isNotEmpty) ...[
                      Wrap(
                        spacing: HulamSpace.sm,
                        children: [
                          ChoiceChip(
                            label: Text(
                              'Needs review (${_rows.where((r) => _reviewOutcomeOf(r) == 'pending').length})',
                            ),
                            selected: _listingFilter == 'pending',
                            onSelected: (_) =>
                                setState(() => _listingFilter = 'pending'),
                          ),
                          ChoiceChip(
                            label: Text('All listings (${_rows.length})'),
                            selected: _listingFilter == 'all',
                            onSelected: (_) =>
                                setState(() => _listingFilter = 'all'),
                          ),
                        ],
                      ),
                      const SizedBox(height: HulamSpace.sm),
                    ],
                    if (_tab == 2 && _rows.isNotEmpty) ...[
                      Wrap(
                        spacing: HulamSpace.sm,
                        children: [
                          ChoiceChip(
                            label: Text('All (${_rows.length})'),
                            selected: _accountFilter == 'all',
                            onSelected: (_) =>
                                setState(() => _accountFilter = 'all'),
                          ),
                          ChoiceChip(
                            label: Text(
                              'ID Pending (${_rows.where((r) => r['verification_status'] == 'pending').length})',
                            ),
                            selected: _accountFilter == 'pending_id',
                            onSelected: (_) =>
                                setState(() => _accountFilter = 'pending_id'),
                          ),
                          ChoiceChip(
                            label: Text(
                              'Web Admins (${_rows.where((r) => r['account_role'] == 'web_admin').length})',
                            ),
                            selected: _accountFilter == 'web_admin',
                            onSelected: (_) =>
                                setState(() => _accountFilter = 'web_admin'),
                          ),
                        ],
                      ),
                      const SizedBox(height: HulamSpace.sm),
                    ],
                    if (_visibleRows.isEmpty)
                      HulamStateMessage(
                        icon: Icons.check_circle_outline,
                        message: _tab == 0 && _listingFilter == 'pending'
                            ? 'No listings are waiting for review.'
                            : 'No records in this section.',
                      )
                    else
                      for (final row in _visibleRows) _buildRow(context, row),
                  ],
                ),
              ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) {
          if (index == _tab) return;
          setState(() => _tab = index);
          _load();
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: 'Listings',
          ),
          const NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Transactions',
          ),
          if (_isSystemAdmin)
            const NavigationDestination(
              icon: Icon(Icons.verified_user_outlined),
              selectedIcon: Icon(Icons.verified_user),
              label: 'Accounts',
            ),
        ],
      ),
    );
  }

  PostgrestList get _visibleRows {
    if (_tab == 0 && _listingFilter == 'pending') {
      return _rows.where((r) => _reviewOutcomeOf(r) == 'pending').toList();
    }
    if (_tab == 2) {
      if (_accountFilter == 'pending_id') {
        return _rows
            .where((r) => r['verification_status'] == 'pending')
            .toList();
      }
      if (_accountFilter == 'web_admin') {
        return _rows.where((r) => r['account_role'] == 'web_admin').toList();
      }
    }
    return _rows;
  }

  Widget _buildRow(BuildContext context, Map<String, dynamic> row) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (_tab == 0) {
      final latestOutcome = _reviewOutcomeOf(row);
      final ownerName = (row['owner'] as Map?)?['full_name'] ?? 'Unknown';
      return Card(
        margin: const EdgeInsets.only(bottom: HulamSpace.sm),
        child: Padding(
          padding: const EdgeInsets.all(HulamSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${row['item_name']}',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  HulamStatusChip(
                    label: _reviewLabel(latestOutcome),
                    tone: latestOutcome == 'approved'
                        ? HulamTone.success
                        : latestOutcome == 'rejected'
                        ? HulamTone.danger
                        : HulamTone.attention,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Owner: $ownerName · ${_offerLabel(row)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (row['description'] != null) ...[
                const SizedBox(height: 6),
                Text('${row['description']}'),
              ],
              const SizedBox(height: HulamSpace.sm),
              Wrap(
                spacing: HulamSpace.sm,
                children: [
                  FilledButton(
                    onPressed: _acting
                        ? null
                        : () => _reviewListing(row, 'approved'),
                    child: const Text('Approve'),
                  ),
                  OutlinedButton(
                    onPressed: _acting
                        ? null
                        : () => _reviewListing(row, 'rejected'),
                    child: const Text('Reject'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (_tab == 1) {
      final req = (row['equipment_requests'] as Map?) ?? const {};
      final listing = (req['equipment_listings'] as Map?) ?? const {};
      final borrower = (req['requester'] as Map?)?['full_name'] ?? 'Borrower';
      final fee = num.tryParse('${row['service_fee'] ?? 0}') ?? 0;
      final rent = num.tryParse('${row['agreed_rental_fee'] ?? ''}');
      final payLabel = _paymentLabel(row['payment_status'] as String?);
      final (txLabel, txTone) = _transactionBadge(row);
      return Card(
        margin: const EdgeInsets.only(bottom: HulamSpace.sm),
        child: ListTile(
          title: Text('${listing['item_name'] ?? 'Equipment'}'),
          subtitle: Text(
            'Ref #${row['transaction_id']} · $borrower\n'
            '${rent != null ? 'Rent ${_peso(rent)} · Maintainer fee ${_peso(fee)}' : 'Free borrow'} · $payLabel',
          ),
          isThreeLine: true,
          trailing: HulamStatusChip(label: txLabel, tone: txTone),
        ),
      );
    }

    // Accounts & Barangay ID tab (System Admin only)
    final vStatus = (row['verification_status'] as String?) ?? 'verified';
    final docPath = row['id_document_path'] as String?;
    final isWebAdmin = row['account_role'] == 'web_admin';
    final isActive = row['account_status'] == 'active';
    return Card(
      margin: const EdgeInsets.only(bottom: HulamSpace.sm),
      child: Padding(
        padding: const EdgeInsets.all(HulamSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${row['full_name']}',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                HulamStatusChip(
                  label: isWebAdmin ? 'Web Admin' : 'Resident',
                  tone: isWebAdmin ? HulamTone.info : HulamTone.neutral,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: HulamSpace.xs,
              children: [
                HulamStatusChip(
                  label: vStatus == 'verified'
                      ? 'ID Verified'
                      : vStatus == 'rejected'
                      ? 'ID Rejected'
                      : 'ID Pending',
                  tone: vStatus == 'verified'
                      ? HulamTone.success
                      : vStatus == 'rejected'
                      ? HulamTone.danger
                      : HulamTone.attention,
                ),
                HulamStatusChip(
                  label: isActive ? 'Active' : 'Inactive',
                  tone: isActive ? HulamTone.success : HulamTone.neutral,
                ),
              ],
            ),
            const SizedBox(height: HulamSpace.sm),
            Wrap(
              spacing: HulamSpace.xs,
              runSpacing: HulamSpace.xs,
              children: [
                if (docPath != null && docPath.isNotEmpty)
                  OutlinedButton(
                    onPressed: _acting ? null : () => _openIdDoc(docPath),
                    child: const Text('View ID'),
                  ),
                if (vStatus != 'verified')
                  FilledButton(
                    onPressed: _acting
                        ? null
                        : () => _runAction(
                            () => widget.client.rpc(
                              'review_resident_verification',
                              params: {
                                'target_user_id': row['user_id'],
                                'decision': 'verified',
                              },
                            ),
                            '${row['full_name']} verified.',
                          ),
                    child: const Text('Verify ID'),
                  ),
                if (vStatus == 'pending')
                  OutlinedButton(
                    onPressed: _acting
                        ? null
                        : () async {
                            final reason = await _promptReason(
                              'Reject Barangay ID',
                              'Enter reason (required)',
                            );
                            if (reason == null || reason.isEmpty) return;
                            await _runAction(
                              () => widget.client.rpc(
                                'review_resident_verification',
                                params: {
                                  'target_user_id': row['user_id'],
                                  'decision': 'rejected',
                                  'notes': reason,
                                },
                              ),
                              'Barangay ID rejected.',
                            );
                          },
                    child: const Text('Reject ID'),
                  ),
                if (!isWebAdmin)
                  OutlinedButton(
                    onPressed: _acting
                        ? null
                        : () async {
                            final confirmed = await _confirmAction(
                              title: isActive
                                  ? 'Deactivate ${row['full_name']}?'
                                  : 'Activate ${row['full_name']}?',
                              message: isActive
                                  ? 'They will not be able to use HULAM until reactivated.'
                                  : 'They will be able to sign in and use HULAM again.',
                              confirmLabel: isActive
                                  ? 'Deactivate'
                                  : 'Activate',
                            );
                            if (!confirmed) return;
                            await _runAction(
                              () => widget.client.rpc(
                                'set_resident_account_status',
                                params: {
                                  'target_user_id': row['user_id'],
                                  'new_status': isActive
                                      ? 'inactive'
                                      : 'active',
                                },
                              ),
                              '${row['full_name']} is now ${isActive ? 'inactive' : 'active'}.',
                            );
                          },
                    child: Text(isActive ? 'Deactivate' : 'Activate'),
                  ),
                OutlinedButton(
                  onPressed: _acting
                      ? null
                      : () async {
                          final confirmed = await _confirmAction(
                            title: !isWebAdmin
                                ? 'Promote ${row['full_name']} to Web Admin?'
                                : 'Revoke Web Admin from ${row['full_name']}?',
                            message: !isWebAdmin
                                ? 'They will be able to review listings and view transactions without account controls.'
                                : 'They will return to a regular resident account.',
                            confirmLabel: !isWebAdmin
                                ? 'Make Web Admin'
                                : 'Revoke',
                          );
                          if (!confirmed) return;
                          await _runAction(
                            () => widget.client.rpc(
                              'set_resident_web_admin_role',
                              params: {
                                'target_user_id': row['user_id'],
                                'make_web_admin': !isWebAdmin,
                              },
                            ),
                            !isWebAdmin
                                ? '${row['full_name']} promoted to Web Admin.'
                                : 'Web Admin revoked.',
                          );
                        },
                  child: Text(
                    isWebAdmin ? 'Revoke Web Admin' : 'Make Web Admin',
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
