import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'hulam_push.dart';
import 'listing_photos.dart';
import 'resident_app_bar.dart';
import 'resident_theme.dart';
import 'resident_ui.dart';
import 'hulam_skeleton.dart';

/// Escapes a CSV cell and neutralizes spreadsheet formula prefixes.
String escapeCsvField(Object? value) {
  final raw = value == null ? '' : '$value';
  final safe = RegExp(r'^[=+\-@\t\r]').hasMatch(raw) ? "'$raw" : raw;
  if (RegExp(r'[",\n\r]').hasMatch(safe)) {
    return '"${safe.replaceAll('"', '""')}"';
  }
  return safe;
}

/// Builds a RFC-4180 CSV export matching the HULAM admin web ledger columns.
String buildAdminTransactionsCsv(
  List<Map<String, dynamic>> rows, {
  DateTime? now,
}) {
  const header = [
    'Ref',
    'Equipment',
    'Type',
    'Borrower',
    'Owner',
    'Rental Fee (PHP)',
    'Maintainer Service Fee (PHP)',
    'Payment Status',
    'Transaction Status',
    'Return Due (ISO)',
    'Paid At (ISO)',
    'Overdue',
  ];
  final referenceNow = now ?? DateTime.now();
  final lines = <String>[header.map(escapeCsvField).join(',')];
  for (final row in rows) {
    final request = (row['equipment_requests'] as Map?) ?? const {};
    final listing = (request['equipment_listings'] as Map?) ?? const {};
    final requestType = request['request_type'] as String?;
    final isRent = requestType == 'rent';
    final agreedFee = num.tryParse('${row['agreed_rental_fee'] ?? ''}');
    final serviceFee = num.tryParse('${row['service_fee'] ?? 0}') ?? 0;
    final status = '${row['transaction_status'] ?? ''}';
    final dueRaw = row['return_due_at'] as String?;
    final due = dueRaw == null ? null : DateTime.tryParse(dueRaw);
    final isOverdue =
        status == 'released' && due != null && due.isBefore(referenceNow);

    final cells = [
      row['transaction_id'] ?? '',
      listing['item_name'] ?? 'Equipment',
      isRent ? 'Rental' : 'Borrowing',
      (request['requester'] as Map?)?['full_name'] ?? 'Borrower',
      (listing['owner'] as Map?)?['full_name'] ?? 'Owner',
      agreedFee == null ? '0.00' : agreedFee.toStringAsFixed(2),
      serviceFee.toStringAsFixed(2),
      row['payment_status'] ?? (isRent ? 'unpaid' : 'waived'),
      status,
      dueRaw ?? '',
      row['paid_at'] ?? '',
      isOverdue ? 'Yes' : 'No',
    ];
    lines.add(cells.map(escapeCsvField).join(','));
  }
  return '${lines.join('\r\n')}\r\n';
}

