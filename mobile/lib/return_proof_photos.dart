import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'listing_photos.dart';
import 'resident_theme.dart';
import 'hulam_skeleton.dart';

const String kReturnProofsBucket = 'return-proofs';

/// Picks, compresses, and uploads an optional return proof photo to the
/// private `return-proofs` bucket under `<requestId>/<borrower|lender>_<ts>.<ext>`.
Future<String?> pickAndUploadReturnProofPhoto({
  required SupabaseClient client,
  required int requestId,
  required bool isOwner,
  required ImageSource source,
}) async {
  final compressed = await pickAndCompressListingPhoto(source);
  if (compressed == null) return null;

  final prefix = isOwner ? 'lender' : 'borrower';
  final objectPath =
      '$requestId/${prefix}_${DateTime.now().millisecondsSinceEpoch}.${compressed.extension}';
  await client.storage
      .from(kReturnProofsBucket)
      .uploadBinary(
        objectPath,
        compressed.bytes,
        fileOptions: FileOptions(
          contentType: compressed.contentType,
          upsert: false,
        ),
      );
  return objectPath;
}

/// Renders an optional signed-URL thumbnail for a borrower or lender return proof photo.
class ReturnProofPhotoCard extends StatefulWidget {
  const ReturnProofPhotoCard({
    super.key,
    required this.client,
    required this.objectPath,
    required this.label,
  });

  final SupabaseClient client;
  final String objectPath;
  final String label;

  @override
  State<ReturnProofPhotoCard> createState() => _ReturnProofPhotoCardState();
}

class _ReturnProofPhotoCardState extends State<ReturnProofPhotoCard> {
  late Future<String?> _signedUrlFuture = _resolveUrl();

  @override
  void didUpdateWidget(covariant ReturnProofPhotoCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.objectPath != widget.objectPath) {
      _signedUrlFuture = _resolveUrl();
    }
  }

  Future<String?> _resolveUrl() async {
    try {
      return await widget.client.storage
          .from(kReturnProofsBucket)
          .createSignedUrl(widget.objectPath, 3600);
    } catch (_) {
      return null;
    }
  }

  void _openPreview(String url) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                HulamSpace.md,
                HulamSpace.sm,
                HulamSpace.xs,
                HulamSpace.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.label,
                      style: Theme.of(dialogContext).textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: InteractiveViewer(
                child: Image.network(
                  url,
                  fit: BoxFit.contain,
                  loadingBuilder: (context, child, progress) => progress == null
                      ? child
                      : const SizedBox(
                          height: 280,
                          child: HulamSkeletonImage(),
                        ),
                  errorBuilder: (_, _, _) => const Padding(
                    padding: EdgeInsets.all(HulamSpace.xl),
                    child: Center(child: Text('Could not load proof photo.')),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return FutureBuilder<String?>(
      future: _signedUrlFuture,
      builder: (context, snapshot) {
        final url = snapshot.data;
        return InkWell(
          onTap: url == null ? null : () => _openPreview(url),
          borderRadius: BorderRadius.circular(HulamRadius.md),
          child: Container(
            padding: const EdgeInsets.all(HulamSpace.sm),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(HulamRadius.md),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(HulamRadius.sm),
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: snapshot.connectionState != ConnectionState.done
                        ? const HulamSkeletonImage()
                        : url != null
                        ? Image.network(
                            url,
                            fit: BoxFit.cover,
                            loadingBuilder: (context, child, progress) =>
                                progress == null
                                ? child
                                : const HulamSkeletonImage(),
                            errorBuilder: (_, _, _) => Icon(
                              Icons.photo_outlined,
                              color: colors.onSurfaceVariant,
                            ),
                          )
                        : Container(
                            color: colors.surfaceContainerHigh,
                            child: Icon(
                              Icons.photo_outlined,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: HulamSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.label,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        url != null
                            ? 'Tap to inspect proof photo'
                            : 'Proof photo attached',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (url != null)
                  Icon(
                    Icons.open_in_full_rounded,
                    size: 16,
                    color: colors.onSurfaceVariant,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
