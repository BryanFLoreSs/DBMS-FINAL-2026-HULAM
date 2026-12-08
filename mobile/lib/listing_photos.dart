import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'resident_theme.dart';
import 'resident_ui.dart';
import 'hulam_skeleton.dart';

const int kMaxListingPhotoBytes = 5 * 1024 * 1024;
const int kTargetListingPhotoBytes = 250 * 1024;
const int kMaxCreateListingPhotos = 4;

/// A listing photo that has been resized and compressed into a compact JPEG
/// before uploading to Supabase Storage.
class CompressedListingPhoto {
  const CompressedListingPhoto({
    required this.bytes,
    required this.originalBytes,
    required this.contentType,
    required this.extension,
  });

  final Uint8List bytes;
  final int originalBytes;
  final String contentType;
  final String extension;

  String get formattedSize => formatPhotoBytes(bytes.length);
}

String formatPhotoBytes(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }
  return '${(bytes / 1024).round()} KB';
}

/// Resizes and compresses image bytes into a compact WebP (typically 70–180 KB,
/// falling back to JPEG if WebP encoding isn't available on the device) before
/// storing in Supabase Storage. Falls back gracefully in headless widget tests.
Future<CompressedListingPhoto> compressListingPhotoBytes(
  Uint8List rawBytes, {
  String fallbackExtension = 'jpg',
}) async {
  Uint8List processed = rawBytes;
  String contentType = 'image/webp';
  String extension = 'webp';

  Future<Uint8List?> runCompress(
    Uint8List input, {
    required int maxDim,
    required int quality,
    required CompressFormat format,
  }) async {
    final result = await FlutterImageCompress.compressWithList(
      input,
      minWidth: maxDim,
      minHeight: maxDim,
      quality: quality,
      format: format,
      keepExif: false,
    );
    return result.isNotEmpty ? result : null;
  }

  try {
    var activeFormat = CompressFormat.webp;
    Uint8List? firstPass;
    try {
      firstPass = await runCompress(
        rawBytes,
        maxDim: 1024,
        quality: 72,
        format: CompressFormat.webp,
      );
    } catch (_) {
      firstPass = null;
    }
    if (firstPass == null) {
      activeFormat = CompressFormat.jpeg;
      contentType = 'image/jpeg';
      extension = 'jpg';
      firstPass = await runCompress(
        rawBytes,
        maxDim: 1024,
        quality: 68,
        format: CompressFormat.jpeg,
      );
    }
    if (firstPass != null) {
      processed = firstPass;
    }
    if (processed.length > kTargetListingPhotoBytes) {
      final secondPass = await runCompress(
        processed,
        maxDim: 800,
        quality: activeFormat == CompressFormat.webp ? 58 : 52,
        format: activeFormat,
      );
      if (secondPass != null && secondPass.length < processed.length) {
        processed = secondPass;
      }
    }
  } on MissingPluginException {
    // Headless test environment without native image compression.
    extension = _normalizedExtension(fallbackExtension);
    contentType = _mimeForExtension(extension);
  } on UnsupportedError {
    extension = _normalizedExtension(fallbackExtension);
    contentType = _mimeForExtension(extension);
  }

  if (processed.length > kMaxListingPhotoBytes) {
    throw Exception('Photo exceeds 5 MB size limit even after compression.');
  }

  return CompressedListingPhoto(
    bytes: processed,
    originalBytes: rawBytes.length,
    contentType: contentType,
    extension: extension,
  );
}

String _normalizedExtension(String ext) {
  final lower = ext.toLowerCase();
  if (lower == 'png' || lower == 'webp' || lower == 'jpeg' || lower == 'jpg') {
    return lower == 'jpeg' ? 'jpg' : lower;
  }
  return 'jpg';
}

String _mimeForExtension(String ext) => switch (ext) {
  'png' => 'image/png',
  'webp' => 'image/webp',
  _ => 'image/jpeg',
};

