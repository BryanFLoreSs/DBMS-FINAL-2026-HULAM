import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'hulam_formatters.dart';
import 'resident_theme.dart';

/// Smallest amount a resident can withdraw, mirrored from the database check.
const num kMinWithdrawalPhp = 100;

/// One On-App Balance withdrawal request of the signed-in resident.
@immutable
class WalletWithdrawal {
  const WalletWithdrawal({
    required this.withdrawalId,
    required this.amountPhp,
    required this.payoutMethod,
    required this.accountName,
    required this.accountNumberLast4,
    required this.status,
    this.payoutReference,
    this.adminNotes,
    this.requestedAt,
  });

  factory WalletWithdrawal.fromRow(Map<String, dynamic> row) {
    return WalletWithdrawal(
      withdrawalId: (row['withdrawal_id'] as num?)?.toInt() ?? 0,
      amountPhp: (row['amount_php'] as num?) ?? 0,
      payoutMethod: (row['payout_method'] as String?) ?? 'gcash',
      accountName: (row['account_name'] as String?) ?? '',
      accountNumberLast4: (row['account_number_last4'] as String?) ?? '',
      status: (row['status'] as String?) ?? 'pending',
      payoutReference: row['payout_reference'] as String?,
      adminNotes: row['admin_notes'] as String?,
      requestedAt: row['requested_at'] as String?,
    );
  }

  final int withdrawalId;
  final num amountPhp;
  final String payoutMethod;
  final String accountName;
  final String accountNumberLast4;
  final String status;
  final String? payoutReference;
  final String? adminNotes;
  final String? requestedAt;

  bool get isPending => status == 'pending';
  String get methodLabel => payoutMethod == 'maya' ? 'Maya' : 'GCash';

  String get statusLabel => switch (status) {
    'pending' => 'Processing',
    'paid' => 'Sent',
    'rejected' => 'Rejected',
    'cancelled' => 'Cancelled',
    _ => status,
  };
}

Future<List<WalletWithdrawal>> fetchMyWalletWithdrawals(
  SupabaseClient client, {
  int limit = 5,
}) async {
  final rows = await client.rpc<PostgrestList>(
    'get_my_wallet_withdrawals',
    params: {'p_limit': limit},
  );
  return [
    for (final row in rows)
      WalletWithdrawal.fromRow(Map<String, dynamic>.of(row)),
  ];
}

Future<void> requestWalletWithdrawal(
  SupabaseClient client, {
  required num amount,
  required String payoutMethod,
  required String accountName,
  required String accountNumber,
}) async {
  await client.rpc<dynamic>(
    'request_my_wallet_withdrawal',
    params: {
      'p_amount': amount,
      'p_payout_method': payoutMethod,
      'p_account_name': accountName,
      'p_account_number': accountNumber,
    },
  );
}

Future<void> cancelWalletWithdrawal(SupabaseClient client) async {
  await client.rpc<dynamic>('cancel_my_wallet_withdrawal');
}

/// Normalises a PH mobile number (`+63 917…`, `63917…`, `0917…`) to
/// `09XXXXXXXXX`, or returns `null` when it is not a valid one.
String? normalizePhMobile(String input) {
  var digits = input.replaceAll(RegExp(r'[^0-9]'), '');
  if (RegExp(r'^639\d{9}$').hasMatch(digits)) {
    digits = '0${digits.substring(2)}';
  }
  return RegExp(r'^09\d{9}$').hasMatch(digits) ? digits : null;
}

String _friendlyError(Object error) {
  if (error is PostgrestException && error.message.isNotEmpty) {
    return error.message;
  }
  return 'Something went wrong. Check your connection and try again.';
}

/// Opens the withdraw sheet. Resolves to `true` when the balance changed
/// (a withdrawal was requested or cancelled) so the caller can reload.
Future<bool> showWalletWithdrawSheet(
  BuildContext context,
  SupabaseClient client, {
  required num balancePhp,
}) async {
  final changed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => WalletWithdrawSheet(client: client, balancePhp: balancePhp),
  );
  return changed ?? false;
}

class WalletWithdrawSheet extends StatefulWidget {
  const WalletWithdrawSheet({
    super.key,
    required this.client,
    required this.balancePhp,
  });

  final SupabaseClient client;
  final num balancePhp;

  @override
  State<WalletWithdrawSheet> createState() => _WalletWithdrawSheetState();
}

