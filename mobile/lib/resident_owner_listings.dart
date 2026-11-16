import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'resident_app_bar.dart';
import 'resident_borrowing.dart';
import 'resident_request_history.dart';

class ResidentOwnerListings extends StatefulWidget {
  const ResidentOwnerListings({
    super.key,
    required this.client,
    required this.userId,
    required this.signingOut,
    required this.onSignOut,
    this.error,
  });

  final SupabaseClient client;
  final String userId;
  final bool signingOut;
  final VoidCallback onSignOut;
  final String? error;

  @override
  State<ResidentOwnerListings> createState() => _ResidentOwnerListingsState();
}

class _ResidentOwnerListingsState extends State<ResidentOwnerListings> {
  final _form = GlobalKey<FormState>();
  late Future<PostgrestList> _listings;
  int? _editingId;
  int? _incomingListingId;
  Future<PostgrestList>? _blockedDates;
  String _name = '';
  String _description = '';
  String? _saveError;
  bool _saving = false;
  bool _changingBlocks = false;
  bool _showRequests = false;
  String? _blockError;

  @override
  void initState() {
    super.initState();
    _listings = _load();
  }

  Future<PostgrestList> _load() async {
    Future<Map<String, dynamic>?> findProfile() => widget.client
        .from('user_accounts')
        .select('user_id')
        .eq('auth_user_id', widget.userId)
        .eq('account_role', 'resident')
        .eq('account_status', 'active')
        .maybeSingle();
    var profile = await findProfile();
    if (profile == null) {
      try {
        await widget.client.rpc('activate_confirmed_resident');
      } on PostgrestException catch (error) {
        if (error.code == '42501') throw const _ProfileUnavailable();
        rethrow;
      }
      profile = await findProfile();
    }
    if (profile == null) throw const _ProfileUnavailable();

    return await widget.client
        .from('equipment_listings')
        .select('listing_id, item_name, description')
        .eq('owner_id', profile['user_id'] as int)
        .order('item_name')
        .order('listing_id');
  }

