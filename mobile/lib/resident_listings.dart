import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'sample_catalog.dart';

enum ListingOffer {
  borrow('Borrow'),
  rent('Rent'),
  both('Borrow or rent');

  const ListingOffer(this.label);
  final String label;
}

class ResidentListing {
  const ResidentListing({
    required this.name,
    required this.category,
    required this.description,
    required this.offer,
    required this.dailyRate,
    this.blockedDates = const [],
    this.photoAsset,
  });

  final String name;
  final String category;
  final String description;
  final ListingOffer offer;
  final int? dailyRate;
  final List<DateTimeRange> blockedDates;
  final String? photoAsset;
}

class ResidentListings extends StatefulWidget {
  const ResidentListings({super.key, required this.listings});

  final List<ResidentListing> listings;

  @override
  State<ResidentListings> createState() => _ResidentListingsState();
}

class _ResidentListingsState extends State<ResidentListings> {
  Future<void> _edit([int? index]) async {
    final saved = await Navigator.of(context).push<ResidentListing>(
      MaterialPageRoute(
        builder: (_) => _ListingEditor(
          listing: index == null ? null : widget.listings[index],
        ),
      ),
    );
    if (!mounted || saved == null) return;
    setState(() {
      if (index == null) {
        widget.listings.add(saved);
      } else {
        widget.listings[index] = saved;
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('My listings')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        FilledButton.icon(
          onPressed: () => _edit(),
          icon: const Icon(Icons.add),
          label: const Text('Add listing'),
        ),
        const SizedBox(height: 16),
        if (widget.listings.isEmpty)
          const Text('Add a tool you can lend or rent to neighbors.'),
        for (final (index, listing) in widget.listings.indexed)
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            child: ListTile(
              leading: switch (listing.photoAsset) {
                final String photo => ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.asset(
                    photo,
                    width: 48,
                    height: 48,
                    fit: BoxFit.cover,
                  ),
                ),
                null => const Icon(Icons.handyman_outlined),
              },
              title: Text(listing.name),
              subtitle: Text(
                [
                  listing.category,
                  listing.offer.label,
                  if (listing.dailyRate case final int rate) '₱$rate/day',
                ].join(' · '),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _edit(index),
            ),
          ),
      ],
    ),
  );
}

class _ListingEditor extends StatefulWidget {
  const _ListingEditor({this.listing});

  final ResidentListing? listing;

  @override
  State<_ListingEditor> createState() => _ListingEditorState();
}

class _ListingEditorState extends State<_ListingEditor> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.listing?.name);
  late final _description = TextEditingController(
    text: widget.listing?.description,
  );
  late final _rate = TextEditingController(
    text: widget.listing?.dailyRate?.toString(),
  );
  late String? _category = widget.listing?.category;
  late ListingOffer _offer = widget.listing?.offer ?? ListingOffer.borrow;

  static const _categories = [
    'Power tools',
    'Garden equipment',
    'Ladders',
    'Other equipment',
  ];

  late String? _photoAsset = widget.listing?.photoAsset;
  late final _blockedDates = [...?widget.listing?.blockedDates];

  Future<void> _blockDates() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final range = await showDateRangePicker(
      context: context,
      firstDate: today,
      lastDate: DateTime(today.year + 1, today.month, today.day),
      builder: (context, child) {
        final theme = Theme.of(context);
        return Theme(
          data: theme.copyWith(
            datePickerTheme: theme.datePickerTheme.copyWith(
              rangePickerHeaderHeadlineStyle: theme.textTheme.titleMedium,
            ),
          ),
          child: child!,
        );
      },
    );
    if (!mounted || range == null || _blockedDates.contains(range)) return;
    setState(() {
      _blockedDates.add(range);
      _blockedDates.sort((a, b) => a.start.compareTo(b.start));
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _rate.dispose();
    super.dispose();
  }

  Future<void> _choosePhoto() async {
    final photo = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Choose a sample photo')),
            for (final tool in catalog)
              if (tool.image case final String image)
                ListTile(
                  leading: Image.asset(image, width: 56, fit: BoxFit.cover),
                  title: Text(tool.name),
                  onTap: () => Navigator.of(context).pop(image),
                ),
          ],
        ),
      ),
    );
    if (mounted && photo != null) setState(() => _photoAsset = photo);
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    Navigator.of(context).pop(
      ResidentListing(
        name: _name.text.trim(),
        category: _category!,
        description: _description.text.trim(),
        offer: _offer,
        blockedDates: List.unmodifiable(_blockedDates),
        photoAsset: _photoAsset,
        dailyRate: _offer == ListingOffer.borrow ? null : int.parse(_rate.text),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.listing == null ? 'Add listing' : 'Edit listing'),
    ),
    body: SafeArea(
      child: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Equipment name'),
              validator: (value) => value?.trim().isNotEmpty == true
                  ? null
                  : 'Enter an equipment name.',
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _category,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Category'),
              items: [
                for (final category in _categories)
                  DropdownMenuItem(value: category, child: Text(category)),
              ],
              onChanged: (value) => _category = value,
              validator: (value) => value == null ? 'Choose a category.' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _description,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Description'),
              validator: (value) => value?.trim().isNotEmpty == true
                  ? null
                  : 'Describe the equipment.',
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<ListingOffer>(
              initialValue: _offer,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Offer type'),
              items: [
                for (final offer in ListingOffer.values)
                  DropdownMenuItem(value: offer, child: Text(offer.label)),
              ],
              onChanged: (offer) {
                if (offer != null) setState(() => _offer = offer);
              },
            ),
            if (_offer != ListingOffer.borrow) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _rate,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Daily rental rate',
                  prefixText: '₱ ',
                ),
                validator: (value) => (int.tryParse(value ?? '') ?? 0) > 0
                    ? null
                    : 'Enter a daily rate greater than zero.',
              ),
            ],
            const SizedBox(height: 20),
            Text(
              'Availability',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Text(
              'Block dates when the equipment cannot be picked up or used.',
            ),
            for (final range in _blockedDates)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${MaterialLocalizations.of(context).formatMediumDate(range.start)} – '
                  '${MaterialLocalizations.of(context).formatMediumDate(range.end)}',
                ),
                trailing: IconButton(
                  tooltip: 'Remove blocked dates',
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _blockedDates.remove(range)),
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _blockDates,
                icon: const Icon(Icons.event_busy_outlined),
                label: const Text('Block dates'),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Listing photo',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (_photoAsset case final String photo)
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.asset(photo, height: 144, fit: BoxFit.cover),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: _choosePhoto,
                    icon: const Icon(Icons.photo_outlined),
                    label: Text(
                      _photoAsset == null
                          ? 'Choose sample photo'
                          : 'Change sample photo',
                    ),
                  ),
                  if (_photoAsset != null)
                    TextButton(
                      onPressed: () => setState(() => _photoAsset = null),
                      child: const Text('Remove photo'),
                    ),
                ],
              ),
            ),
            FilledButton(onPressed: _save, child: const Text('Save listing')),
          ],
        ),
      ),
    ),
  );
}