class _WalletWithdrawSheetState extends State<WalletWithdrawSheet> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _name = TextEditingController();
  final _number = TextEditingController();
  String _method = 'gcash';

  bool _loading = true;
  bool _submitting = false;
  String? _loadError;
  String? _submitError;
  List<WalletWithdrawal> _history = const [];

  WalletWithdrawal? get _pending =>
      _history.where((w) => w.isPending).firstOrNull;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    _name.dispose();
    _number.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final history = await fetchMyWalletWithdrawals(widget.client);
      if (!mounted) return;
      setState(() {
        _history = history;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = _friendlyError(error);
        _loading = false;
      });
    }
  }

  Future<void> _submit() async {
    if (_submitting || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    try {
      await requestWalletWithdrawal(
        widget.client,
        amount: num.parse(_amount.text.trim()),
        payoutMethod: _method,
        accountName: _name.text.trim(),
        accountNumber: normalizePhMobile(_number.text)!,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text(
            'Withdrawal requested. We will send it within 1–3 business days.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitError = _friendlyError(error);
        _submitting = false;
      });
    }
  }

  Future<void> _cancelPending() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cancel withdrawal?'),
        content: const Text(
          'The amount goes back to your On-App Balance right away.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Cancel withdrawal'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    try {
      await cancelWalletWithdrawal(widget.client);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitError = _friendlyError(error);
        _submitting = false;
      });
    }
  }

  String? _validateAmount(String? value) {
    final amount = num.tryParse((value ?? '').trim());
    if (amount == null || amount <= 0) return 'Enter an amount';
    if ((amount * 100).truncate() != amount * 100) {
      return 'Use at most 2 decimal places';
    }
    if (amount < kMinWithdrawalPhp) {
      return 'Minimum is ${formatPeso(kMinWithdrawalPhp)}';
    }
    if (amount > widget.balancePhp) return 'More than your balance';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    Widget body;
    if (_loading) {
      body = const Padding(
        padding: EdgeInsets.all(HulamSpace.xl),
        child: Center(
          child: CircularProgressIndicator(semanticsLabel: 'Loading'),
        ),
      );
    } else if (_loadError != null) {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_loadError!, textAlign: TextAlign.center),
          const SizedBox(height: HulamSpace.sm),
          OutlinedButton(onPressed: _load, child: const Text('Try again')),
        ],
      );
    } else if (_pending != null) {
      body = _buildPending(theme, _pending!);
    } else if (widget.balancePhp < kMinWithdrawalPhp) {
      body = Text(
        'You need at least ${formatPeso(kMinWithdrawalPhp)} in your On-App Balance to withdraw. '
        'Your balance is ${formatPeso(widget.balancePhp)}.',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: colors.onSurfaceVariant,
        ),
      );
    } else {
      body = _buildForm(theme);
    }

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          HulamSpace.lg,
          0,
          HulamSpace.lg,
          HulamSpace.lg + bottomInset,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Withdraw balance',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Available: ${formatPeso(widget.balancePhp)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: HulamSpace.md),
              body,
              if (_submitError != null) ...[
                const SizedBox(height: HulamSpace.sm),
                Text(
                  _submitError!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.error,
                  ),
                ),
              ],
              if (!_loading && _history.any((w) => !w.isPending)) ...[
                const SizedBox(height: HulamSpace.lg),
                Text('Recent withdrawals', style: theme.textTheme.titleSmall),
                for (final w in _history.where((w) => !w.isPending))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      '${formatPeso(w.amountPhp)} to ${w.methodLabel} ••${w.accountNumberLast4}',
                    ),
                    subtitle: Text(
                      w.status == 'paid' && w.payoutReference != null
                          ? 'Ref: ${w.payoutReference}'
                          : (w.adminNotes ?? ''),
                    ),
                    trailing: Text(w.statusLabel),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPending(ThemeData theme, WalletWithdrawal pending) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(HulamSpace.md),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(HulamRadius.md),
          ),
          child: Text(
            '${formatPeso(pending.amountPhp)} to ${pending.methodLabel} '
            '••${pending.accountNumberLast4} (${pending.accountName}) is being processed. '
            'It usually arrives within 1–3 business days.',
          ),
        ),
        const SizedBox(height: HulamSpace.sm),
        OutlinedButton(
          onPressed: _submitting ? null : _cancelPending,
          child: const Text('Cancel withdrawal'),
        ),
      ],
    );
  }

  Widget _buildForm(ThemeData theme) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'gcash', label: Text('GCash')),
              ButtonSegment(value: 'maya', label: Text('Maya')),
            ],
            selected: {_method},
            onSelectionChanged: _submitting
                ? null
                : (selection) => setState(() => _method = selection.first),
          ),
          const SizedBox(height: HulamSpace.md),
          TextFormField(
            controller: _amount,
            enabled: !_submitting,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
            ],
            decoration: InputDecoration(
              labelText: 'Amount',
              prefixText: '₱ ',
              helperText: 'Minimum ${formatPeso(kMinWithdrawalPhp)}',
              suffixIcon: TextButton(
                onPressed: _submitting
                    ? null
                    : () => _amount.text = widget.balancePhp.toStringAsFixed(2),
                child: const Text('Max'),
              ),
            ),
            validator: _validateAmount,
          ),
          const SizedBox(height: HulamSpace.sm),
          TextFormField(
            controller: _name,
            enabled: !_submitting,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Account name',
              helperText: 'Exactly as registered in the app',
            ),
            validator: (value) => (value ?? '').trim().length < 2
                ? 'Enter the account name'
                : null,
          ),
          const SizedBox(height: HulamSpace.sm),
          TextFormField(
            controller: _number,
            enabled: !_submitting,
            keyboardType: TextInputType.phone,
            autofillHints: const [AutofillHints.telephoneNumber],
            decoration: const InputDecoration(
              labelText: 'Mobile number',
              hintText: '09XXXXXXXXX',
            ),
            validator: (value) => normalizePhMobile(value ?? '') == null
                ? 'Enter an 11-digit number starting with 09'
                : null,
          ),
          const SizedBox(height: HulamSpace.md),
          FilledButton(
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Request withdrawal'),
          ),
          const SizedBox(height: HulamSpace.xs),
          Text(
            'The amount is held from your balance until it is sent. You can cancel while it is processing.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
