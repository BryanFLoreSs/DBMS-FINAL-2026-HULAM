import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'listing_photos.dart';
import 'pickup_map.dart';
import 'resident_app_bar.dart';
import 'resident_theme.dart';
import 'resident_ui.dart';

Future<PostgrestList> loadActiveEquipmentCategories(
  SupabaseClient client,
) async {
  try {
    return await client
        .from('equipment_categories')
        .select('category_id, category_name, description')
        .order('category_name');
  } catch (_) {
    // Graceful fallback when an environment or test mock omits categories.
    return const [];
  }
}

Widget equipmentCategoryDropdownField({
  Key? key,
  required PostgrestList categories,
  required int? categoryId,
  required bool enabled,
  required ValueChanged<int?> onChanged,
}) {
  final validCategoryId =
      categories.any((category) => category['category_id'] == categoryId)
      ? categoryId
      : null;
  return DropdownButtonFormField<int?>(
    key: key,
    initialValue: validCategoryId,
    isExpanded: true,
    decoration: const InputDecoration(
      labelText: 'Category',
      hintText: 'Optional',
    ),
    items: [
      const DropdownMenuItem<int?>(value: null, child: Text('No category')),
      for (final category in categories)
        if (category['category_id'] case final int id)
          DropdownMenuItem<int?>(
            value: id,
            child: Text(
              category['category_name'] as String? ?? 'Other',
              overflow: TextOverflow.ellipsis,
            ),
          ),
    ],
    onChanged: enabled ? onChanged : null,
  );
}

class CreateBorrowListing extends StatefulWidget {
  const CreateBorrowListing({
    super.key,
    required this.client,
    this.requirePhoto = true,
  });

  final SupabaseClient client;
  final bool requirePhoto;

  @override
  State<CreateBorrowListing> createState() => _CreateBorrowListingState();
}