/// Picks an image from [source] and compresses it into a compact JPEG ready for
/// Supabase Storage. Returns `null` if the user cancels the picker.
Future<CompressedListingPhoto?> pickAndCompressListingPhoto(
  ImageSource source,
) async {
  final photo = await ImagePicker().pickImage(
    source: source,
    maxWidth: 1400,
    maxHeight: 1400,
    imageQuality: 85,
  );
  if (photo == null) return null;
  final rawBytes = await photo.readAsBytes();
  final ext = photo.name.contains('.') ? photo.name.split('.').last : 'jpg';
  return compressListingPhotoBytes(rawBytes, fallbackExtension: ext);
}

/// Uploads a compressed listing photo to the `equipment-photos` bucket under
/// `<listingId>/<timestamp>.<ext>`.
Future<String> uploadListingPhoto(
  SupabaseClient client,
  int listingId,
  CompressedListingPhoto photo,
) async {
  final path =
      '$listingId/${DateTime.now().microsecondsSinceEpoch}.${photo.extension}';
  await client.storage
      .from('equipment-photos')
      .uploadBinary(
        path,
        photo.bytes,
        fileOptions: FileOptions(contentType: photo.contentType),
      );
  return path;
}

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

class _CoverUrlCacheEntry {
  const _CoverUrlCacheEntry(this.url, this.expiresAt);
  final String? url;
  final DateTime expiresAt;
}

/// Compact rounded equipment thumbnail with in-memory signed-URL caching and
/// a crisp sage-tinted tool icon placeholder when no photo is uploaded.
class HulamListingThumbnail extends StatefulWidget {
  const HulamListingThumbnail({
    super.key,
    required this.client,
    required this.listingId,
    this.size = 56,
  });

  final SupabaseClient client;
  final int? listingId;
  final double size;

  @override
  State<HulamListingThumbnail> createState() => _HulamListingThumbnailState();
}

