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
  bool _loading = true;
  bool _acting = false;
  String? _error;
  PostgrestList _rows = const [];
  Map<String, dynamic>? _feeSummary;

  bool get _isSystemAdmin => widget.accountRole == 'administrator';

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
                    if (_rows.isEmpty)
                      const HulamStateMessage(
                        icon: Icons.check_circle_outline,
                        message: 'No records in this section.',
                      )
                    else
                      for (final row in _rows) _buildRow(context, row),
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

  Widget _buildRow(BuildContext context, Map<String, dynamic> row) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (_tab == 0) {
      final reviews = row['listing_reviews'];
      final latestOutcome = reviews is List && reviews.isNotEmpty
          ? (reviews.first as Map)['review_outcome'] as String? ?? 'pending'
          : 'pending';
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
                    label: latestOutcome,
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
                'Owner: $ownerName · ${row['offer_type']}',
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
      final rent = num.tryParse('${row['agreed_rental_fee'] ?? 0}');
      final payStatus = '${row['payment_status'] ?? 'unpaid'}';
      return Card(
        margin: const EdgeInsets.only(bottom: HulamSpace.sm),
        child: ListTile(
          title: Text('${listing['item_name'] ?? 'Equipment'}'),
          subtitle: Text(
            'Ref #${row['transaction_id']} · $borrower\n'
            '${rent != null ? 'Rent ${_peso(rent)} · Maintainer fee ${_peso(fee)}' : 'Free borrow'} · PayMongo: $payStatus',
          ),
          isThreeLine: true,
          trailing: HulamStatusChip(
            label: '${row['transaction_status']}',
            tone: row['transaction_status'] == 'returned'
                ? HulamTone.success
                : HulamTone.info,
          ),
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
                OutlinedButton(
                  onPressed: _acting
                      ? null
                      : () => _runAction(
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
                        ),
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
