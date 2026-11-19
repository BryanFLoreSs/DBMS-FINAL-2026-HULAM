import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'resident_app_bar.dart';

class ResidentRequestHistory extends StatefulWidget {
  const ResidentRequestHistory({
    super.key,
    required this.client,
    required this.authUserId,
    required this.onBack,
    this.ownerListingId,
  });

  final SupabaseClient client;
  final String authUserId;
  final VoidCallback onBack;
  final int? ownerListingId;

  @override
  State<ResidentRequestHistory> createState() => _ResidentRequestHistoryState();
}

class _ResidentRequestHistoryState extends State<ResidentRequestHistory> {
  late Future<PostgrestList> _requests = _load();
  static const _pageSize = 50;
  final List<int?> _pageStarts = [null];
  bool _declining = false;

  Future<void> _reload() async {
    final requests = _load();
    setState(() {
      _requests = requests;
    });
    try {
      await requests;
    } catch (_) {
      // The FutureBuilder displays the error and retry action.
    }
  }

  void _changePage({int? after}) {
    setState(() {
      if (after == null) {
        _pageStarts.removeLast();
      } else {
        _pageStarts.add(after);
      }
      _requests = _load();
    });
  }

  Future<PostgrestList> _load() async {
    final after = _pageStarts.last;
    final ownerListingId = widget.ownerListingId;
    int? requesterId;
    if (ownerListingId == null) {
      final profile = await widget.client
          .from('user_accounts')
          .select('user_id')
          .eq('auth_user_id', widget.authUserId)
          .eq('account_role', 'resident')
          .eq('account_status', 'active')
          .single();
      requesterId = profile['user_id'] as int;
    }

    final query = widget.client
        .from('equipment_requests')
        .select(
          'request_id, request_type, request_status, requested_start_date, '
          'requested_end_date, equipment_transactions(transaction_status, '
          'released_at, return_due_at, returned_at, deposit_confirmed_at), '
          'equipment_listings(item_name)',
        );
    final filtered = ownerListingId == null
        ? query.eq('requester_id', requesterId!)
        : query.eq('listing_id', ownerListingId);
    final page = after == null ? filtered : filtered.lt('request_id', after);
    return page.order('request_id', ascending: false).limit(_pageSize + 1);
  }

  Future<void> _decline(int requestId) async {
    if (_declining) return;
    setState(() => _declining = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Decline this request?'),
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
      await widget.client.rpc(
        'decline_equipment_request',
        params: {'target_request_id': requestId},
      );
      if (mounted) await _reload();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not decline the request.')),
      );
      await _reload();
    } finally {
      if (mounted) setState(() => _declining = false);
    }
  }

  Future<void> _advance(int requestId, String action) async {
    if (_declining) return;
    setState(() => _declining = true);
    try {
      await widget.client.rpc(
        'advance_equipment_request',
        params: {'target_request_id': requestId, 'action': action},
      );
      if (mounted) await _reload();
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: ResidentAppBar(
        title: widget.ownerListingId == null
            ? 'My requests'
            : 'Incoming requests',
        leading: IconButton(
          icon: const BackButtonIcon(),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: _declining ? null : widget.onBack,
        ),
      ),
      body: SafeArea(
        child: FutureBuilder<PostgrestList>(
          future: _requests,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Could not load requests.'),
                    TextButton(onPressed: _reload, child: const Text('Retry')),
                  ],
                ),
              );
            }
            final rows = snapshot.requireData;
            final hasNext = rows.length > _pageSize;
            final requests = hasNext ? rows.sublist(0, _pageSize) : rows;
            return RefreshIndicator(
              onRefresh: _reload,
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: requests.isEmpty ? 1 : requests.length + 1,
                itemBuilder: (context, index) {
                  if (index < requests.length) {
                    return _requestTile(requests[index]);
                  }
                  return Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      if (requests.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            _pageStarts.length == 1
                                ? 'No requests yet.'
                                : 'No older requests found.',
                          ),
                        ),
                      if (_pageStarts.length > 1)
                        TextButton(
                          onPressed: _declining ? null : () => _changePage(),
                          child: const Text('Newer requests'),
                        ),
                      if (hasNext)
                        TextButton(
                          onPressed: _declining
                              ? null
                              : () => _changePage(
                                  after: requests.last['request_id'] as int,
                                ),
                          child: const Text('Older requests'),
                        ),
                    ],
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _requestTile(Map<String, dynamic> request) {
    final localizations = MaterialLocalizations.of(context);
    String formatDate(String field) => localizations.formatMediumDate(
      DateTime.parse(request[field] as String),
    );

    final transaction = switch (request['equipment_transactions']) {
      [final Map<String, dynamic> row] => row,
      final Map<String, dynamic> row => row,
      _ => null,
    };
    String formatTimestamp(String value) {
      final localTime = DateTime.parse(value).toLocal();
      final time = localizations.formatTimeOfDay(
        TimeOfDay.fromDateTime(localTime),
        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
      );
      return '${localizations.formatMediumDate(localTime)} · $time';
    }

    final status = switch (transaction?['transaction_status']) {
      'awaiting_release' => 'Awaiting pickup',
      'released' => 'Released',
      'returned' => 'Returned',
      _ => switch (request['request_status']) {
        'approved' => 'Approved',
        'declined' => 'Declined',
        _ => 'Pending',
      },
    };
    final offer = request['request_type'] == 'rent' ? 'Rental' : 'Borrowing';
    final reference = '$offer request #${request['request_id']}';
    final itemName = switch (request['equipment_listings']) {
      {'item_name': final String name} => name,
      _ => null,
    };
    return ListTile(
      title: Text(itemName ?? reference),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (itemName != null) Text(reference),
          Text(
            "${formatDate('requested_start_date')} – "
            "${formatDate('requested_end_date')}",
          ),
          Text(status),
          if (transaction?['transaction_status'] == 'released' &&
              DateTime.parse(transaction!['return_due_at'] as String)
                  .isBefore(DateTime.now()))
            const Text('Overdue'),
          if (widget.ownerListingId != null)
            Wrap(
              children: [
                if (status == 'Pending' || status == 'Approved')
                  TextButton(
                    onPressed: _declining
                        ? null
                        : () =>
                              _advance(request['request_id'] as int, 'approve'),
                    child: const Text('Approve'),
                  ),
                if (status == 'Awaiting pickup')
                  TextButton(
                    onPressed: _declining
                        ? null
                        : () => _advance(
                            request['request_id'] as int,
                            transaction?['deposit_confirmed_at'] == null
                                ? 'confirm_deposit'
                                : 'release',
                          ),
                    child: Text(
                      transaction?['deposit_confirmed_at'] == null
                          ? 'Confirm deposit received'
                          : 'Record pickup',
                    ),
                  ),
                if (status == 'Released')
                  TextButton(
                    onPressed: _declining
                        ? null
                        : () =>
                              _advance(request['request_id'] as int, 'return'),
                    child: const Text('Record return'),
                  ),
              ],
            ),
          if (transaction?['return_due_at'] case final String due)
            Text('Return due ${formatTimestamp(due)}'),
          if (transaction?['released_at'] case final String released)
            Text('Released ${formatTimestamp(released)}'),
          if (transaction?['returned_at'] case final String returned)
            Text('Returned ${formatTimestamp(returned)}'),
        ],
      ),
      trailing: widget.ownerListingId != null && status == 'Pending'
          ? TextButton(
              onPressed: _declining
                  ? null
                  : () => _decline(request['request_id'] as int),
              child: const Text('Decline'),
            )
          : null,
    );
  }
}