  Future<void> _addListing() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CreateBorrowListing(client: widget.client),
      ),
    );
    if (!mounted || created != true) return;
    setState(() {
      _listings = _load();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Listing created. Waiting for admin review.'),
      ),
    );
  }

  Future<void> _explore() async {
    final requested = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => BrowseBorrowListings(client: widget.client),
      ),
    );
    if (mounted && requested == true) setState(() => _showRequests = true);
  }

  void _edit(Map<String, dynamic> listing) {
    setState(() {
      _editingId = listing['listing_id'] as int;
      _blockedDates = _loadBlockedDates(_editingId!);
      _name = listing['item_name'] as String;
      _description = listing['description'] as String;
      _saveError = null;
      _blockError = null;
    });
  }

  Future<PostgrestList> _loadBlockedDates(int listingId) async {
    return await widget.client
        .from('equipment_availability')
        .select('availability_id, blocked_start_date, blocked_end_date')
        .eq('listing_id', listingId)
        .order('blocked_start_date')
        .order('blocked_end_date');
  }

  Future<void> _confirmBlockRemoval(int blockId, int listingId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove blocked dates?'),
        content: const Text(
          'This removes the availability block from your listing.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _editingId != listingId) return;
    await _removeBlock(blockId, listingId);
  }

  Future<void> _addBlock(int listingId) async {
    if (_changingBlocks || _saving || widget.signingOut) return;
    final today = DateUtils.dateOnly(DateTime.now());
    final range = await showDateRangePicker(
      context: context,
      firstDate: today,
      lastDate: DateTime(today.year + 1, today.month, today.day),
    );
    if (!mounted ||
        range == null ||
        _editingId != listingId ||
        _changingBlocks ||
        _saving ||
        widget.signingOut) {
      return;
    }

    setState(() {
      _changingBlocks = true;
      _blockError = null;
    });
    try {
      await widget.client.rpc(
        'add_listing_date_block',
        params: {
          'target_listing': listingId,
          'start_on': range.start.toIso8601String().substring(0, 10),
          'end_on': range.end.toIso8601String().substring(0, 10),
        },
      );
      if (mounted) {
        setState(() {
          _blockedDates = _loadBlockedDates(listingId);
        });
      }
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(() {
          _blockError = error.code == '23P01'
              ? 'These dates overlap an approved reservation.'
              : 'Could not block these dates. Try again.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _blockError = 'Could not block these dates. Try again.');
      }
    } finally {
      if (mounted) setState(() => _changingBlocks = false);
    }
  }

  Future<void> _removeBlock(int blockId, int listingId) async {
    if (_changingBlocks || _saving || widget.signingOut) return;
    setState(() {
      _changingBlocks = true;
      _blockError = null;
    });
    try {
      final removed = await widget.client
          .from('equipment_availability')
          .delete()
          .eq('availability_id', blockId)
          .eq('listing_id', listingId)
          .select('availability_id')
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _blockedDates = _loadBlockedDates(listingId);
        if (removed == null) _blockError = 'This block is no longer available.';
      });
    } catch (_) {
      if (mounted) {
        setState(() => _blockError = 'Could not remove the block. Try again.');
      }
    } finally {
      if (mounted) setState(() => _changingBlocks = false);
    }
  }

  Future<void> _save() async {
    final id = _editingId;
    if (id == null ||
        _saving ||
        _changingBlocks ||
        !_form.currentState!.validate()) {
      return;
    }
    _form.currentState!.save();
    setState(() {
      _saving = true;
      _saveError = null;
    });

    try {
      final saved = await widget.client
          .from('equipment_listings')
          .update({'item_name': _name, 'description': _description})
          .eq('listing_id', id)
          .select('listing_id')
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        if (saved == null) {
          _saveError = 'You no longer have access to edit this listing.';
        } else {
          _editingId = null;
          _listings = _load();
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _saveError = 'Could not save the listing. Try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_showRequests || _incomingListingId != null) {
      return ResidentRequestHistory(
        client: widget.client,
        authUserId: widget.userId,
        ownerListingId: _incomingListingId,
        onBack: () => setState(() {
          _showRequests = false;
          _incomingListingId = null;
        }),
      );
    }
    final editing = _editingId != null;
    return Scaffold(
      appBar: ResidentAppBar(
        title: editing ? 'Edit listing' : 'My listings',
        leading: editing
            ? IconButton(
                icon: const BackButtonIcon(),
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: _saving || _changingBlocks
                    ? null
                    : () => setState(() => _editingId = null),
              )
            : null,
        actions: [
          if (!editing)
            IconButton(
              tooltip: 'My requests',
              icon: const Icon(Icons.receipt_long_outlined),
              onPressed: widget.signingOut
                  ? null
                  : () => setState(() => _showRequests = true),
            ),
          TextButton(
            onPressed: widget.signingOut || _saving || _changingBlocks
                ? null
                : widget.onSignOut,
            child: Text(widget.signingOut ? 'Signing out…' : 'Sign out'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (widget.error case final error?)
              Padding(
                padding: const EdgeInsets.all(16),
                child: _errorText(context, error),
              ),
            Expanded(child: editing ? _editor(context) : _listingList()),
          ],
        ),
      ),
    );
  }

  Widget _listingActions() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Wrap(
      spacing: 8,
      alignment: WrapAlignment.center,
      children: [
        FilledButton.icon(
          onPressed: widget.signingOut ? null : _addListing,
          icon: const Icon(Icons.add),
          label: const Text('Add listing'),
        ),
        OutlinedButton.icon(
          onPressed: widget.signingOut ? null : _explore,
          icon: const Icon(Icons.search),
          label: const Text('Explore'),
        ),
      ],
    ),
  );

  Widget _listingList() {
    return FutureBuilder<PostgrestList>(
      future: _listings,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          final message = snapshot.error is _ProfileUnavailable
              ? 'Your HULAM profile is not active. Contact the project owner for access.'
              : 'Could not load your listings.';
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(message, textAlign: TextAlign.center),
                  TextButton(
                    onPressed: () => setState(() {
                      _listings = _load();
                    }),
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          );
        }

        final listings = snapshot.requireData;
        if (listings.isEmpty) {
          return Column(
            children: [
              _listingActions(),
              const Expanded(
                child: Center(
                  child: Text('You have no equipment listings yet.'),
                ),
              ),
            ],
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: listings.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) return _listingActions();
            final listing = listings[index - 1];
            return Card(
              child: ListTile(
                title: Text(listing['item_name'] as String),
                subtitle: Text(
                  listing['description'] as String,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: 'Incoming requests for ${listing['item_name']}',
                  icon: const Icon(Icons.inbox_outlined),
                  onPressed: widget.signingOut
                      ? null
                      : () => setState(
                          () =>
                              _incomingListingId = listing['listing_id'] as int,
                        ),
                ),
                onTap: () => _edit(listing),
              ),
            );
          },
        );
      },
    );
  }

  Widget _editor(BuildContext context) {
    return Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextFormField(
            initialValue: _name,
            enabled: !_saving,
            decoration: const InputDecoration(labelText: 'Equipment name'),
            textInputAction: TextInputAction.next,
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Enter an equipment name.'
                : null,
            onSaved: (value) => _name = value!.trim(),
          ),
          const SizedBox(height: 12),
          TextFormField(
            initialValue: _description,
            enabled: !_saving,
            decoration: const InputDecoration(labelText: 'Description'),
            minLines: 3,
            maxLines: 6,
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Enter a description.'
                : null,
            onSaved: (value) => _description = value!.trim(),
          ),
          if (_saveError case final error?) ...[
            const SizedBox(height: 12),
            _errorText(context, error),
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _saving || _changingBlocks || widget.signingOut
                ? null
                : _save,
            child: Text(_saving ? 'Saving…' : 'Save changes'),
          ),
          const SizedBox(height: 24),
          Text('Blocked dates', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _changingBlocks || _saving || widget.signingOut
                  ? null
                  : () => _addBlock(_editingId!),
              icon: const Icon(Icons.date_range),
              label: const Text('Block dates'),
            ),
          ),
          if (_blockError case final error?) _errorText(context, error),
          FutureBuilder<PostgrestList>(
            future: _blockedDates,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              if (snapshot.hasError) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _errorText(context, 'Could not load blocked dates.'),
                    TextButton(
                      onPressed: () => setState(() {
                        _blockedDates = _loadBlockedDates(_editingId!);
                      }),
                      child: const Text('Retry blocked dates'),
                    ),
                  ],
                );
              }
              final ranges = snapshot.requireData;
              if (ranges.isEmpty) return const Text('No blocked dates.');
              final localizations = MaterialLocalizations.of(context);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final range in ranges)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(_formatDateRange(localizations, range)),
                      trailing: TextButton(
                        onPressed:
                            _changingBlocks || _saving || widget.signingOut
                            ? null
                            : () => _confirmBlockRemoval(
                                range['availability_id'] as int,
                                _editingId!,
                              ),
                        child: const Text('Remove block'),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  String _formatDateRange(
    MaterialLocalizations localizations,
    Map<String, dynamic> range,
  ) {
    final start = DateTime.parse(range['blocked_start_date'] as String);
    final end = DateTime.parse(range['blocked_end_date'] as String);
    final firstDay = localizations.formatMediumDate(start);
    return start == end
        ? firstDay
        : '$firstDay – ${localizations.formatMediumDate(end)}';
  }

  Widget _errorText(BuildContext context, String message) => Semantics(
    liveRegion: true,
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}

class _ProfileUnavailable implements Exception {
  const _ProfileUnavailable();
}