/// Secure phone-native Admin console for both System Admins (`administrator`)
/// and Moderators (`web_admin`), backed by the same Supabase RBAC policies.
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
  String _txFilter =
      'all'; // 'all', 'attention', 'overdue', 'unpaid', 'completed'
  String _accountFilter =
      'all'; // 'all', 'pending_id', 'web_admin', 'active', 'inactive'
  final TextEditingController _search = TextEditingController();
  String _searchQuery = '';
  final Set<int> _expandedPhotoListings = <int>{};
  bool _loading = true;
  bool _acting = false;
  String? _error;
  PostgrestList _rows = const [];
  Map<String, dynamic>? _feeSummary;

  bool get _isSystemAdmin => widget.accountRole == 'administrator';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  static Map? _latestReviewOf(Map<String, dynamic> row) {
    final reviews = row['listing_reviews'];
    if (reviews is! List || reviews.isEmpty) return null;
    Map? best;
    DateTime? bestAt;
    int? bestId;
    for (final entry in reviews) {
      if (entry is! Map) continue;
      final at = DateTime.tryParse('${entry['reviewed_at'] ?? ''}');
      final id = entry['review_id'] is int
          ? entry['review_id'] as int
          : int.tryParse('${entry['review_id'] ?? ''}');
      if (best == null) {
        best = entry;
        bestAt = at;
        bestId = id;
        continue;
      }
      final newerDate = at != null && (bestAt == null || at.isAfter(bestAt));
      final sameDate = at == bestAt;
      final higherId = id != null && (bestId == null || id > bestId);
      if (newerDate || (sameDate && higherId)) {
        best = entry;
        bestAt = at;
        bestId = id;
      }
    }
    return best;
  }

  static String _reviewOutcomeOf(Map<String, dynamic> row) =>
      _latestReviewOf(row)?['review_outcome'] as String? ?? 'pending';

  static String? _reviewNotesOf(Map<String, dynamic> row) {
    final raw = _latestReviewOf(row)?['notes'] as String?;
    final trimmed = raw?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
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

  static bool _isTransactionOverdue(Map<String, dynamic> row, {DateTime? now}) {
    final status = '${row['transaction_status'] ?? ''}';
    final dueRaw = row['return_due_at'] as String?;
    final due = dueRaw == null ? null : DateTime.tryParse(dueRaw);
    return status == 'released' &&
        due != null &&
        due.isBefore(now ?? DateTime.now());
  }

  static bool _isTransactionUnpaid(Map<String, dynamic> row) {
    if (row['transaction_status'] == 'returned') return false;
    final req = row['equipment_requests'];
    final requestType = req is Map ? req['request_type'] as String? : null;
    if (requestType != 'rent') return false;
    final paymentStatus = (row['payment_status'] as String?) ?? 'unpaid';
    return paymentStatus != 'paid';
  }

  static (String, HulamTone) _transactionBadge(Map<String, dynamic> row) {
    final status = '${row['transaction_status'] ?? ''}';
    if (_isTransactionOverdue(row)) return ('Overdue', HulamTone.danger);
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
    unawaited(HulamPush.instance.registerForSignedInUser(widget.client));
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
              'listing_reviews(review_id, review_outcome, notes, reviewed_at)',
            )
            .order('listing_id', ascending: false)
            .order(
              'reviewed_at',
              referencedTable: 'listing_reviews',
              ascending: false,
            )
            .order(
              'review_id',
              referencedTable: 'listing_reviews',
              ascending: false,
            )
            .limit(1, referencedTable: 'listing_reviews')
            .limit(100);
        if (!mounted) return;
        setState(() {
          _rows = data;
          _loading = false;
        });
      } else if (_tab == 1) {
        if (_isSystemAdmin) {
          final data = await widget.client
              .from('equipment_transactions')
              .select(
                'transaction_id, transaction_status, deposit_confirmed_at, '
                'return_due_at, released_at, returned_at, agreed_rental_fee, '
                'deposit_amount, service_fee, payment_method, payment_status, paid_at, '
                'equipment_requests(requested_start_date, requested_end_date, '
                'request_type, requester:user_accounts(full_name), '
                'equipment_listings(item_name, owner:user_accounts(full_name)))',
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
        } else {
          final rpcRows = await widget.client.rpc(
            'moderator_list_watchlist',
            params: {'page_limit': 50, 'page_offset': 0},
          );
          final mapped = (rpcRows is List ? rpcRows : const [])
              .map((raw) {
                final r = Map<String, dynamic>.from(raw as Map);
                return <String, dynamic>{
                  'transaction_id': r['transaction_id'],
                  'transaction_status': r['transaction_status'],
                  'return_due_at': r['return_due_at'],
                  'released_at': r['released_at'],
                  'returned_at': r['returned_at'],
                  'payment_status': r['payment_status'],
                  'equipment_requests': <String, dynamic>{
                    'requested_start_date': r['requested_start_date'],
                    'requested_end_date': r['requested_end_date'],
                    'request_type': r['request_type'],
                    'requester': <String, dynamic>{
                      'full_name': r['borrower_name'],
                    },
                    'equipment_listings': <String, dynamic>{
                      'item_name': r['item_name'],
                      'owner': <String, dynamic>{'full_name': r['owner_name']},
                    },
                  },
                };
              })
              .toList(growable: false);
          if (!mounted) return;
          setState(() {
            _rows = mapped;
            _feeSummary = null;
            _loading = false;
          });
        }
      } else if (_isSystemAdmin) {
        List<Map<String, dynamic>> data = const [];
        try {
          final rpcRows = await widget.client.rpc(
            'admin_list_resident_accounts',
            params: {'page_limit': 100, 'page_offset': 0},
          );
          if (rpcRows is List) {
            data = List<Map<String, dynamic>>.from(rpcRows);
          }
        } catch (_) {
          // Fall back to direct table read below.
        }
        if (data.isEmpty) {
          data = await widget.client
              .from('user_accounts')
              .select(
                'user_id, full_name, account_role, account_status, '
                'verification_status, id_document_path, verification_notes',
              )
              .inFilter('account_role', ['resident', 'web_admin'])
              .order('user_id', ascending: false)
              .limit(100);
        }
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

  static String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first
          .substring(0, parts.first.length >= 2 ? 2 : 1)
          .toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Future<void> _openAccountActionsSheet(Map<String, dynamic> row) async {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final statusColors = HulamStatusColors.of(context);
    final name = '${row['full_name'] ?? 'Resident'}';
    final email = row['email'] as String?;
    final docPath = row['id_document_path'] as String?;
    final isWebAdmin = row['account_role'] == 'web_admin';
    final isActive = row['account_status'] == 'active';
    final listings = (row['listing_count'] as num?)?.toInt() ?? 0;
    final requests = (row['request_count'] as num?)?.toInt() ?? 0;
    final canDelete = listings == 0 && requests == 0;

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            HulamSpace.md,
            0,
            HulamSpace.md,
            HulamSpace.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(name, style: theme.textTheme.titleMedium),
              if (email != null && email.isNotEmpty)
                Text(
                  email,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              const SizedBox(height: HulamSpace.sm),
              const Divider(height: 1),
              if (docPath != null && docPath.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.badge_outlined),
                  title: const Text('View ID document'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _openIdDoc(name, docPath);
                  },
                ),
              if (!isWebAdmin)
                ListTile(
                  leading: Icon(
                    isActive ? Icons.person_off_outlined : Icons.person_outline,
                  ),
                  title: Text(
                    isActive ? 'Deactivate account' : 'Activate account',
                  ),
                  subtitle: Text(
                    isActive
                        ? 'Block sign-in while keeping transaction history'
                        : 'Restore resident access to HULAM',
                  ),
                  onTap: () async {
                    Navigator.of(sheetContext).pop();
                    final confirmed = await _confirmAction(
                      title: isActive ? 'Deactivate $name?' : 'Activate $name?',
                      message: isActive
                          ? 'They will not be able to use HULAM until reactivated.'
                          : 'They will be able to sign in and use HULAM again.',
                      confirmLabel: isActive ? 'Deactivate' : 'Activate',
                    );
                    if (!confirmed) return;
                    await _runAction(
                      () => widget.client.rpc(
                        'set_resident_account_status',
                        params: {
                          'target_user_id': row['user_id'],
                          'new_status': isActive ? 'inactive' : 'active',
                        },
                      ),
                      '$name is now ${isActive ? 'inactive' : 'active'}.',
                    );
                  },
                ),
              ListTile(
                leading: Icon(
                  isWebAdmin
                      ? Icons.remove_moderator_outlined
                      : Icons.admin_panel_settings_outlined,
                ),
                title: Text(isWebAdmin ? 'Revoke Moderator' : 'Make Moderator'),
                subtitle: Text(
                  isWebAdmin
                      ? 'Return account to regular resident role'
                      : 'Allow reviewing listings and viewing transactions',
                ),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  final confirmed = await _confirmAction(
                    title: !isWebAdmin
                        ? 'Promote $name to Moderator?'
                        : 'Revoke Moderator from $name?',
                    message: !isWebAdmin
                        ? 'They will be able to review listings and view transactions without account controls.'
                        : 'They will return to a regular resident account.',
                    confirmLabel: !isWebAdmin ? 'Make Moderator' : 'Revoke',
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
                        ? '$name promoted to Moderator.'
                        : 'Moderator role revoked.',
                  );
                },
              ),
              ListTile(
                enabled: canDelete && !_acting,
                leading: Icon(
                  Icons.delete_outline,
                  color: canDelete
                      ? statusColors.foreground[HulamTone.danger]
                      : colors.onSurfaceVariant,
                ),
                title: Text(
                  'Delete account',
                  style: TextStyle(
                    color: canDelete
                        ? statusColors.foreground[HulamTone.danger]
                        : null,
                  ),
                ),
                subtitle: Text(
                  canDelete
                      ? 'Permanently remove account and free email'
                      : 'Unavailable — account has $listings listings / $requests requests (deactivate instead)',
                ),
                onTap: canDelete
                    ? () async {
                        Navigator.of(sheetContext).pop();
                        final confirmed = await _confirmAction(
                          title: 'Delete $name?',
                          message:
                              'Permanently delete $name${email != null && email.isNotEmpty ? ' ($email)' : ''}? This removes the account and frees the email.',
                          confirmLabel: 'Delete',
                        );
                        if (!confirmed) return;
                        await _runAction(
                          () => widget.client.rpc(
                            'admin_delete_resident_account',
                            params: {'target_user_id': row['user_id']},
                          ),
                          '$name deleted.',
                        );
                      }
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openTransactionTimelineSheet(Map<String, dynamic> row) async {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final req = (row['equipment_requests'] as Map?) ?? const {};
    final listing = (req['equipment_listings'] as Map?) ?? const {};
    final itemName = '${listing['item_name'] ?? 'Equipment'}';
    final borrower = (req['requester'] as Map?)?['full_name'] ?? 'Borrower';
    final owner = (listing['owner'] as Map?)?['full_name'] as String?;
    final dueAt = row['return_due_at'] as String?;
    final paidAt = row['paid_at'] as String?;
    final depositAt = row['deposit_confirmed_at'] as String?;
    final releasedAt = row['released_at'] as String?;
    final returnedAt = row['returned_at'] as String?;
    final fee = num.tryParse('${row['service_fee'] ?? 0}') ?? 0;
    final rent = num.tryParse('${row['agreed_rental_fee'] ?? ''}');
    final deposit = num.tryParse('${row['deposit_amount'] ?? ''}');
    final payLabel = _paymentLabel(row['payment_status'] as String?);
    final (txLabel, txTone) = _transactionBadge(row);

    Widget stepRow(IconData icon, String label, String? timestamp) {
      final done = timestamp != null;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(
              done ? Icons.check_circle : icon,
              size: 18,
              color: done ? colors.primary : colors.onSurfaceVariant,
            ),
            const SizedBox(width: HulamSpace.sm),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: done ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            Text(
              done ? _formatTimestamp(context, timestamp) : 'Pending',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            HulamSpace.md,
            0,
            HulamSpace.md,
            HulamSpace.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          itemName,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Ref #${row['transaction_id']} · ${owner != null && owner.isNotEmpty ? '$borrower ↔ $owner' : borrower}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  HulamStatusChip(label: txLabel, tone: txTone),
                ],
              ),
              const SizedBox(height: HulamSpace.md),
              Container(
                padding: const EdgeInsets.all(HulamSpace.sm + 4),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(HulamRadius.sm),
                ),
                child: Text(
                  rent != null
                      ? 'Deposit ${_peso(deposit ?? 100)} · Rent ${_peso(rent)} · Maintainer fee ${_peso(fee)} · $payLabel'
                      : 'Deposit ${_peso(deposit ?? 100)} (Free borrow) · $payLabel',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: HulamSpace.md),
              stepRow(Icons.payments_outlined, 'Payment', paidAt),
              stepRow(Icons.verified_outlined, 'Deposit confirmed', depositAt),
              stepRow(Icons.handshake_outlined, 'Picked up', releasedAt),
              if (dueAt != null)
                stepRow(Icons.schedule_outlined, 'Return due', dueAt),
              stepRow(
                Icons.assignment_turned_in_outlined,
                'Returned',
                returnedAt,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<String?> _promptReason(String title, String hint) =>
      showDialog<String>(
        context: context,
        builder: (context) => _ReasonPromptDialog(title: title, hint: hint),
      );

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

  Future<void> _launchExternalUrl(String url) async {
    try {
      final launched = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open Barangay ID photo.')),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open Barangay ID photo.')),
      );
    }
  }

  Future<void> _openIdDoc(String residentName, String path) async {
    if (_acting) return;
    setState(() => _acting = true);
    String url;
    try {
      url = await widget.client.storage
          .from('resident-ids')
          .createSignedUrl(path, 600);
    } catch (_) {
      if (mounted) {
        setState(() => _acting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open Barangay ID photo.')),
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() => _acting = false);
    await showDialog<void>(
      context: context,
      builder: (context) => _BarangayIdPreviewDialog(
        residentName: residentName,
        signedUrl: url,
        onOpenExternal: () => _launchExternalUrl(url),
      ),
    );
  }

  Future<void> _copyTransactionsCsv(List<Map<String, dynamic>> rows) async {
    if (rows.isEmpty) return;
    final csv = buildAdminTransactionsCsv(rows);
    await Clipboard.setData(ClipboardData(text: csv));
    if (!mounted) return;
    final count = rows.length;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Copied $count ${count == 1 ? 'transaction' : 'transactions'} as CSV.',
        ),
      ),
    );
  }

  static String _peso(num? value) {
    final v = value ?? 0;
    return '₱${v.toStringAsFixed(v % 1 == 0 ? 0 : 2)}';
  }

  String get _searchHint => switch (_tab) {
    0 => 'Search equipment, owner, or description…',
    1 => 'Search item, borrower, owner, or ref #…',
    _ => 'Search name, role, status, or ID #…',
  };

  bool get _hasActiveFilters {
    if (_searchQuery.trim().isNotEmpty) return true;
    return switch (_tab) {
      0 => _listingFilter != 'pending',
      1 => _txFilter != 'all',
      _ => _accountFilter != 'all',
    };
  }

  String? get _emptyActionLabel {
    if (_rows.isEmpty) return null;
    if (_hasActiveFilters) return 'Clear filters';
    if (_tab == 0 && _listingFilter == 'pending') return 'View all listings';
    return null;
  }

  VoidCallback? get _emptyActionCallback {
    if (_rows.isEmpty) return null;
    if (_hasActiveFilters) return _clearFilters;
    if (_tab == 0 && _listingFilter == 'pending') {
      return () => setState(() => _listingFilter = 'all');
    }
    return null;
  }

  void _clearFilters() {
    _search.clear();
    setState(() {
      _searchQuery = '';
      if (_tab == 0) {
        _listingFilter = 'all';
      } else if (_tab == 1) {
        _txFilter = 'all';
      } else {
        _accountFilter = 'all';
      }
    });
  }

  String _formatDate(BuildContext context, String raw) {
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    return MaterialLocalizations.of(context).formatMediumDate(parsed);
  }

  String _formatTimestamp(BuildContext context, String raw) {
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    final loc = MaterialLocalizations.of(context);
    final local = parsed.toLocal();
    final time = loc.formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '${loc.formatMediumDate(local)} · $time';
  }

  String get _emptyStateMessage {
    final trimmed = _searchQuery.trim();
    if (trimmed.isNotEmpty) {
      return 'No records match "$trimmed".';
    }
    if (_tab == 0) {
      return _listingFilter == 'pending'
          ? 'No listings are waiting for review.'
          : 'No listings yet.';
    }
    if (_tab == 1) {
      return switch (_txFilter) {
        'overdue' => 'No overdue transactions right now.',
        'unpaid' => 'No unpaid rental transactions right now.',
        'attention' => 'No transactions need attention.',
        'completed' => 'No completed transactions yet.',
        _ => 'No transactions yet.',
      };
    }
    return switch (_accountFilter) {
      'pending_id' => 'No accounts with pending Barangay IDs.',
      'web_admin' => 'No Moderator accounts.',
      'active' => 'No active accounts.',
      'inactive' => 'No inactive accounts.',
      _ => 'No accounts in this section.',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final roleLabel = _isSystemAdmin ? 'System Admin' : 'Moderator';
    final headerTitle = _isSystemAdmin ? 'HULAM Admin' : 'HULAM Moderator';
    final visibleRows = _visibleRows;
    final compactAppBar =
        MediaQuery.sizeOf(context).width < 380 ||
        MediaQuery.textScalerOf(context).scale(1) >= 1.35;

    return Scaffold(
      appBar: ResidentAppBar(
        title: headerTitle,
        titleWidget: LayoutBuilder(
          builder: (context, constraints) {
            final showBrand = constraints.maxWidth >= 120;
            return Row(
              children: [
                if (showBrand) ...[
                  const ResidentBrandMark(size: 32),
                  const SizedBox(width: HulamSpace.sm),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        headerTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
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
            );
          },
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading || _acting ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
          if (compactAppBar)
            IconButton(
              tooltip: 'Sign out',
              onPressed: widget.signingOut ? null : widget.onSignOut,
              icon: const Icon(Icons.logout),
            )
          else
            TextButton(
              onPressed: widget.signingOut ? null : widget.onSignOut,
              child: const Text('Sign out'),
            ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const HulamSkeletonList(label: 'Loading review queue')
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
                  key: ValueKey('admin-list-$_tab'),
                  padding: const EdgeInsets.all(HulamSpace.md),
                  children: [
                    if (_tab == 1 && _feeSummary != null)
                      _buildFeeSummaryCard(theme, colors),
                    if (_rows.isNotEmpty) ...[
                      TextField(
                        controller: _search,
                        textInputAction: TextInputAction.search,
                        onChanged: (value) =>
                            setState(() => _searchQuery = value),
                        decoration: InputDecoration(
                          labelText: 'Search',
                          hintText: _searchHint,
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _searchQuery.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear search',
                                  onPressed: () {
                                    _search.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                  icon: const Icon(Icons.close),
                                ),
                        ),
                      ),
                      if (_searchQuery.trim().isNotEmpty) ...[
                        const SizedBox(height: HulamSpace.xs),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            '${visibleRows.length} ${visibleRows.length == 1 ? 'result' : 'results'}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: HulamSpace.sm),
                    ],
                    if (_tab == 0 && _rows.isNotEmpty) ...[
                      Builder(
                        builder: (context) {
                          final pendingCount = _rows
                              .where((r) => _reviewOutcomeOf(r) == 'pending')
                              .length;
                          return HulamSegmentedNav<String>(
                            selected: _listingFilter,
                            onChanged: (next) =>
                                setState(() => _listingFilter = next),
                            segments: [
                              HulamNavSegment(
                                value: 'pending',
                                label: 'Needs review',
                                count: pendingCount,
                                semanticLabel: 'Needs review ($pendingCount)',
                              ),
                              HulamNavSegment(
                                value: 'all',
                                label: 'All listings',
                                count: _rows.length,
                                semanticLabel: 'All listings (${_rows.length})',
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: HulamSpace.sm),
                    ],
                    if (_tab == 1 && _rows.isNotEmpty) ...[
                      Builder(
                        builder: (context) {
                          final attentionCount = _rows
                              .where(
                                (r) => r['transaction_status'] != 'returned',
                              )
                              .length;
                          final overdueCount = _rows
                              .where(_isTransactionOverdue)
                              .length;
                          final unpaidCount = _rows
                              .where(_isTransactionUnpaid)
                              .length;
                          final completedCount = _rows
                              .where(
                                (r) => r['transaction_status'] == 'returned',
                              )
                              .length;
                          return HulamSegmentedNav<String>(
                            selected: _txFilter,
                            onChanged: (next) =>
                                setState(() => _txFilter = next),
                            segments: [
                              HulamNavSegment(
                                value: 'all',
                                label: 'All',
                                count: _rows.length,
                                semanticLabel: 'All (${_rows.length})',
                              ),
                              HulamNavSegment(
                                value: 'attention',
                                label: 'Attention',
                                count: attentionCount,
                                semanticLabel:
                                    'Needs attention ($attentionCount)',
                              ),
                              HulamNavSegment(
                                value: 'overdue',
                                label: 'Overdue',
                                count: overdueCount,
                                semanticLabel: 'Overdue ($overdueCount)',
                              ),
                              HulamNavSegment(
                                value: 'unpaid',
                                label: 'Unpaid',
                                count: unpaidCount,
                                semanticLabel: 'Unpaid ($unpaidCount)',
                              ),
                              HulamNavSegment(
                                value: 'completed',
                                label: 'Done',
                                count: completedCount,
                                semanticLabel: 'Completed ($completedCount)',
                              ),
                            ],
                          );
                        },
                      ),
                      if (visibleRows.isNotEmpty) ...[
                        const SizedBox(height: HulamSpace.xs),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Semantics(
                            button: true,
                            label:
                                'Copy ${visibleRows.length} visible transactions as CSV',
                            child: OutlinedButton.icon(
                              onPressed: () =>
                                  _copyTransactionsCsv(visibleRows),
                              icon: const Icon(
                                Icons.copy_all_outlined,
                                size: 18,
                              ),
                              label: Text('Copy CSV (${visibleRows.length})'),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: HulamSpace.sm),
                    ],
                    if (_tab == 2 && _rows.isNotEmpty) ...[
                      Builder(
                        builder: (context) {
                          final pendingIdCount = _rows
                              .where(
                                (r) => r['verification_status'] == 'pending',
                              )
                              .length;
                          final webAdminCount = _rows
                              .where((r) => r['account_role'] == 'web_admin')
                              .length;
                          final activeCount = _rows
                              .where((r) => r['account_status'] == 'active')
                              .length;
                          final inactiveCount = _rows
                              .where((r) => r['account_status'] != 'active')
                              .length;
                          return HulamSegmentedNav<String>(
                            selected: _accountFilter,
                            onChanged: (next) =>
                                setState(() => _accountFilter = next),
                            segments: [
                              HulamNavSegment(
                                value: 'all',
                                label: 'All',
                                count: _rows.length,
                                semanticLabel: 'All (${_rows.length})',
                              ),
                              HulamNavSegment(
                                value: 'pending_id',
                                label: 'ID Pending',
                                count: pendingIdCount,
                                semanticLabel: 'ID Pending ($pendingIdCount)',
                              ),
                              HulamNavSegment(
                                value: 'web_admin',
                                label: 'Moderators',
                                count: webAdminCount,
                                semanticLabel: 'Moderators ($webAdminCount)',
                              ),
                              HulamNavSegment(
                                value: 'active',
                                label: 'Active',
                                count: activeCount,
                                semanticLabel: 'Active ($activeCount)',
                              ),
                              HulamNavSegment(
                                value: 'inactive',
                                label: 'Inactive',
                                count: inactiveCount,
                                semanticLabel: 'Inactive ($inactiveCount)',
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: HulamSpace.sm),
                    ],
                    if (visibleRows.isEmpty)
                      HulamStateMessage(
                        icon: _searchQuery.trim().isNotEmpty
                            ? Icons.search_off
                            : Icons.check_circle_outline,
                        message: _emptyStateMessage,
                        actionLabel: _emptyActionLabel,
                        onAction: _emptyActionCallback,
                      )
                    else
                      for (final row in visibleRows) _buildRow(context, row),
                  ],
                ),
              ),
      ),
      bottomNavigationBar: ResidentBarSurface(
        child: NavigationBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          selectedIndex: _tab,
          onDestinationSelected: (index) {
            if (index == _tab) return;
            _search.clear();
            setState(() {
              _searchQuery = '';
              _tab = index;
            });
            _load();
          },
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined),
              selectedIcon: Icon(Icons.inventory_2_rounded),
              label: 'Listings',
            ),
            const NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(Icons.receipt_long_rounded),
              label: 'Transactions',
            ),
            if (_isSystemAdmin)
              const NavigationDestination(
                icon: Icon(Icons.verified_user_outlined),
                selectedIcon: Icon(Icons.verified_user_rounded),
                label: 'Accounts',
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeeSummaryCard(ThemeData theme, ColorScheme colors) {
    final collected = num.tryParse(
      '${_feeSummary!['collected_service_fees'] ?? 0}',
    );
    final pending = num.tryParse(
      '${_feeSummary!['pending_service_fees'] ?? 0}',
    );
    final volume = num.tryParse('${_feeSummary!['paid_rental_volume'] ?? 0}');
    final paidCount = _feeSummary!['paid_transaction_count'] ?? 0;

    Widget metric(String label, String value, {Color? valueColor}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        Text(
          value,
          style: theme.textTheme.titleLarge?.copyWith(
            color: valueColor,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );

    return Container(
      margin: const EdgeInsets.only(bottom: HulamSpace.md),
      padding: const EdgeInsets.all(HulamSpace.md),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(HulamRadius.md),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(1);
          final stacked = constraints.maxWidth < 340 || textScale >= 1.35;
          final items = [
            metric(
              'Maintainer fees collected',
              _peso(collected),
              valueColor: colors.primary,
            ),
            metric('Pending fees', _peso(pending)),
            metric('Paid rental volume', _peso(volume)),
            metric('Paid via PayMongo', '$paidCount'),
          ];
          if (stacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(height: HulamSpace.sm),
                  items[i],
                ],
              ],
            );
          }
          return Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: items[0]),
                  const SizedBox(width: HulamSpace.sm),
                  Expanded(child: items[1]),
                ],
              ),
              const SizedBox(height: HulamSpace.sm),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: items[2]),
                  const SizedBox(width: HulamSpace.sm),
                  Expanded(child: items[3]),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  PostgrestList get _visibleRows {
    Iterable<Map<String, dynamic>> filtered = _rows;
    if (_tab == 0 && _listingFilter == 'pending') {
      filtered = filtered.where((r) => _reviewOutcomeOf(r) == 'pending');
    } else if (_tab == 1) {
      if (_txFilter == 'attention') {
        filtered = filtered.where((r) => r['transaction_status'] != 'returned');
      } else if (_txFilter == 'overdue') {
        filtered = filtered.where(_isTransactionOverdue);
      } else if (_txFilter == 'unpaid') {
        filtered = filtered.where(_isTransactionUnpaid);
      } else if (_txFilter == 'completed') {
        filtered = filtered.where((r) => r['transaction_status'] == 'returned');
      }
    } else if (_tab == 2) {
      if (_accountFilter == 'pending_id') {
        filtered = filtered.where((r) => r['verification_status'] == 'pending');
      } else if (_accountFilter == 'web_admin') {
        filtered = filtered.where((r) => r['account_role'] == 'web_admin');
      } else if (_accountFilter == 'active') {
        filtered = filtered.where((r) => r['account_status'] == 'active');
      } else if (_accountFilter == 'inactive') {
        filtered = filtered.where((r) => r['account_status'] != 'active');
      }
    }

    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return filtered.toList();

    return filtered.where((row) {
      if (_tab == 0) {
        final name = '${row['item_name'] ?? ''}'.toLowerCase();
        final desc = '${row['description'] ?? ''}'.toLowerCase();
        final owner = '${(row['owner'] as Map?)?['full_name'] ?? ''}'
            .toLowerCase();
        final listingId = '${row['listing_id'] ?? ''}'.toLowerCase();
        final outcome = _reviewOutcomeOf(row).toLowerCase();
        return name.contains(q) ||
            desc.contains(q) ||
            owner.contains(q) ||
            listingId == q ||
            '#$listingId' == q ||
            outcome.contains(q);
      }
      if (_tab == 1) {
        final req = (row['equipment_requests'] as Map?) ?? const {};
        final listing = (req['equipment_listings'] as Map?) ?? const {};
        final item = '${listing['item_name'] ?? ''}'.toLowerCase();
        final borrower = '${(req['requester'] as Map?)?['full_name'] ?? ''}'
            .toLowerCase();
        final owner = '${(listing['owner'] as Map?)?['full_name'] ?? ''}'
            .toLowerCase();
        final ref = '${row['transaction_id'] ?? ''}'.toLowerCase();
        final payStatus = '${row['payment_status'] ?? ''}'.toLowerCase();
        final txStatus = '${row['transaction_status'] ?? ''}'.toLowerCase();
        final overdueLabel = _isTransactionOverdue(row) ? 'overdue' : '';
        return item.contains(q) ||
            borrower.contains(q) ||
            owner.contains(q) ||
            ref.contains(q) ||
            '#$ref'.contains(q) ||
            payStatus.contains(q) ||
            txStatus.contains(q) ||
            overdueLabel.contains(q);
      }
      final fullName = '${row['full_name'] ?? ''}'.toLowerCase();
      final userId = '${row['user_id'] ?? ''}'.toLowerCase();
      final role = '${row['account_role'] ?? ''}'.toLowerCase();
      final vStatus = '${row['verification_status'] ?? ''}'.toLowerCase();
      final aStatus = '${row['account_status'] ?? ''}'.toLowerCase();
      final notes = '${row['verification_notes'] ?? ''}'.toLowerCase();
      return fullName.contains(q) ||
          userId.contains(q) ||
          '#$userId'.contains(q) ||
          role.contains(q) ||
          vStatus.contains(q) ||
          aStatus.contains(q) ||
          notes.contains(q);
    }).toList();
  }

  Widget _buildRow(BuildContext context, Map<String, dynamic> row) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final statusColors = HulamStatusColors.of(context);

    if (_tab == 0) {
      final latestOutcome = _reviewOutcomeOf(row);
      final reviewNotes = _reviewNotesOf(row);
      final ownerName = (row['owner'] as Map?)?['full_name'] ?? 'Unknown';
      final listingId = row['listing_id'] as int?;
      final showPhotos =
          listingId != null && _expandedPhotoListings.contains(listingId);
      void togglePhotos() {
        if (listingId == null) return;
        setState(() {
          if (showPhotos) {
            _expandedPhotoListings.remove(listingId);
          } else {
            _expandedPhotoListings.add(listingId);
          }
        });
      }

      final thumbnail = Semantics(
        button: listingId != null,
        label: showPhotos
            ? 'Hide photos for ${row['item_name']}'
            : 'View photos for ${row['item_name']}',
        excludeSemantics: true,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(HulamRadius.md),
          child: InkWell(
            onTap: listingId == null ? null : togglePhotos,
            borderRadius: BorderRadius.circular(HulamRadius.md),
            child: HulamListingThumbnail(
              client: widget.client,
              listingId: listingId,
              size: 72,
            ),
          ),
        ),
      );

      final headerInfo = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _AdminCardHeader(
            title: Text(
              '${row['item_name']}',
              style: theme.textTheme.titleMedium,
            ),
            badge: HulamStatusChip(
              label: _reviewLabel(latestOutcome),
              tone: latestOutcome == 'approved'
                  ? HulamTone.success
                  : latestOutcome == 'rejected'
                  ? HulamTone.danger
                  : HulamTone.attention,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Owner: $ownerName · ${_offerLabel(row)}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      );

      return Card(
        margin: const EdgeInsets.only(bottom: HulamSpace.sm),
        child: Padding(
          padding: const EdgeInsets.all(HulamSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final textScale = MediaQuery.textScalerOf(context).scale(1);
                  final stackHeader =
                      constraints.maxWidth < 280 && textScale >= 1.6;
                  if (stackHeader) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        thumbnail,
                        const SizedBox(height: HulamSpace.sm),
                        headerInfo,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      thumbnail,
                      const SizedBox(width: HulamSpace.md),
                      Expanded(child: headerInfo),
                    ],
                  );
                },
              ),
              if (row['description'] != null) ...[
                const SizedBox(height: 6),
                Text('${row['description']}'),
              ],
              if (reviewNotes != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Note: $reviewNotes',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: latestOutcome == 'rejected'
                        ? statusColors.foreground[HulamTone.danger]
                        : colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (showPhotos) ...[
                const SizedBox(height: HulamSpace.sm),
                ListingPhotos(client: widget.client, listingId: listingId),
              ],
              const SizedBox(height: HulamSpace.sm),
              Wrap(
                spacing: HulamSpace.sm,
                runSpacing: HulamSpace.xs,
                children: [
                  if (latestOutcome != 'approved')
                    Semantics(
                      button: true,
                      label: 'Approve ${row['item_name']}',
                      excludeSemantics: true,
                      child: FilledButton(
                        onPressed: _acting
                            ? null
                            : () => _reviewListing(row, 'approved'),
                        child: const Text('Approve'),
                      ),
                    ),
                  if (latestOutcome != 'rejected')
                    Semantics(
                      button: true,
                      label: 'Reject ${row['item_name']}',
                      excludeSemantics: true,
                      child: OutlinedButton(
                        onPressed: _acting
                            ? null
                            : () => _reviewListing(row, 'rejected'),
                        child: const Text('Reject'),
                      ),
                    ),
                  if (listingId != null)
                    TextButton.icon(
                      onPressed: () {
                        setState(() {
                          if (showPhotos) {
                            _expandedPhotoListings.remove(listingId);
                          } else {
                            _expandedPhotoListings.add(listingId);
                          }
                        });
                      },
                      icon: Icon(
                        showPhotos
                            ? Icons.photo_library
                            : Icons.photo_library_outlined,
                        size: 18,
                      ),
                      label: Text(showPhotos ? 'Hide photos' : 'View photos'),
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
      final owner = (listing['owner'] as Map?)?['full_name'] as String?;
      final startDate = req['requested_start_date'] as String?;
      final endDate = req['requested_end_date'] as String?;
      final dueAt = row['return_due_at'] as String?;
      final fee = num.tryParse('${row['service_fee'] ?? 0}') ?? 0;
      final rent = num.tryParse('${row['agreed_rental_fee'] ?? ''}');
      final payLabel = _paymentLabel(row['payment_status'] as String?);
      final (txLabel, txTone) = _transactionBadge(row);
      final isOverdue = txLabel == 'Overdue';
      final isRent = req['request_type'] == 'rent';

      return Container(
        margin: const EdgeInsets.only(bottom: HulamSpace.sm),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(HulamRadius.md),
          border: Border.all(
            color: isOverdue
                ? statusColors.foreground[HulamTone.danger]!.withValues(
                    alpha: 0.45,
                  )
                : colors.outlineVariant.withValues(alpha: 0.7),
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(HulamRadius.md),
          onTap: () => _openTransactionTimelineSheet(row),
          child: Padding(
            padding: const EdgeInsets.all(HulamSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _AdminCardHeader(
                  title: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${listing['item_name'] ?? 'Equipment'}',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Ref #${row['transaction_id']} · ${isRent ? 'Rental' : 'Borrowing'}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  badge: HulamStatusChip(label: txLabel, tone: txTone),
                ),
                const SizedBox(height: HulamSpace.sm),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.people_outline,
                      size: 16,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        owner != null && owner.isNotEmpty
                            ? 'Borrower: $borrower · Owner: $owner'
                            : 'Borrower: $borrower',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
                if (startDate != null && endDate != null || dueAt != null) ...[
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        isOverdue
                            ? Icons.warning_amber_rounded
                            : Icons.calendar_today_outlined,
                        size: 15,
                        color: isOverdue
                            ? statusColors.foreground[HulamTone.danger]
                            : colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          [
                            if (startDate != null && endDate != null)
                              startDate == endDate
                                  ? 'Booked ${_formatDate(context, startDate)}'
                                  : 'Booked ${_formatDate(context, startDate)} – ${_formatDate(context, endDate)}',
                            if (dueAt != null)
                              'Due ${_formatTimestamp(context, dueAt)}',
                          ].join(' · '),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: isOverdue
                                ? statusColors.foreground[HulamTone.danger]
                                : colors.onSurfaceVariant,
                            fontWeight: isOverdue ? FontWeight.w700 : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: HulamSpace.sm),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: HulamSpace.sm + 2,
                    vertical: HulamSpace.xs + 2,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest.withValues(
                      alpha: 0.45,
                    ),
                    borderRadius: BorderRadius.circular(HulamRadius.sm),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${rent != null ? 'Rent ${_peso(rent)} · Maintainer fee ${_peso(fee)}' : 'Free borrow'} · $payLabel',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        size: 18,
                        color: colors.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Accounts & Valid ID tab (System Admin only)
    final vStatus = (row['verification_status'] as String?) ?? 'verified';
    final docPath = row['id_document_path'] as String?;
    final vNotes = (row['verification_notes'] as String?)?.trim();
    final isWebAdmin = row['account_role'] == 'web_admin';
    final isActive = row['account_status'] == 'active';
    final name = '${row['full_name'] ?? 'Resident'}';
    final email = row['email'] as String?;
    final listings = (row['listing_count'] as num?)?.toInt();
    final requests = (row['request_count'] as num?)?.toInt();
    final needsIdTriage =
        vStatus != 'verified' || (docPath != null && docPath.isNotEmpty);

    return Container(
      margin: const EdgeInsets.only(bottom: HulamSpace.sm),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(HulamRadius.md),
        border: Border.all(
          color: vStatus == 'pending'
              ? colors.primary.withValues(alpha: 0.4)
              : colors.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(HulamSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: isWebAdmin
                      ? colors.tertiaryContainer
                      : colors.primaryContainer,
                  foregroundColor: isWebAdmin
                      ? colors.onTertiaryContainer
                      : colors.onPrimaryContainer,
                  child: Text(
                    _initials(name),
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: HulamSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (email != null && email.isNotEmpty)
                        Text(
                          email,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      Text(
                        listings != null
                            ? 'ID #${row['user_id']} · $listings ${listings == 1 ? 'listing' : 'listings'} · ${requests ?? 0} ${(requests ?? 0) == 1 ? 'request' : 'requests'}'
                            : 'ID #${row['user_id']}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Manage $name',
                  onPressed: _acting
                      ? null
                      : () => _openAccountActionsSheet(row),
                  icon: const Icon(Icons.more_vert),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: HulamSpace.xs + 2),
            Wrap(
              spacing: HulamSpace.xs,
              runSpacing: HulamSpace.xs,
              children: [
                HulamStatusChip(
                  label: isWebAdmin ? 'Moderator' : 'Resident',
                  tone: isWebAdmin ? HulamTone.info : HulamTone.neutral,
                ),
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
            if (vNotes != null && vNotes.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Note: $vNotes',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: vStatus == 'rejected'
                      ? statusColors.foreground[HulamTone.danger]
                      : colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (needsIdTriage) ...[
              const SizedBox(height: HulamSpace.sm),
              Wrap(
                spacing: HulamSpace.xs,
                runSpacing: HulamSpace.xs,
                children: [
                  if (docPath != null && docPath.isNotEmpty)
                    Semantics(
                      button: true,
                      label: 'View Barangay ID for $name',
                      excludeSemantics: true,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                        onPressed: _acting
                            ? null
                            : () => _openIdDoc(name, docPath),
                        child: const Text('View ID'),
                      ),
                    ),
                  if (vStatus != 'verified')
                    Semantics(
                      button: true,
                      label: 'Verify Barangay ID for $name',
                      excludeSemantics: true,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                        ),
                        onPressed: _acting
                            ? null
                            : () async {
                                final confirmed = await _confirmAction(
                                  title: 'Verify $name?',
                                  message: 'Confirm that their ID is valid and mark this account as verified.',
                                  confirmLabel: 'Verify ID',
                                );
                                if (!confirmed) return;
                                await _runAction(
                                  () => widget.client.rpc(
                                    'review_resident_verification',
                                    params: {
                                      'target_user_id': row['user_id'],
                                      'decision': 'verified',
                                    },
                                  ),
                                  '$name verified.',
                                );
                              },
                        child: const Text('Verify ID'),
                      ),
                    ),
                  if (vStatus == 'pending')
                    Semantics(
                      button: true,
                      label: 'Reject Barangay ID for $name',
                      excludeSemantics: true,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor:
                              statusColors.foreground[HulamTone.danger],
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                        onPressed: _acting
                            ? null
                            : () async {
                                final reason = await _promptReason(
                                  'Reject ID',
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
                                  'ID rejected.',
                                );
                              },
                        child: const Text('Reject ID'),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReasonPromptDialog extends StatefulWidget {
  const _ReasonPromptDialog({required this.title, required this.hint});

  final String title;
  final String hint;

  @override
  State<_ReasonPromptDialog> createState() => _ReasonPromptDialogState();
}

class _ReasonPromptDialogState extends State<_ReasonPromptDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = 'Enter a reason to reject.');
      return;
    }
    Navigator.pop(context, trimmed);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      textInputAction: TextInputAction.done,
      onChanged: (_) {
        if (_errorText != null) setState(() => _errorText = null);
      },
      onSubmitted: (_) => _submit(),
      decoration: InputDecoration(hintText: widget.hint, errorText: _errorText),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Submit')),
    ],
  );
}

class _AdminCardHeader extends StatelessWidget {
  const _AdminCardHeader({required this.title, required this.badge});

  final Widget title;
  final Widget badge;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 340 || textScale >= 1.35) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              badge,
              const SizedBox(height: HulamSpace.xs),
              title,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: title),
            const SizedBox(width: HulamSpace.sm),
            badge,
          ],
        );
      },
    );
  }
}

class _BarangayIdPreviewDialog extends StatelessWidget {
  const _BarangayIdPreviewDialog({
    required this.residentName,
    required this.signedUrl,
    required this.onOpenExternal,
  });

  final String residentName;
  final String signedUrl;
  final VoidCallback onOpenExternal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Dialog(
      insetPadding: const EdgeInsets.all(HulamSpace.md),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 560),
        child: Padding(
          padding: const EdgeInsets.all(HulamSpace.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        '$residentName · Barangay ID',
                        style: theme.textTheme.titleMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: HulamSpace.sm),
              Flexible(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(HulamRadius.md),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLow,
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: InteractiveViewer(
                      minScale: 1,
                      maxScale: 4,
                      child: Image.network(
                        signedUrl,
                        fit: BoxFit.contain,
                        semanticLabel: 'Barangay ID photo for $residentName',
                        loadingBuilder: (context, child, progress) {
                          if (progress == null) return child;
                          return const SizedBox(
                            height: 220,
                            child: HulamSkeletonImage(),
                          );
                        },
                        errorBuilder: (context, error, stackTrace) =>
                            const Padding(
                              padding: EdgeInsets.all(HulamSpace.lg),
                              child: HulamStateMessage(
                                icon: Icons.broken_image_outlined,
                                message: 'Could not display the Barangay ID photo inline. You can still open it in your browser.',
                              ),
                            ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: HulamSpace.md),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: HulamSpace.sm,
                runSpacing: HulamSpace.xs,
                children: [
                  OutlinedButton.icon(
                    onPressed: onOpenExternal,
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('Open externally'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