class _HulamListingThumbnailState extends State<HulamListingThumbnail> {
  static final Map<int, _CoverUrlCacheEntry> _cache = {};
  String? _url;
  bool _resolved = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant HulamListingThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listingId != widget.listingId) {
      _url = null;
      _resolved = false;
      _resolve();
    }
  }

  Future<void> _resolve() async {
    final id = widget.listingId;
    if (id == null) return;
    final cached = _cache[id];
    if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
      if (mounted) {
        setState(() {
          _url = cached.url;
          _resolved = true;
        });
      }
      return;
    }
    final url = await loadListingCoverPhotoUrl(widget.client, id);
    _cache[id] = _CoverUrlCacheEntry(
      url,
      DateTime.now().add(const Duration(minutes: 45)),
    );
    if (mounted && widget.listingId == id) {
      setState(() {
        _url = url;
        _resolved = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = colors.brightness == Brightness.dark;
    final placeholderBg = isDark
        ? colors.surfaceContainerHigh
        : colors.primaryContainer.withValues(alpha: 0.45);

    Widget placeholder() => Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: placeholderBg,
        borderRadius: BorderRadius.circular(HulamRadius.md),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.handyman_outlined,
        size: widget.size * 0.44,
        color: colors.primary.withValues(alpha: 0.75),
      ),
    );

    if (_url case final url? when url.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(HulamRadius.md),
        child: Image.network(
          url,
          width: widget.size,
          height: widget.size,
          fit: BoxFit.cover,
          loadingBuilder: (context, child, progress) => progress == null
              ? child
              : SizedBox.square(
                  dimension: widget.size,
                  child: const HulamSkeletonImage(),
                ),
          errorBuilder: (_, _, _) => placeholder(),
        ),
      );
    }
    if (widget.listingId != null && !_resolved) {
      return SizedBox.square(
        dimension: widget.size,
        child: const HulamSkeletonImage(radius: HulamRadius.md),
      );
    }
    return placeholder();
  }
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
  bool _uploading = false;
  bool _removing = false;
  int _photoCount = 0;
  String? _error;

  bool get _busy => _uploading || _removing;

  Future<List<MapEntry<String, String>>> _load() async {
    final bucket = widget.client.storage.from('equipment-photos');
    final files = await bucket.list(path: '${widget.listingId}');
    final entries = await Future.wait(
      files.where((file) => file.id != null).map((file) async {
        final path = '${widget.listingId}/${file.name}';
        return MapEntry(path, await bucket.createSignedUrl(path, 3600));
      }),
    );
    _photoCount = entries.length;
    return entries;
  }

  Future<void> _chooseSourceAndUpload() async {
    if (_busy || _photoCount >= kMaxCreateListingPhotos) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              subtitle: const Text('Automatically resized & compressed'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              subtitle: const Text('Automatically resized & compressed'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    await _upload(source);
  }

  Future<void> _upload(ImageSource source) async {
    if (_busy || _photoCount >= kMaxCreateListingPhotos) return;
    setState(() {
      _uploading = true;
      _error = null;
    });
    const fallbackError =
        'Could not upload photo. Choose a JPG, PNG or WebP image and retry.';
    try {
      final compressed = await pickAndCompressListingPhoto(source);
      if (compressed == null) return;
      await uploadListingPhoto(widget.client, widget.listingId, compressed);
      if (mounted) setState(() => _photos = _load());
    } on FormatException catch (error) {
      if (mounted) {
        final msg = error.message.trim();
        setState(() => _error = msg.isNotEmpty ? msg : fallbackError);
      }
    } on StorageException catch (error) {
      if (mounted) {
        final msg = error.message.trim();
        setState(() => _error = msg.isNotEmpty ? msg : fallbackError);
      }
    } on Exception catch (error) {
      if (mounted) {
        final msg = error
            .toString()
            .replaceFirst(RegExp(r'^Exception:\s*'), '')
            .trim();
        setState(() => _error = msg.isNotEmpty ? msg : fallbackError);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = fallbackError);
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _remove(String path) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove photo?'),
        content: const Text(
          'This photo will be permanently deleted from your listing.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busy) return;
    setState(() {
      _removing = true;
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
      if (mounted) setState(() => _removing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return FutureBuilder<List<MapEntry<String, String>>>(
      future: _photos,
      builder: (context, snapshot) {
        final photos = snapshot.data;
        final photoCount = photos?.length ?? 0;
        final atLimit = photoCount >= kMaxCreateListingPhotos;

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
                      Wrap(
                        spacing: HulamSpace.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Listing photos',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (photos != null)
                            Text(
                              '($photoCount/$kMaxCreateListingPhotos)',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        atLimit
                            ? 'Maximum of $kMaxCreateListingPhotos photos reached. Remove one to add another.'
                            : 'Photos are automatically compressed for fast loading.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  );
                  final addButton = OutlinedButton.icon(
                    onPressed: _busy || atLimit ? null : _chooseSourceAndUpload,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(
                        horizontal: HulamSpace.md,
                        vertical: HulamSpace.sm,
                      ),
                    ),
                    icon: const Icon(
                      Icons.add_photo_alternate_outlined,
                      size: 18,
                    ),
                    label: Text(_uploading ? 'Compressing…' : 'Add photo'),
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
            if (snapshot.hasError)
              OutlinedButton.icon(
                onPressed: () => setState(() => _photos = _load()),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Could not load photos. Retry'),
              )
            else if (!snapshot.hasData)
              widget.editable
                  ? const SizedBox(
                      height: 112,
                      child: HulamSkeletonImage(radius: HulamRadius.md),
                    )
                  : const SizedBox.shrink()
            else if (photos!.isEmpty ||
                (!widget.editable && photos.length <= 1))
              if (!widget.editable)
                const SizedBox.shrink()
              else
                Container(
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
                        'Auto-compressed to compact WebP before upload',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                )
            else
              Wrap(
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
                              loadingBuilder: (context, child, progress) =>
                                  progress == null
                                  ? child
                                  : const SizedBox(
                                      width: 140,
                                      height: 112,
                                      child: HulamSkeletonImage(),
                                    ),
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
                            Semantics(
                              button: true,
                              enabled: !_busy,
                              label: 'Remove equipment photo ${index + 1}',
                              excludeSemantics: true,
                              child: TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _remove(photo.key),
                                style: TextButton.styleFrom(
                                  foregroundColor: colors.error,
                                  minimumSize: const Size(48, 48),
                                ),
                                child: const Text('Remove photo'),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }
}