class _CreateBorrowListingState extends State<CreateBorrowListing> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _pickupLocation = TextEditingController();
  final _deposit = TextEditingController(text: '100');
  final _rate = TextEditingController();
  PostgrestList _categories = const [];
  int? _categoryId;
  PickupCoordinates? _pickupCoordinates;
  final List<CompressedListingPhoto> _selectedPhotos = [];
  int? _pendingUploadListingId;
  bool _pickingPhoto = false;
  bool _saving = false;
  String _offer = 'borrow';
  String? _photoError;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadCategories();
  }

  Future<void> _loadCategories() async {
    final categories = await loadActiveEquipmentCategories(widget.client);
    if (!mounted || categories.isEmpty) return;
    setState(() {
      _categories = categories;
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _pickupLocation.dispose();
    _deposit.dispose();
    _rate.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto(ImageSource source) async {
    if (_pickingPhoto || _saving) return;
    if (_selectedPhotos.length >= kMaxCreateListingPhotos) {
      setState(
        () => _photoError =
            'You can attach up to $kMaxCreateListingPhotos photos here.',
      );
      return;
    }
    setState(() {
      _pickingPhoto = true;
      _photoError = null;
    });
    try {
      final compressed = await pickAndCompressListingPhoto(source);
      if (!mounted || compressed == null) return;
      setState(() {
        _selectedPhotos.add(compressed);
        _photoError = null;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _photoError = 'Could not process that photo. Try another JPG, PNG, or WebP image.',
        );
      }
    } finally {
      if (mounted) setState(() => _pickingPhoto = false);
    }
  }

  Future<bool> _uploadSelectedPhotos(int listingId) async {
    while (_selectedPhotos.isNotEmpty) {
      final next = _selectedPhotos.first;
      await uploadListingPhoto(widget.client, listingId, next);
      _selectedPhotos.removeAt(0);
    }
    return true;
  }

  Future<void> _save() async {
    if (_saving || _pickingPhoto) return;
    if (_pendingUploadListingId case final existingId?) {
      setState(() {
        _saving = true;
        _photoError = null;
        _error = null;
      });
      try {
        await _uploadSelectedPhotos(existingId);
        if (mounted) Navigator.pop(context, true);
      } catch (_) {
        if (mounted) {
          setState(() {
            _saving = false;
            _photoError = 'Photo upload still failed. Check your connection and tap Retry photo upload.';
          });
        }
      }
      return;
    }

    final formValid = _form.currentState!.validate();
    if (widget.requirePhoto && _selectedPhotos.isEmpty) {
      setState(() {
        _photoError =
            'Add at least one photo of your equipment before listing.';
      });
      return;
    }
    if (!formValid) return;
    setState(() {
      _saving = true;
      _error = null;
      _photoError = null;
    });
    try {
      final created = await widget.client.rpc(
        'create_equipment_listing',
        params: {
          'equipment_name': _name.text.trim(),
          'equipment_description': _description.text.trim(),
          'offer': _offer,
          'daily_rate': _offer == 'borrow'
              ? null
              : num.parse(_rate.text.trim()),
          if (_categoryId != null) 'target_category_id': _categoryId,
          if (_pickupLocation.text.trim().isNotEmpty)
            'target_pickup_location': _pickupLocation.text.trim(),
          'target_deposit_amount': num.parse(_deposit.text.trim()),
          if (_pickupCoordinates case final coords?) ...{
            'target_pickup_lat': coords.lat,
            'target_pickup_lng': coords.lng,
          },
        },
      );
      final listingId = created is num ? created.toInt() : null;
      if (_selectedPhotos.isNotEmpty && listingId != null) {
        try {
          await _uploadSelectedPhotos(listingId);
        } catch (_) {
          if (mounted) {
            setState(() {
              _saving = false;
              _pendingUploadListingId = listingId;
              _photoError = 'Listing created, but photo upload failed. Tap Retry photo upload below.';
            });
          }
          return;
        }
      }
      if (mounted) Navigator.pop(context, true);
    } on PostgrestException catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.code == '42501'
              ? 'Verify your Barangay 10 ID before creating a listing.'
              : 'Could not create the listing. Try again.';
        });
      }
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);
    final detailsEnabled = !_saving && _pendingUploadListingId == null;
    return PopScope(
      canPop: !_saving && _pendingUploadListingId == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving && _pendingUploadListingId != null) {
          Navigator.pop(context, true);
        }
      },
      child: Scaffold(
        appBar: const ResidentAppBar(title: 'Add listing'),
        body: SafeArea(
          child: Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(HulamSpace.lg),
              children: [
                Container(
                  padding: const EdgeInsets.all(HulamSpace.md),
                  decoration: BoxDecoration(
                    color: status.background[HulamTone.info],
                    borderRadius: BorderRadius.circular(HulamRadius.md),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(
                          Icons.verified_user_outlined,
                          size: 18,
                          color: status.foreground[HulamTone.info],
                        ),
                      ),
                      const SizedBox(width: HulamSpace.sm),
                      Expanded(
                        child: Text(
                          'Your item will appear in Explore after admin review.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: status.foreground[HulamTone.info],
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: HulamSpace.md),
                Container(
                  padding: const EdgeInsets.all(HulamSpace.lg),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(HulamRadius.lg),
                    border: Border.all(color: colors.outlineVariant),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Equipment details',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Share the condition, size, and included parts so neighbors know what to expect.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: HulamSpace.lg),
                      // Compressed item photo picker
                      Container(
                        padding: const EdgeInsets.all(HulamSpace.md),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(HulamRadius.md),
                          border: Border.all(
                            color: _photoError != null
                                ? colors.error
                                : colors.outlineVariant,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              widget.requirePhoto
                                  ? 'Item photos * (${_selectedPhotos.length}/$kMaxCreateListingPhotos)'
                                  : 'Item photos (${_selectedPhotos.length}/$kMaxCreateListingPhotos)',
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Automatically resized & compressed to compact WebP before upload.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: HulamSpace.sm),
                            if (_selectedPhotos.isNotEmpty) ...[
                              SizedBox(
                                height: 148,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: _selectedPhotos.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(width: HulamSpace.sm),
                                  itemBuilder: (context, index) {
                                    final photo = _selectedPhotos[index];
                                    return SizedBox(
                                      width: 148,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Expanded(
                                            child: Stack(
                                              fit: StackFit.expand,
                                              children: [
                                                ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        HulamRadius.md,
                                                      ),
                                                  child: Image.memory(
                                                    photo.bytes,
                                                    fit: BoxFit.cover,
                                                    semanticLabel:
                                                        'Selected equipment photo ${index + 1}',
                                                  ),
                                                ),
                                                if (index == 0)
                                                  Positioned(
                                                    left: 6,
                                                    top: 6,
                                                    child: Container(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 8,
                                                            vertical: 2,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: Colors.black
                                                            .withValues(
                                                              alpha: 0.65,
                                                            ),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              99,
                                                            ),
                                                      ),
                                                      child: const Text(
                                                        'Cover',
                                                        style: TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                Positioned(
                                                  right: 0,
                                                  top: 0,
                                                  child: IconButton(
                                                    tooltip:
                                                        'Remove photo ${index + 1}',
                                                    onPressed: _saving
                                                        ? null
                                                        : () => setState(
                                                            () =>
                                                                _selectedPhotos
                                                                    .removeAt(
                                                                      index,
                                                                    ),
                                                          ),
                                                    style: IconButton.styleFrom(
                                                      backgroundColor: Colors
                                                          .black
                                                          .withValues(
                                                            alpha: 0.65,
                                                          ),
                                                      foregroundColor:
                                                          Colors.white,
                                                      minimumSize: const Size(
                                                        48,
                                                        48,
                                                      ),
                                                      tapTargetSize:
                                                          MaterialTapTargetSize
                                                              .padded,
                                                    ),
                                                    icon: const Icon(
                                                      Icons.close_rounded,
                                                      size: 20,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'Compressed to ${photo.formattedSize} · ready to upload',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  color:
                                                      status
                                                          .foreground[HulamTone
                                                          .success],
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: HulamSpace.sm),
                            ],
                            if (_selectedPhotos.length <
                                kMaxCreateListingPhotos)
                              Wrap(
                                spacing: HulamSpace.sm,
                                runSpacing: HulamSpace.xs,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: _saving || _pickingPhoto
                                        ? null
                                        : () => _pickPhoto(ImageSource.camera),
                                    icon: const Icon(
                                      Icons.photo_camera_outlined,
                                      size: 18,
                                    ),
                                    label: Text(
                                      _pickingPhoto
                                          ? 'Compressing…'
                                          : 'Take photo',
                                    ),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _saving || _pickingPhoto
                                        ? null
                                        : () => _pickPhoto(ImageSource.gallery),
                                    icon: const Icon(
                                      Icons.photo_library_outlined,
                                      size: 18,
                                    ),
                                    label: const Text('Gallery'),
                                  ),
                                ],
                              ),
                            if (_photoError case final err?) ...[
                              const SizedBox(height: HulamSpace.sm),
                              HulamErrorBanner(message: err),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: HulamSpace.md),
                      TextFormField(
                        controller: _name,
                        enabled: detailsEnabled,
                        decoration: const InputDecoration(
                          labelText: 'Equipment name',
                          hintText: 'e.g. Heavy-Duty Folding Table (6ft)',
                        ),
                        textInputAction: TextInputAction.next,
                        validator: _required,
                      ),
                      const SizedBox(height: HulamSpace.md),
                      if (_categories.isNotEmpty) ...[
                        equipmentCategoryDropdownField(
                          categories: _categories,
                          categoryId: _categoryId,
                          enabled: detailsEnabled,
                          onChanged: (value) =>
                              setState(() => _categoryId = value),
                        ),
                        const SizedBox(height: HulamSpace.md),
                      ],
                      TextFormField(
                        controller: _description,
                        enabled: detailsEnabled,
                        decoration: const InputDecoration(
                          labelText: 'Description',
                          hintText: 'Condition, included accessories, and pickup notes',
                          alignLabelWithHint: true,
                        ),
                        minLines: 3,
                        maxLines: 6,
                        validator: _required,
                      ),
                      const SizedBox(height: HulamSpace.md),
                      TextFormField(
                        controller: _pickupLocation,
                        enabled: detailsEnabled,
                        decoration: const InputDecoration(
                          labelText: 'Pickup location (optional)',
                          hintText: 'e.g. Purok 3, near Barangay 10 Hall',
                          prefixIcon: Icon(Icons.location_on_outlined),
                        ),
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.next,
                        validator: (value) {
                          if ((value?.trim().length ?? 0) > 200) {
                            return 'Keep pickup location under 200 characters.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: HulamSpace.md),
                      PickupPinField(
                        coordinates: _pickupCoordinates,
                        enabled: detailsEnabled,
                        onChanged: (coords) =>
                            setState(() => _pickupCoordinates = coords),
                        onSuggestedLandmark: (label) {
                          if (_pickupLocation.text.trim().isEmpty) {
                            _pickupLocation.text = label;
                          }
                        },
                      ),
                      const SizedBox(height: HulamSpace.md),
                      DropdownButtonFormField<String>(
                        initialValue: _offer,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Offer type',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'borrow',
                            child: Text('Borrowing'),
                          ),
                          DropdownMenuItem(
                            value: 'rent',
                            child: Text('Rental'),
                          ),
                          DropdownMenuItem(
                            value: 'both',
                            child: Text('Borrowing and rental'),
                          ),
                        ],
                        onChanged: !detailsEnabled
                            ? null
                            : (value) => setState(() => _offer = value!),
                      ),
                      if (_offer != 'borrow') ...[
                        const SizedBox(height: HulamSpace.md),
                        TextFormField(
                          controller: _rate,
                          decoration: const InputDecoration(
                            labelText: 'Daily rental rate (₱)',
                            prefixText: '₱ ',
                            suffixText: '/ day',
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          enabled: detailsEnabled,
                          validator: (value) {
                            final rate = num.tryParse((value ?? '').trim());
                            return rate == null ||
                                    !rate.isFinite ||
                                    rate <= 0 ||
                                    rate > 9999999999.99
                                ? 'Enter a positive daily rate.'
                                : null;
                          },
                        ),
                      ],
                      const SizedBox(height: HulamSpace.md),
                      TextFormField(
                        controller: _deposit,
                        decoration: const InputDecoration(
                          labelText: 'Refundable deposit (₱)',
                          prefixText: '₱ ',
                          helperText: 'Paid via PayMongo GCash after approval (min ₱100).',
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        enabled: detailsEnabled,
                        validator: (value) {
                          final deposit = num.tryParse((value ?? '').trim());
                          return deposit == null ||
                                  !deposit.isFinite ||
                                  deposit < 100 ||
                                  deposit > 9999999999.99
                              ? 'Enter a deposit of at least ₱100.'
                              : null;
                        },
                      ),
                      if (_error case final error?) ...[
                        const SizedBox(height: HulamSpace.md),
                        HulamErrorBanner(message: error),
                      ],
                      const SizedBox(height: HulamSpace.lg),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 52),
                        child: FilledButton(
                          onPressed: _saving ? null : _save,
                          child: Text(
                            _saving
                                ? 'Saving…'
                                : _pendingUploadListingId != null
                                ? 'Retry photo upload'
                                : 'Create listing',
                          ),
                        ),
                      ),
                      const SizedBox(height: HulamSpace.sm),
                      Text(
                        'You can add more photos and block unavailable dates after creating.',
                        textAlign: TextAlign.start,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class BrowseBorrowListings extends StatefulWidget {
  const BrowseBorrowListings({
    super.key,
    required this.client,
    this.onRequestSent,
    this.appBarActions,
    this.showBrandHeader = false,
    this.isVerified = true,
    this.hasIdDocument = true,
    this.onVerifyId,
  });

  final SupabaseClient client;

  /// When set, Explore is embedded as a home tab: after a request is sent this
  /// is called instead of closing the screen.
  final VoidCallback? onRequestSent;
  final List<Widget>? appBarActions;
  final bool showBrandHeader;
  final bool isVerified;
  final bool hasIdDocument;
  final VoidCallback? onVerifyId;

  @override
  State<BrowseBorrowListings> createState() => _BrowseBorrowListingsState();
}

class _BrowseBorrowListingsState extends State<BrowseBorrowListings> {
  final _query = TextEditingController();
  final Map<int, Future<String?>> _coverPhotoFutures = {};
  Timer? _searchDebounce;
  late DateTimeRange _dates;
  late Future<PostgrestList> _results;
  PostgrestList _categories = const [];
  int? _categoryId;
  String _mode = 'borrow';

  @override
  void initState() {
    super.initState();
    final today = DateUtils.dateOnly(DateTime.now());
    _dates = DateTimeRange(start: today, end: today);
    _results = _search();
    _loadCategories();
  }

  Future<String?> _coverPhotoFor(int listingId) =>
      _coverPhotoFutures.putIfAbsent(
        listingId,
        () => loadListingCoverPhotoUrl(widget.client, listingId),
      );

  Future<void> _loadCategories() async {
    final categories = await loadActiveEquipmentCategories(widget.client);
    if (!mounted || categories.isEmpty) return;
    setState(() {
      _categories = categories;
    });
  }

  String get _selectedCategoryLabel {
    final selected = _categoryId;
    if (selected == null) return 'All categories';
    for (final category in _categories) {
      if (category['category_id'] == selected) {
        return category['category_name'] as String? ?? 'All categories';
      }
    }
    return 'All categories';
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onQueryChanged(String _) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      _refresh();
    });
  }

  Map<String, String> get _dateParams => {
    'mode': _mode,
    'start_on': _dates.start.toIso8601String().substring(0, 10),
    'end_on': _dates.end.toIso8601String().substring(0, 10),
  };

  Future<PostgrestList> _search() async =>
      await widget.client.rpc<PostgrestList>(
        'search_equipment_listings',
        params: {
          ..._dateParams,
          'search_text': _query.text,
          if (_categoryId != null) 'target_category_id': _categoryId,
        },
      );

  bool get _hasActiveFilters =>
      _query.text.trim().isNotEmpty || _categoryId != null;

  void _clearFilters() {
    _searchDebounce?.cancel();
    _query.clear();
    setState(() {
      _categoryId = null;
      _results = _search();
    });
  }

  void _refresh() {
    setState(() {
      _results = _search();
    });
  }

  Future<void> _pullRefresh() async {
    final next = _search();
    setState(() {
      _coverPhotoFutures.clear();
      _results = next;
    });
    try {
      await next;
    } catch (_) {
      // The FutureBuilder handles and displays the retryable error state.
    }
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

  int get _days =>
      DateUtils.dateOnly(_dates.end)
          .difference(DateUtils.dateOnly(_dates.start))
          .inDays +
      1;

  Future<void> _openProduct(Map<String, dynamic> listing) async {
    final requested = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _ProductPage(
          client: widget.client,
          listing: listing,
          mode: _mode,
          dateLabel: _dateLabel(context),
          days: _days,
          coverPhotoFuture: _coverPhotoFor(listing['listing_id'] as int),
          isVerified: widget.isVerified,
          hasIdDocument: widget.hasIdDocument,
          onVerifyId: widget.onVerifyId,
          submit: () => _send(listing),
        ),
      ),
    );
    if (!mounted) return;
    if (requested == true) {
      if (widget.onRequestSent case final onRequestSent?) {
        onRequestSent();
        return;
      }
      Navigator.pop(context, true);
    } else {
      // The item may have been booked meanwhile; show fresh availability.
      _refresh();
    }
  }

  /// Sends the request. Returns an error message, or null on success.
  Future<String?> _send(Map<String, dynamic> listing) async {
    try {
      await widget.client.rpc<int>(
        'request_equipment_listing',
        params: {..._dateParams, 'target_listing': listing['listing_id']},
      );
      return null;
    } on PostgrestException catch (error) {
      if (error.code == 'P0001') return error.message;
      if (error.code == '42501') {
        return 'Verify your Barangay 10 ID before sending a request.';
      }
      return 'Could not send the request. Try again.';
    } catch (_) {
      return 'Could not send the request. Check your connection and try again.';
    }
  }

  DateTimeRange _weekendRange(DateTime today) {
    final daysUntilSaturday = (DateTime.saturday - today.weekday) % 7;
    final saturday = today.add(Duration(days: daysUntilSaturday));
    return DateTimeRange(
      start: saturday,
      end: saturday.add(const Duration(days: 1)),
    );
  }

  void _selectDateRange(DateTimeRange range) {
    if (DateUtils.isSameDay(_dates.start, range.start) &&
        DateUtils.isSameDay(_dates.end, range.end)) {
      return;
    }
    setState(() {
      _dates = range;
      _results = _search();
    });
  }

  String _dateLabel(BuildContext context) {
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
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
    String fmt(DateTime d) =>
        '${weekdays[d.weekday - 1]}, ${months[d.month - 1]} ${d.day}';
    return DateUtils.isSameDay(_dates.start, _dates.end)
        ? fmt(_dates.start)
        : '${fmt(_dates.start)} – ${fmt(_dates.end)}';
  }

  String _bannerDateLabel() {
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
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
    final start = _dates.start;
    final end = _dates.end;
    if (DateUtils.isSameDay(start, end)) {
      return '${weekdays[start.weekday - 1]}, ${months[start.month - 1]} ${start.day}';
    }
    if (start.month == end.month && start.year == end.year) {
      return '${months[start.month - 1]} ${start.day}–${end.day}';
    }
    return '${months[start.month - 1]} ${start.day} – ${months[end.month - 1]} ${end.day}';
  }

  void _showHowItWorks() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const steps = [
      (
        '1',
        'Pick & request',
        'Browse Barangay 10 tools, select your dates, and send a request. No charge today.',
      ),
      (
        '2',
        'Pay GCash deposit',
        'Once the owner approves, pay the refundable deposit (and rental fee, if any) via PayMongo GCash.',
      ),
      (
        '3',
        'Chat & pick up',
        'Message the owner in-app, check the pickup location, and collect the item.',
      ),
      (
        '4',
        'Return & build trust',
        'Return by 11:59 PM on your last booked day. Owners rate borrowers to keep the community safe.',
      ),
    ];
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            HulamSpace.lg,
            0,
            HulamSpace.lg,
            HulamSpace.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'How HULAM works',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: HulamSpace.xs),
              Text(
                'Borrow or rent tools from Barangay 10 neighbors in 4 simple steps.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: HulamSpace.md),
              for (final (numLabel, title, body) in steps)
                Padding(
                  padding: const EdgeInsets.only(bottom: HulamSpace.md),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 24,
                        child: Text(
                          '$numLabel.',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: HulamSpace.xs),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              body,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: HulamSpace.xs),
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: double.infinity,
                  minHeight: 48,
                ),
                child: FilledButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: const Text('Got it'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final today = DateUtils.dateOnly(DateTime.now());
    final tomorrow = today.add(const Duration(days: 1));
    final todayRange = DateTimeRange(start: today, end: today);
    final tomorrowRange = DateTimeRange(start: tomorrow, end: tomorrow);
    final weekendRange = _weekendRange(today);
    bool sameRange(DateTimeRange a, DateTimeRange b) =>
        DateUtils.isSameDay(a.start, b.start) &&
        DateUtils.isSameDay(a.end, b.end);

    return Scaffold(
      appBar: widget.showBrandHeader
          ? null
          : ResidentAppBar(title: 'Explore', actions: widget.appBarActions),
      body: SafeArea(
        top: !widget.showBrandHeader,
        child: RefreshIndicator(
          onRefresh: _pullRefresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: HulamExploreHero(
                  title: 'Tools near you',
                  subtitle: 'Borrow or rent equipment in Barangay 10',
                  topInset: widget.showBrandHeader
                      ? MediaQuery.paddingOf(context).top
                      : 0,
                  topBar: widget.showBrandHeader
                      ? Row(
                          children: [
                            const ResidentBrandMark(size: 30),
                            const SizedBox(width: HulamSpace.sm + 2),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'HULAM',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          fontWeight: FontWeight.w800,
                                          height: 1.1,
                                        ),
                                  ),
                                  Text(
                                    'Barangay 10',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: _showHowItWorks,
                              tooltip: 'How HULAM works',
                              icon: const Icon(Icons.help_outline_rounded),
                            ),
                            ...?widget.appBarActions,
                          ],
                        )
                      : null,
                  searchBar: HulamFloatingSearchBar(
                    controller: _query,
                    hintText: 'Search equipment',
                    onChanged: _onQueryChanged,
                    onSubmitted: (_) {
                      _searchDebounce?.cancel();
                      _refresh();
                    },
                    onClear: () {
                      _searchDebounce?.cancel();
                      _query.clear();
                      _refresh();
                    },
                    onFilterTap: _chooseDates,
                    filterTooltip: 'Select rental dates',
                    hasActiveFilter: _hasActiveFilters,
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  HulamSpace.lg,
                  HulamSpace.sm,
                  HulamSpace.lg,
                  0,
                ),
                sliver: SliverToBoxAdapter(
                  child: HulamAvailabilityBanner(
                    headline: _mode == 'borrow'
                        ? 'Free local borrowing'
                        : 'Daily equipment rentals',
                    detail:
                        '${_bannerDateLabel()} · $_days ${_days == 1 ? 'day' : 'days'}',
                    ctaLabel: 'Change dates',
                    onTapCta: _chooseDates,
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  HulamSpace.lg,
                  HulamSpace.sm,
                  HulamSpace.lg,
                  0,
                ),
                sliver: SliverToBoxAdapter(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (mode, label, icon) in const [
                          (
                            'borrow',
                            'Borrow',
                            Icons.volunteer_activism_outlined,
                          ),
                          ('rent', 'Rent', Icons.sell_outlined),
                        ]) ...[
                          HulamCategoryCircle(
                            label: label,
                            icon: icon,
                            selected: _mode == mode,
                            onTap: () {
                              if (_mode == mode) return;
                              setState(() {
                                _mode = mode;
                                _results = _search();
                              });
                            },
                          ),
                          const SizedBox(width: HulamSpace.sm),
                        ],
                        HulamCategoryCircle(
                          label: 'Today',
                          icon: Icons.today_outlined,
                          selected: sameRange(_dates, todayRange),
                          onTap: () => _selectDateRange(todayRange),
                        ),
                        const SizedBox(width: HulamSpace.sm),
                        HulamCategoryCircle(
                          label: 'Tomorrow',
                          icon: Icons.event_outlined,
                          selected: sameRange(_dates, tomorrowRange),
                          onTap: () => _selectDateRange(tomorrowRange),
                        ),
                        const SizedBox(width: HulamSpace.sm),
                        HulamCategoryCircle(
                          label: 'Weekend',
                          icon: Icons.weekend_outlined,
                          selected: sameRange(_dates, weekendRange),
                          onTap: () => _selectDateRange(weekendRange),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_categories.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    HulamSpace.lg,
                    HulamSpace.xs,
                    HulamSpace.lg,
                    0,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: PopupMenuButton<int>(
                        tooltip: 'Filter by category',
                        onSelected: (value) {
                          final next = value < 0 ? null : value;
                          if (_categoryId == next) return;
                          setState(() {
                            _categoryId = next;
                            _results = _search();
                          });
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem<int>(
                            value: -1,
                            child: Text('All categories'),
                          ),
                          for (final category in _categories)
                            if (category['category_id'] case final int id)
                              PopupMenuItem<int>(
                                value: id,
                                child: Text(
                                  category['category_name'] as String? ??
                                      'Other',
                                ),
                              ),
                        ],
                        child: Semantics(
                          button: true,
                          label: 'Category filter: $_selectedCategoryLabel',
                          child: ExcludeSemantics(
                            child: Chip(
                              avatar: Icon(
                                Icons.category_outlined,
                                size: 17,
                                color: _categoryId != null
                                    ? colors.primary
                                    : null,
                              ),
                              label: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      _selectedCategoryLabel,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  const Icon(Icons.arrow_drop_down, size: 18),
                                ],
                              ),
                              backgroundColor: _categoryId != null
                                  ? colors.primaryContainer.withValues(
                                      alpha: 0.45,
                                    )
                                  : null,
                              side: _categoryId != null
                                  ? BorderSide(color: colors.primary)
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              FutureBuilder<PostgrestList>(
                future: _results,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done &&
                      !snapshot.hasData) {
                    return const SliverToBoxAdapter(
                      child: _GridSkeleton(key: ValueKey('loading')),
                    );
                  }
                  if (snapshot.hasError) {
                    return SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: HulamSpace.xl,
                        ),
                        child: HulamStateMessage(
                          key: const ValueKey('error'),
                          icon: Icons.cloud_off,
                          tone: HulamTone.danger,
                          title: 'Could not load equipment',
                          message: 'Check your connection and try again.',
                          actionLabel: 'Retry',
                          onAction: _refresh,
                        ),
                      ),
                    );
                  }
                  final items = snapshot.data;
                  if (items == null) {
                    return const SliverToBoxAdapter(
                      child: _GridSkeleton(key: ValueKey('loading')),
                    );
                  }
                  if (items.isEmpty) {
                    return SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: HulamSpace.xl,
                        ),
                        child: HulamStateMessage(
                          key: const ValueKey('empty'),
                          icon: Icons.search_off,
                          title: _hasActiveFilters
                              ? 'No matching equipment'
                              : 'Nothing available',
                          message: _hasActiveFilters
                              ? 'No available equipment matches your current search or category filter.'
                              : 'No equipment available for these dates. Try other dates or switch between Borrow and Rent.',
                          actionLabel: _hasActiveFilters
                              ? 'Clear filters'
                              : null,
                          onAction: _hasActiveFilters ? _clearFilters : null,
                        ),
                      ),
                    );
                  }
                  return _resultsSlivers(context, items);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _resultsSlivers(BuildContext context, PostgrestList items) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final cardExtent =
        264.0 + (textScale > 1.0 ? (textScale - 1.0) * 124.0 : 0.0);
    return SliverMainAxisGroup(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            HulamSpace.lg,
            HulamSpace.md,
            HulamSpace.lg,
            HulamSpace.xs,
          ),
          sliver: SliverToBoxAdapter(
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: HulamSpace.sm,
                runSpacing: 2,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Available equipment',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${items.length} ${items.length == 1 ? 'item' : 'items'}',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colors.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            HulamSpace.lg,
            HulamSpace.sm,
            HulamSpace.lg,
            HulamSpace.xl,
          ),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 240,
              mainAxisSpacing: HulamSpace.md,
              crossAxisSpacing: HulamSpace.md,
              mainAxisExtent: cardExtent,
            ),
            itemCount: items.length,
            itemBuilder: (context, index) => HulamFadeSlideIn(
              index: index,
              child: HulamPressScale(
                child: _ProductCard(
                  item: items[index],
                  photoFuture: _coverPhotoFor(
                    items[index]['listing_id'] as int,
                  ),
                  onOpen: () => _openProduct(items[index]),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

String _price(Map<String, dynamic> item) {
  final rate = item['rental_rate'];
  if (rate == null) return 'Free';
  final value = rate as num;
  return '₱${value.toStringAsFixed(value % 1 == 0 ? 0 : 2)}';
}

/// A tile that renders the listing's cover photo when available, or falls back
/// to a tinted background with an icon guessed from the item name.
class _ProductThumb extends StatelessWidget {
  const _ProductThumb({
    required this.name,
    required this.id,
    this.size = 34,
    this.photoFuture,
  });

  final String name;
  final int id;
  final double size;
  final Future<String?>? photoFuture;

  static IconData iconFor(String name) {
    final text = name.toLowerCase();
    for (final (words, icon) in const [
      (['ladder', 'hagdan'], Icons.stairs_outlined),
      (['table', 'mesa', 'chair', 'silya'], Icons.table_restaurant_outlined),
      (['cutter', 'grass', 'mower', 'trimmer'], Icons.grass),
      (['drill', 'saw', 'grinder', 'hammer'], Icons.hardware_outlined),
      (['tent', 'canopy', 'trapal'], Icons.festival_outlined),
      (['speaker', 'sound', 'mic'], Icons.speaker_outlined),
      (['shovel', 'pala', 'rake'], Icons.yard_outlined),
    ]) {
      if (words.any(text.contains)) return icon;
    }
    return Icons.handyman_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tones = [
      (colors.primaryContainer, colors.onPrimaryContainer),
      (colors.secondaryContainer, colors.onSecondaryContainer),
      (colors.tertiaryContainer, colors.onTertiaryContainer),
    ];
    final (background, foreground) = tones[id % tones.length];
    final placeholder = ExcludeSemantics(
      child: ColoredBox(
        color: background,
        child: Center(
          child: Container(
            width: size * 1.9,
            height: size * 1.9,
            decoration: BoxDecoration(
              color: colors.surface.withValues(alpha: 0.72),
              shape: BoxShape.circle,
            ),
            child: Icon(iconFor(name), size: size, color: foreground),
          ),
        ),
      ),
    );
    return Hero(
      tag: 'listing-$id',
      child: photoFuture == null
          ? placeholder
          : FutureBuilder<String?>(
              future: photoFuture,
              builder: (context, snapshot) {
                final url = snapshot.data;
                if (url == null || url.isEmpty) return placeholder;
                return ExcludeSemantics(
                  child: Image.network(
                    url,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: double.infinity,
                    loadingBuilder: (context, child, progress) =>
                        progress == null ? child : placeholder,
                    errorBuilder: (context, error, stack) => placeholder,
                  ),
                );
              },
            ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.item,
    this.photoFuture,
    required this.onOpen,
  });

  final Map<String, dynamic> item;
  final Future<String?>? photoFuture;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);
    final name = item['item_name'] as String;
    final free = item['rental_rate'] == null;
    final badgeFg = free
        ? status.foreground[HulamTone.success]!
        : status.foreground[HulamTone.info]!;
    return MergeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(HulamRadius.lg),
          boxShadow: HulamShadows.card(colors),
        ),
        child: Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onOpen,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 112,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _ProductThumb(
                        name: name,
                        id: item['listing_id'] as int,
                        photoFuture: photoFuture,
                      ),
                      Positioned(
                        left: HulamSpace.sm,
                        top: HulamSpace.sm,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: HulamSpace.sm,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surface.withValues(alpha: 0.96),
                            borderRadius: BorderRadius.circular(HulamRadius.sm),
                            border: Border.all(color: colors.outlineVariant),
                          ),
                          child: Text(
                            free ? 'Borrow' : 'Rent',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: badgeFg,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(HulamSpace.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: HulamSpace.xs),
                        Text.rich(
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          TextSpan(
                            text: free ? 'Free borrow' : _price(item),
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                            children: [
                              if (!free)
                                TextSpan(
                                  text: ' / day',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (item['deposit_amount'] case final num dep)
                              '₱${dep.toStringAsFixed(dep % 1 == 0 ? 0 : 2)} deposit'
                            else
                              '₱100 deposit',
                            if ((item['pickup_location'] as String?)?.trim()
                                case final String loc when loc.isNotEmpty)
                              loc,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const Spacer(),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                'View details',
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: colors.primary,
                                ),
                              ),
                            ),
                            const SizedBox(width: HulamSpace.xs),
                            Icon(
                              Icons.arrow_forward_rounded,
                              size: 15,
                              color: colors.primary,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Grey placeholder cards that pulse while results load.
class _GridSkeleton extends StatelessWidget {
  const _GridSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final cardExtent =
        264.0 + (textScale > 1.0 ? (textScale - 1.0) * 124.0 : 0.0);
    return Semantics(
      label: 'Loading equipment',
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(HulamSpace.lg),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 240,
          mainAxisSpacing: HulamSpace.md,
          crossAxisSpacing: HulamSpace.md,
          mainAxisExtent: cardExtent,
        ),
        itemCount: 4,
        itemBuilder: (context, index) => DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(HulamRadius.lg),
          ),
        ),
      ),
    );
  }
}

/// The product page: photos, price, how borrowing works, and a sticky
/// request bar. Requests go through a review sheet before they are sent.
class _ProductPage extends StatefulWidget {
  const _ProductPage({
    required this.client,
    required this.listing,
    required this.mode,
    required this.dateLabel,
    required this.days,
    this.coverPhotoFuture,
    this.isVerified = true,
    this.hasIdDocument = true,
    this.onVerifyId,
    required this.submit,
  });

  final SupabaseClient client;
  final Map<String, dynamic> listing;
  final String mode;
  final String dateLabel;
  final int days;
  final Future<String?>? coverPhotoFuture;
  final bool isVerified;
  final bool hasIdDocument;
  final VoidCallback? onVerifyId;
  final Future<String?> Function() submit;

  @override
  State<_ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends State<_ProductPage> {
  final _scroll = ScrollController();
  bool _showBarTitle = false;
  bool _openingReview = false;
  bool _sending = false;
  bool _sent = false;
  String? _error;
  int _shake = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    final show = _scroll.hasClients && _scroll.offset > 120;
    if (show != _showBarTitle) {
      setState(() => _showBarTitle = show);
    }
  }

  bool get _rent => widget.mode == 'rent';
  String get _name => widget.listing['item_name'] as String;

  String? get _total {
    final rate = widget.listing['rental_rate'];
    if (!_rent || rate == null) return null;
    final total = (rate as num) * widget.days;
    return '₱${total.toStringAsFixed(total % 1 == 0 ? 0 : 2)}';
  }

  Future<void> _review() async {
    if (_sending || _openingReview) return;
    setState(() => _openingReview = true);
    bool? confirm;
    try {
      confirm = await showModalBottomSheet<bool>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (context) => _ReviewSheet(
          name: _name,
          dateLabel: widget.dateLabel,
          days: widget.days,
          rent: _rent,
          price: _rent ? '${_price(widget.listing)} per day' : null,
          total: _total,
          depositAmount: (widget.listing['deposit_amount'] as num?) ?? 100,
        ),
      );
    } finally {
      if (mounted) setState(() => _openingReview = false);
    }
    if (!mounted || confirm != true) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final error = await widget.submit();
    if (!mounted) return;
    setState(() {
      _sending = false;
      _sent = error == null;
      _error = error;
      if (error != null) _shake++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);
    final id = widget.listing['listing_id'] as int;
    return PopScope(
      canPop: !_sending && !_sent,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_sending && _sent) {
          Navigator.pop(context, true);
        }
      },
      child: Scaffold(
        body: AnimatedSwitcher(
          duration: HulamMotion.of(context, HulamMotion.slow),
          child: _sent
              ? _success(context)
              : CustomScrollView(
                  key: const ValueKey('details'),
                  controller: _scroll,
                  slivers: [
                    SliverAppBar(
                      pinned: true,
                      expandedHeight: 224,
                      backgroundColor: forest,
                      foregroundColor: Colors.white,
                      leadingWidth: 64,
                      leading: Center(
                        child: Semantics(
                          button: true,
                          label: MaterialLocalizations.of(context)
                              .backButtonTooltip,
                          excludeSemantics: true,
                          child: Tooltip(
                            message: MaterialLocalizations.of(context)
                                .backButtonTooltip,
                            child: InkWell(
                              onTap: _sending
                                  ? null
                                  : () => Navigator.of(context).maybePop(),
                              customBorder: const CircleBorder(),
                              child: Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.58),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.28),
                                  ),
                                ),
                                child: const Icon(
                                  Icons.arrow_back_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      title: ExcludeSemantics(
                        excluding: !_showBarTitle,
                        child: AnimatedOpacity(
                          opacity: _showBarTitle ? 1 : 0,
                          duration: HulamMotion.of(context, HulamMotion.quick),
                          child: Text(
                            _name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      flexibleSpace: FlexibleSpaceBar(
                        background: Stack(
                          fit: StackFit.expand,
                          children: [
                            _ProductThumb(
                              name: _name,
                              id: id,
                              size: 54,
                              photoFuture: widget.coverPhotoFuture,
                            ),
                            IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.black.withValues(alpha: 0.52),
                                      Colors.transparent,
                                    ],
                                    stops: const [0.0, 0.42],
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: -1,
                              height: 22,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: theme.scaffoldBackgroundColor,
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(24),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          HulamSpace.lg,
                          HulamSpace.xs,
                          HulamSpace.lg,
                          HulamSpace.xl,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            HulamFadeSlideIn(
                              child: Text(
                                _name,
                                style: theme.textTheme.headlineSmall,
                              ),
                            ),
                            const SizedBox(height: HulamSpace.sm),
                            HulamFadeSlideIn(
                              index: 1,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text.rich(
                                    TextSpan(
                                      text: _rent
                                          ? _price(widget.listing)
                                          : 'Free to borrow',
                                      style: theme.textTheme.titleLarge
                                          ?.copyWith(
                                            color: colors.primary,
                                            fontWeight: FontWeight.w700,
                                          ),
                                      children: [
                                        if (_rent)
                                          TextSpan(
                                            text: ' per day',
                                            style: theme.textTheme.bodyMedium
                                                ?.copyWith(
                                                  color:
                                                      colors.onSurfaceVariant,
                                                ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: HulamSpace.sm),
                                  Wrap(
                                    spacing: HulamSpace.sm,
                                    runSpacing: HulamSpace.xs,
                                    children: [
                                      HulamStatusChip(
                                        label:
                                            ((widget.listing['owner_name']
                                                        as String?)
                                                    ?.trim()
                                                    .isNotEmpty ??
                                                false)
                                            ? '${(widget.listing['owner_name'] as String).trim()} · Verified owner'
                                            : 'Verified Barangay 10 owner',
                                        tone: HulamTone.success,
                                        icon: Icons.verified_user_outlined,
                                      ),
                                      if ((widget.listing['category_name']
                                                  as String?)
                                              ?.trim()
                                          case final String category
                                          when category.isNotEmpty)
                                        HulamStatusChip(
                                          label: category,
                                          tone: HulamTone.neutral,
                                          icon: Icons.category_outlined,
                                        ),
                                      HulamStatusChip(
                                        label: 'Available ${widget.dateLabel}',
                                        tone: HulamTone.neutral,
                                        icon: Icons.event_available_outlined,
                                      ),
                                      if ((widget.listing['pickup_location']
                                                  as String?)
                                              ?.trim()
                                          case final String pickup
                                          when pickup.isNotEmpty)
                                        HulamStatusChip(
                                          label: 'Pickup: $pickup',
                                          tone: HulamTone.info,
                                          icon: Icons.location_on_outlined,
                                        ),
                                      if (widget.listing['deposit_amount']
                                          case final num deposit)
                                        HulamStatusChip(
                                          label:
                                              'Deposit: ₱${deposit.toStringAsFixed(deposit % 1 == 0 ? 0 : 2)} (GCash)',
                                          tone: HulamTone.attention,
                                          icon: Icons.shield_outlined,
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: HulamSpace.md),
                            ListingPhotos(client: widget.client, listingId: id),
                            HulamFadeSlideIn(
                              index: 2,
                              child: Text(
                                widget.listing['description'] as String,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  height: 1.55,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const HulamSectionHeader('How handover works'),
                            Container(
                              padding: const EdgeInsets.all(HulamSpace.md + 2),
                              decoration: BoxDecoration(
                                color: colors.surface,
                                borderRadius: BorderRadius.circular(
                                  HulamRadius.lg,
                                ),
                                border: Border.all(
                                  color: colors.outlineVariant,
                                ),
                              ),
                              child: Column(
                                children: [
                                  for (final (index, (icon, text)) in [
                                    (
                                      Icons.send_outlined,
                                      'Send your request — no payment needed today.',
                                    ),
                                    (
                                      Icons.verified_outlined,
                                      'Owner confirms your dates, usually the same day.',
                                    ),
                                    (
                                      Icons.payments_outlined,
                                      _rent
                                          ? 'After approval, pay the refundable deposit, rental fee, and 5% platform fee via PayMongo GCash to unlock pickup.'
                                          : 'After approval, pay the refundable security deposit via PayMongo GCash to unlock pickup.',
                                    ),
                                    (
                                      Icons.assignment_return_outlined,
                                      'Return by 11:59 PM on your last booked day.',
                                    ),
                                  ].indexed)
                                    Padding(
                                      padding: EdgeInsets.only(
                                        bottom: index < 3 ? HulamSpace.md : 0,
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            width: 32,
                                            height: 32,
                                            decoration: BoxDecoration(
                                              color: colors.primaryContainer,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    HulamRadius.sm,
                                                  ),
                                            ),
                                            child: Icon(
                                              icon,
                                              size: 18,
                                              color: colors.onPrimaryContainer,
                                            ),
                                          ),
                                          const SizedBox(width: HulamSpace.md),
                                          Expanded(
                                            child: Padding(
                                              padding: const EdgeInsets.only(
                                                top: 5,
                                              ),
                                              child: Text(
                                                text,
                                                style:
                                                    theme.textTheme.bodyMedium,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
        ),
        bottomNavigationBar: _sent
            ? null
            : ResidentBarSurface(
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      HulamSpace.lg,
                      HulamSpace.md,
                      HulamSpace.lg,
                      HulamSpace.md,
                    ),
                    child: HulamShake(
                      trigger: _shake,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AnimatedSize(
                            duration: HulamMotion.of(
                              context,
                              HulamMotion.medium,
                            ),
                            child: _error == null
                                ? const SizedBox(width: double.infinity)
                                : Padding(
                                    padding: const EdgeInsets.only(
                                      bottom: HulamSpace.sm,
                                    ),
                                    child: HulamErrorBanner(message: _error!),
                                  ),
                          ),
                          Row(
                            children: [
                              Icon(
                                Icons.calendar_today_outlined,
                                size: 15,
                                color: colors.onSurfaceVariant,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '${widget.days} ${widget.days == 1 ? 'day' : 'days'} · ${widget.dateLabel}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: HulamSpace.sm),
                              Text(
                                _total ?? 'Free',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: colors.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: HulamSpace.sm),
                          if (!widget.isVerified) ...[
                            Container(
                              padding: const EdgeInsets.all(HulamSpace.sm + 2),
                              decoration: BoxDecoration(
                                color: status.background[HulamTone.attention],
                                borderRadius: BorderRadius.circular(
                                  HulamRadius.sm,
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    Icons.verified_user_outlined,
                                    size: 16,
                                    color:
                                        status.foreground[HulamTone.attention],
                                  ),
                                  const SizedBox(width: HulamSpace.xs + 2),
                                  Expanded(
                                    child: Text(
                                      widget.hasIdDocument
                                          ? 'Your Barangay 10 ID is under admin review. Requests unlock once approved.'
                                          : 'Verify your Barangay 10 ID before requesting equipment.',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color:
                                                status.foreground[HulamTone
                                                    .attention],
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: HulamSpace.sm),
                            ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 50),
                              child: FilledButton.icon(
                                onPressed: widget.onVerifyId == null
                                    ? null
                                    : () {
                                        Navigator.pop(context, false);
                                        widget.onVerifyId!();
                                      },
                                icon: const Icon(Icons.verified_user_outlined),
                                label: Text(
                                  widget.onVerifyId == null
                                      ? 'Verification required'
                                      : (widget.hasIdDocument
                                            ? 'Update Barangay ID'
                                            : 'Upload Barangay ID'),
                                ),
                              ),
                            ),
                          ] else ...[
                            ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 50),
                              child: FilledButton(
                                onPressed: _sending || _openingReview
                                    ? null
                                    : _review,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_sending) ...[
                                      const SizedBox.square(
                                        dimension: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                        ),
                                      ),
                                      const SizedBox(width: HulamSpace.sm),
                                    ],
                                    Flexible(
                                      child: Text(
                                        _sending
                                            ? 'Sending…'
                                            : _rent
                                            ? (_total != null
                                                  ? 'Request · $_total'
                                                  : 'Request to rent')
                                            : 'Request to borrow',
                                        maxLines: 2,
                                        textAlign: TextAlign.center,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: HulamSpace.sm),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 1),
                                  child: Icon(
                                    Icons.shield_outlined,
                                    size: 14,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    _rent
                                        ? switch (widget
                                              .listing['deposit_amount']) {
                                            final num dep =>
                                              'No charge today · +₱${dep.toStringAsFixed(dep % 1 == 0 ? 0 : 2)} refundable deposit & 5% fee via PayMongo GCash after approval',
                                            _ => 'No charge today · Pay deposit & rental via PayMongo GCash after approval',
                                          }
                                        : 'Free to request · Owner confirms first · Refundable GCash deposit after approval',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _success(BuildContext context) => Center(
    key: const ValueKey('sent'),
    child: Padding(
      padding: const EdgeInsets.all(HulamSpace.xl),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const HulamSuccessCheck(size: 96),
            const SizedBox(height: HulamSpace.xl),
            Semantics(
              liveRegion: true,
              child: Text(
                'Request sent!',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            const SizedBox(height: HulamSpace.sm),
            Text(
              'We sent your request for $_name to the owner. You will see it '
              'in My requests while it waits for approval.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: HulamSpace.xl),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('View my requests'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The checkout-style summary shown before a request is sent.
class _ReviewSheet extends StatelessWidget {
  const _ReviewSheet({
    required this.name,
    required this.dateLabel,
    required this.days,
    required this.rent,
    required this.price,
    required this.total,
    this.depositAmount = 100,
  });

  final String name;
  final String dateLabel;
  final int days;
  final bool rent;
  final String? price;
  final String? total;
  final num depositAmount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final stackFields = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    Widget row(String label, String value, {bool strong = false}) {
      final valueStyle = strong
          ? theme.textTheme.titleMedium?.copyWith(
              color: colors.primary,
              fontWeight: FontWeight.w700,
            )
          : theme.textTheme.bodyLarge;
      final labelStyle = theme.textTheme.bodyMedium?.copyWith(
        color: colors.onSurfaceVariant,
      );
      if (stackFields) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: HulamSpace.xs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: labelStyle),
              const SizedBox(height: 2),
              Text(value, style: valueStyle),
            ],
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: HulamSpace.xs),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(label, style: labelStyle)),
            const SizedBox(width: HulamSpace.md),
            Flexible(
              child: Text(value, textAlign: TextAlign.end, style: valueStyle),
            ),
          ],
        ),
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          HulamSpace.xl,
          0,
          HulamSpace.xl,
          HulamSpace.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Review your request', style: theme.textTheme.titleLarge),
            const SizedBox(height: HulamSpace.md),
            Container(
              padding: const EdgeInsets.all(HulamSpace.md + 2),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(HulamRadius.md),
                border: Border.all(color: colors.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  row('Item', name),
                  row('Type', rent ? 'Rent' : 'Borrow'),
                  row(
                    'Dates:',
                    '$dateLabel ($days ${days == 1 ? 'day' : 'days'})',
                  ),
                  if (price case final price?) row('Rate', price),
                  row(
                    'Refundable deposit (GCash)',
                    '₱${depositAmount.toStringAsFixed(depositAmount % 1 == 0 ? 0 : 2)}',
                  ),
                  Divider(height: HulamSpace.lg, color: colors.outlineVariant),
                  row('Due today', '₱0 (pay after approval)'),
                  row(
                    rent ? 'Estimated rental' : 'Rental fee',
                    total ?? 'Free',
                    strong: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: HulamSpace.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.shield_outlined,
                  size: 16,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: HulamSpace.sm),
                Expanded(
                  child: Text(
                    rent
                        ? 'No charge today. After owner approval, pay the refundable deposit, rental fee, and 5% platform fee (min ₱10) via PayMongo GCash.'
                        : 'No rental fee. After owner approval, settle the refundable security deposit via PayMongo GCash to unlock pickup.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: HulamSpace.lg),
            LayoutBuilder(
              builder: (context, constraints) {
                final stackActions =
                    MediaQuery.textScalerOf(context).scale(1) >= 1.35 ||
                    constraints.maxWidth < 300;
                final cancelButton = OutlinedButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                );
                final sendButton = FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Send request'),
                );
                if (stackActions) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      sendButton,
                      const SizedBox(height: HulamSpace.sm),
                      cancelButton,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: cancelButton),
                    const SizedBox(width: HulamSpace.md),
                    Expanded(child: sendButton),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
