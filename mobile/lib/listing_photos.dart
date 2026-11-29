import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'resident_theme.dart';
import 'resident_ui.dart';

/// Returns a short-lived signed URL for the first uploaded listing photo,
/// or `null` if none are available or storage cannot be read.
Future<String?> loadListingCoverPhotoUrl(
  SupabaseClient client,
  int listingId,
) async {
  try {
    final bucket = client.storage.from('equipment-photos');
    final files = await bucket.list(path: '$listingId');
    for (final file in files) {
      if (file.id != null) {
        return await bucket.createSignedUrl('$listingId/${file.name}', 3600);
      }
    }
  } catch (_) {
    // Graceful fallback when no photos exist or a test mock omits storage.
  }
  return null;
}

class ListingPhotos extends StatefulWidget {
  const ListingPhotos({
    super.key,
    required this.client,
    required this.listingId,
    this.editable = false,
  });
  final SupabaseClient client;
  final int listingId;
  final bool editable;
  @override
  State<ListingPhotos> createState() => _ListingPhotosState();
}

class _ListingPhotosState extends State<ListingPhotos> {
  late Future<List<MapEntry<String, String>>> _photos = _load();
  bool _busy = false;
  String? _error;

  Future<List<MapEntry<String, String>>> _load() async {
    final bucket = widget.client.storage.from('equipment-photos');
    final files = await bucket.list(path: '${widget.listingId}');
    return Future.wait(
      files.where((file) => file.id != null).map((file) async {
        final path = '${widget.listingId}/${file.name}';
        return MapEntry(path, await bucket.createSignedUrl(path, 3600));
      }),
    );
  }

  Future<void> _upload() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final photo = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      if (photo == null) return;
      final bytes = await photo.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024) {
        throw Exception('Photo exceeds size limit');
      }
      final extension = photo.name.split('.').last.toLowerCase();
      final mime = {
        'jpg': 'image/jpeg',
        'jpeg': 'image/jpeg',
        'png': 'image/png',
        'webp': 'image/webp',
      }[extension];
      if (mime == null) throw Exception('Unsupported image');
      final path =
          '${widget.listingId}/${DateTime.now().microsecondsSinceEpoch}.$extension';
      await widget.client.storage
          .from('equipment-photos')
          .uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(contentType: mime),
          );
      if (mounted) setState(() => _photos = _load());
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not upload. Choose a JPG, PNG or WebP photo under 5 MB and retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(String path) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.client.storage.from('equipment-photos').remove([path]);
      if (mounted) setState(() => _photos = _load());
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not remove the photo. Retry.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.editable) ...[
          LayoutBuilder(
            builder: (context, constraints) {
              final stackHeader =
                  MediaQuery.textScalerOf(context).scale(1) >= 1.35 ||
                  constraints.maxWidth < 320;
              final heading = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Listing photos',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Clear photos help neighbors verify condition.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              );
              final addButton = OutlinedButton.icon(
                onPressed: _busy ? null : _upload,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(
                    horizontal: HulamSpace.md,
                    vertical: HulamSpace.sm,
                  ),
                ),
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                label: Text(_busy ? 'Updating…' : 'Add photo'),
              );
              if (stackHeader) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    heading,
                    const SizedBox(height: HulamSpace.sm),
                    addButton,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: heading),
                  const SizedBox(width: HulamSpace.sm),
                  addButton,
                ],
              );
            },
          ),
          const SizedBox(height: HulamSpace.md),
        ],
        if (_error case final error?) ...[
          HulamErrorBanner(message: error),
          const SizedBox(height: HulamSpace.md),
        ],
        FutureBuilder<List<MapEntry<String, String>>>(
          future: _photos,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return OutlinedButton.icon(
                onPressed: () => setState(() => _photos = _load()),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Could not load photos. Retry'),
              );
            }
            if (!snapshot.hasData) {
              return widget.editable
                  ? const LinearProgressIndicator()
                  : const SizedBox.shrink();
            }
            final photos = snapshot.requireData;
            if (photos.isEmpty) {
              if (!widget.editable) return const SizedBox.shrink();
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: HulamSpace.lg,
                  vertical: HulamSpace.lg,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(HulamRadius.md),
                  border: Border.all(color: colors.outlineVariant),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.photo_library_outlined,
                        size: 22,
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(height: HulamSpace.sm),
                    Text(
                      'No photos uploaded yet',
                      style: theme.textTheme.labelLarge,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'JPG, PNG, or WebP under 5 MB',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              );
            }
            return Wrap(
              spacing: HulamSpace.sm,
              runSpacing: HulamSpace.sm,
              children: [
                for (final (index, photo) in photos.indexed)
                  SizedBox(
                    width: 140,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(HulamRadius.md),
                          child: Image.network(
                            photo.value,
                            width: 140,
                            height: 112,
                            fit: BoxFit.cover,
                            semanticLabel: 'Equipment photo ${index + 1}',
                            errorBuilder: (_, error, stack) => Container(
                              width: 140,
                              height: 112,
                              color: colors.surfaceContainerHigh,
                              alignment: Alignment.center,
                              child: Text(
                                'Photo unavailable',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (widget.editable)
                          TextButton(
                            onPressed: _busy ? null : () => _remove(photo.key),
                            style: TextButton.styleFrom(
                              foregroundColor: colors.error,
                              minimumSize: const Size(48, 44),
                            ),
                            child: const Text('Remove photo'),
                          ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
