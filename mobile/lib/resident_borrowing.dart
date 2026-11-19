import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'resident_app_bar.dart';
import 'listing_photos.dart';

class CreateBorrowListing extends StatefulWidget {
  const CreateBorrowListing({super.key, required this.client});

  final SupabaseClient client;

  @override
  State<CreateBorrowListing> createState() => _CreateBorrowListingState();
}

class _CreateBorrowListingState extends State<CreateBorrowListing> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _description = TextEditingController();
  bool _saving = false;
  String _offer = 'borrow';
  String _rate = '';
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.client.rpc(
        'create_equipment_listing',
        params: {
          'equipment_name': _name.text.trim(),
          'equipment_description': _description.text.trim(),
          'offer': _offer,
          'daily_rate': _offer == 'borrow' ? null : num.parse(_rate),
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not create the listing. Try again.';
        });
      }
    }
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'This field is required.' : null;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: const ResidentAppBar(title: 'Add listing'),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Your item will appear in Explore after admin review.',
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _name,
                enabled: !_saving,
                decoration: const InputDecoration(labelText: 'Equipment name'),
                validator: _required,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _description,
                enabled: !_saving,
                decoration: const InputDecoration(labelText: 'Description'),
                minLines: 3,
                maxLines: 6,
                validator: _required,
              ),
              DropdownButtonFormField<String>(
                initialValue: _offer,
                decoration: const InputDecoration(labelText: 'Offer type'),
                items: const [
                  DropdownMenuItem(value: 'borrow', child: Text('Borrowing')),
                  DropdownMenuItem(value: 'rent', child: Text('Rental')),
                  DropdownMenuItem(
                    value: 'both',
                    child: Text('Borrowing and rental'),
                  ),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _offer = value!),
              ),
              if (_offer != 'borrow')
                TextFormField(
                  decoration: const InputDecoration(
                    labelText: 'Daily rental rate (₱)',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  enabled: !_saving,
                  onChanged: (value) => _rate = value.trim(),
                  validator: (value) {
                    final rate = num.tryParse(value ?? '');
                    return rate == null ||
                            !rate.isFinite ||
                            rate <= 0 ||
                            rate > 9999999999.99
                        ? 'Enter a positive daily rate.'
                        : null;
                  },
                ),
              if (_error case final error?) Text(error),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'Saving…' : 'Create listing'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class BrowseBorrowListings extends StatefulWidget {
  const BrowseBorrowListings({super.key, required this.client});

  final SupabaseClient client;

  @override
  State<BrowseBorrowListings> createState() => _BrowseBorrowListingsState();
}

class _BrowseBorrowListingsState extends State<BrowseBorrowListings> {
  final _query = TextEditingController();
  late DateTimeRange _dates;
  late Future<PostgrestList> _results;
  bool _submitting = false;
  String _mode = 'borrow';

  @override
  void initState() {
    super.initState();
    final today = DateUtils.dateOnly(DateTime.now());
    _dates = DateTimeRange(start: today, end: today);
    _results = _search();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Map<String, String> get _dateParams => {
    'mode': _mode,
    'start_on': _dates.start.toIso8601String().substring(0, 10),
    'end_on': _dates.end.toIso8601String().substring(0, 10),
  };

  Future<PostgrestList> _search() async =>
      await widget.client.rpc<PostgrestList>(
        'search_equipment_listings',
        params: {..._dateParams, 'search_text': _query.text},
      );

  void _refresh() {
    setState(() {
      _results = _search();
    });
  }

  Future<void> _chooseDates() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final dates = await showDateRangePicker(
      context: context,
      firstDate: today,
      lastDate: DateTime(today.year + 1, today.month, today.day),
      initialDateRange: _dates.start.isBefore(today) ? null : _dates,
    );
    if (!mounted || dates == null) return;
    setState(() {
      _dates = dates;
      _results = _search();
    });
  }

  Future<void> _reviewAndRequest(Map<String, dynamic> listing) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(listing['item_name'] as String),
          scrollable: true,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(listing['description'] as String),
              ListingPhotos(
                client: widget.client,
                listingId: listing['listing_id'] as int,
              ),
              const SizedBox(height: 16),
              Text('Dates: ${_dateLabel(context)}'),
              if (_mode == 'rent')
                Text(
                  '₱${listing['rental_rate']} per day · ${DateUtils.dateOnly(_dates.end).difference(DateUtils.dateOnly(_dates.start)).inDays + 1} days',
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Send request'),
            ),
          ],
        ),
      );
      if (!mounted || confirm != true) return;
      await widget.client.rpc<int>(
        'request_equipment_listing',
        params: {..._dateParams, 'target_listing': listing['listing_id']},
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Request sent for ${listing['item_name']}. '
            'Waiting for the owner to approve.',
          ),
        ),
      );
      Navigator.pop(context, true);
    } on PostgrestException catch (error) {
      if (!mounted) return;
      _showError(
        error.code == 'P0001'
            ? error.message
            : 'Could not send the request. Try again.',
      );
      _refresh();
    } catch (_) {
      if (mounted) _showError('Could not send the request. Try again.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _showError(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  String _dateLabel(BuildContext context) {
    final format = MaterialLocalizations.of(context).formatMediumDate;
    return DateUtils.isSameDay(_dates.start, _dates.end)
        ? format(_dates.start)
        : '${format(_dates.start)} – ${format(_dates.end)}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const ResidentAppBar(title: 'Explore'),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _query,
              enabled: !_submitting,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _refresh(),
              decoration: InputDecoration(
                labelText: 'Search equipment',
                suffixIcon: IconButton(
                  tooltip: 'Search',
                  onPressed: _submitting ? null : _refresh,
                  icon: const Icon(Icons.search),
                ),
              ),
            ),
          ),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'borrow', label: Text('Borrow')),
              ButtonSegment(value: 'rent', label: Text('Rent')),
            ],
            selected: {_mode},
            onSelectionChanged: _submitting
                ? null
                : (selection) => setState(() {
                    _mode = selection.single;
                    _results = _search();
                  }),
          ),
          TextButton.icon(
            onPressed: _submitting ? null : _chooseDates,
            icon: const Icon(Icons.date_range),
            label: Text(_dateLabel(context)),
          ),
          Expanded(
            child: FutureBuilder<PostgrestList>(
              future: _results,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: TextButton(
                      onPressed: _refresh,
                      child: const Text('Could not load equipment. Retry'),
                    ),
                  );
                }
                final items = snapshot.requireData;
                if (items.isEmpty) {
                  return const Center(
                    child: Text('No equipment available for these dates.'),
                  );
                }
                return ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return ListTile(
                      title: Text(item['item_name'] as String),
                      subtitle: Text(
                        item['description'] as String,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: TextButton(
                        onPressed: _submitting
                            ? null
                            : () => _reviewAndRequest(item),
                        child: const Text('View details'),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}
