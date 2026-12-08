import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'listing_photos.dart';
import 'resident_theme.dart';
import 'hulam_skeleton.dart';

const String kProfileAvatarsBucket = 'profile-avatars';

enum BorrowerTrustTier { trusted, reliable, caution, newBorrower }

/// Structured borrower reliability summary derived from owner ratings and
/// completed returns.
class BorrowerTrustSummary {
  const BorrowerTrustSummary({
    required this.averageRating,
    required this.ratingCount,
    this.completedReturnsCount = 0,
  });

  final double? averageRating;
  final int ratingCount;
  final int completedReturnsCount;

  bool get hasRatings => averageRating != null && ratingCount > 0;

  BorrowerTrustTier get tier {
    if (!hasRatings) return BorrowerTrustTier.newBorrower;
    final avg = averageRating!;
    if (avg >= 4.5) return BorrowerTrustTier.trusted;
    if (avg >= 3.5) return BorrowerTrustTier.reliable;
    return BorrowerTrustTier.caution;
  }

  String get tierLabel => switch (tier) {
    BorrowerTrustTier.trusted => 'Trusted',
    BorrowerTrustTier.reliable => 'Reliable',
    BorrowerTrustTier.caution => 'Low rating',
    BorrowerTrustTier.newBorrower => 'New',
  };

  HulamTone get tone => switch (tier) {
    BorrowerTrustTier.trusted => HulamTone.success,
    BorrowerTrustTier.reliable => HulamTone.info,
    BorrowerTrustTier.caution =>
      (averageRating ?? 0) < 2.5 ? HulamTone.danger : HulamTone.attention,
    BorrowerTrustTier.newBorrower => HulamTone.neutral,
  };

  IconData get icon => switch (tier) {
    BorrowerTrustTier.trusted => Icons.verified_rounded,
    BorrowerTrustTier.reliable => Icons.thumb_up_alt_outlined,
    BorrowerTrustTier.caution => Icons.warning_amber_rounded,
    BorrowerTrustTier.newBorrower => Icons.fiber_new_rounded,
  };

  String get scoreText =>
      hasRatings ? averageRating!.toStringAsFixed(1) : 'New';

  String get fullLabel {
    if (!hasRatings) {
      return completedReturnsCount > 0
          ? 'New · $completedReturnsCount ${completedReturnsCount == 1 ? 'return' : 'returns'}'
          : 'New borrower';
    }
    return '${averageRating!.toStringAsFixed(1)} ($ratingCount) · $tierLabel';
  }

  String get compactLabel {
    if (!hasRatings) return 'New';
    return '${averageRating!.toStringAsFixed(1)} · $tierLabel';
  }
}

/// Visual rating + trust indicator pill for a borrower.
class BorrowerTrustBadge extends StatelessWidget {
  const BorrowerTrustBadge({
    super.key,
    required this.summary,
    this.compact = false,
    this.onDark = false,
  });

  final BorrowerTrustSummary summary;
  final bool compact;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = HulamStatusColors.of(context);
    final bg = onDark
        ? Colors.white.withValues(alpha: 0.14)
        : status.background[summary.tone]!;
    final fg = onDark ? Colors.white : status.foreground[summary.tone]!;
    final borderColor = onDark
        ? Colors.white.withValues(alpha: 0.28)
        : fg.withValues(alpha: 0.25);
    const starColor = Color(0xfff59e0b);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 9,
        vertical: compact ? 2.5 : 4,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(HulamRadius.pill),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            summary.hasRatings ? Icons.star_rounded : summary.icon,
            size: compact ? 13 : 14,
            color: summary.hasRatings ? starColor : fg,
          ),
          const SizedBox(width: 3),
          Flexible(
            child: Text(
              compact ? summary.compactLabel : summary.fullLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: fg,
                fontWeight: FontWeight.w700,
                fontSize: compact ? 11 : 11.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SignedUrlEntry {
  const _SignedUrlEntry(this.url, this.expiresAt);
  final String url;
  final DateTime expiresAt;
}

/// Small in-memory cache of signed URLs for resident profile avatars.
class ProfileAvatarUrlCache {
  ProfileAvatarUrlCache._();

  static final Map<String, _SignedUrlEntry> _entries = {};

  static String? peek(String? path) {
    if (path == null || path.isEmpty) return null;
    final entry = _entries[path];
    if (entry == null) return null;
    if (DateTime.now().isAfter(entry.expiresAt)) {
      _entries.remove(path);
      return null;
    }
    return entry.url;
  }

  static Future<String?> resolve(SupabaseClient client, String? path) async {
    if (path == null || path.trim().isEmpty) return null;
    final trimmed = path.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final cached = peek(trimmed);
    if (cached != null) return cached;
    try {
      final url = await client.storage
          .from(kProfileAvatarsBucket)
          .createSignedUrl(trimmed, 3600);
      _entries[trimmed] = _SignedUrlEntry(
        url,
        DateTime.now().add(const Duration(minutes: 50)),
      );
      return url;
    } catch (_) {
      return null;
    }
  }

  static void invalidate(String? path) {
    if (path == null) return;
    _entries.remove(path.trim());
  }
}

/// Uploads a compressed profile avatar for [userId] and persists `avatar_path`.
Future<String?> pickAndUploadProfileAvatar({
  required SupabaseClient client,
  required int userId,
  required ImageSource source,
  String? previousPath,
}) async {
  final picker = ImagePicker();
  final picked = await picker.pickImage(
    source: source,
    maxWidth: 1024,
    maxHeight: 1024,
  );
  if (picked == null) return null;

  final rawBytes = await picked.readAsBytes();
  final fallbackExt = picked.name.contains('.')
      ? picked.name.split('.').last
      : 'jpg';
  final compressed = await compressListingPhotoBytes(
    rawBytes,
    fallbackExtension: fallbackExt,
  );

  final fileName =
      'avatar_${DateTime.now().millisecondsSinceEpoch}.${compressed.extension}';
  final objectPath = '$userId/$fileName';

  await client.storage
      .from(kProfileAvatarsBucket)
      .uploadBinary(
        objectPath,
        compressed.bytes,
        fileOptions: FileOptions(
          contentType: compressed.contentType,
          upsert: true,
        ),
      );

  await client.rpc(
    'update_my_avatar_path',
    params: {'new_avatar_path': objectPath},
  );

  ProfileAvatarUrlCache.invalidate(previousPath);
  ProfileAvatarUrlCache.invalidate(objectPath);

  if (previousPath != null &&
      previousPath.trim().isNotEmpty &&
      previousPath.trim() != objectPath) {
    try {
      await client.storage.from(kProfileAvatarsBucket).remove([
        previousPath.trim(),
      ]);
    } catch (_) {
      // Non-fatal cleanup.
    }
  }

  return objectPath;
}

String residentInitials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return 'H';
  if (parts.length == 1) {
    return parts.first
        .substring(0, parts.first.length >= 2 ? 2 : 1)
        .toUpperCase();
  }
  return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
}

Color residentAvatarColor(String seed, Brightness brightness) {
  const lightPalette = [
    Color(0xff193e31), // HULAM forest
    Color(0xff0f7656), // emerald
    Color(0xff0d7490), // deep teal
    Color(0xff3b5e7a), // slate blue
    Color(0xffb45309), // warm amber
    Color(0xff9a4a24), // terracotta
  ];
  const darkPalette = [
    Color(0xff6ee7b7),
    Color(0xff34d399),
    Color(0xff38bdf8),
    Color(0xff93c5fd),
    Color(0xfffbbf24),
    Color(0xfff4a26b),
  ];
  var hash = 0;
  for (final code in seed.codeUnits) {
    hash = (hash * 31 + code) & 0x7fffffff;
  }
  final palette = brightness == Brightness.dark ? darkPalette : lightPalette;
  return palette[hash % palette.length];
}

/// Circular borrower/resident avatar showing their uploaded profile photo when
/// available, with a crisp initials fallback and optional status ring.
class BorrowerAvatar extends StatefulWidget {
  const BorrowerAvatar({
    super.key,
    required this.name,
    this.client,
    this.avatarPath,
    this.size = 36,
    this.borderColor,
    this.borderWidth = 1.5,
  });

  final String name;
  final SupabaseClient? client;
  final String? avatarPath;
  final double size;
  final Color? borderColor;
  final double borderWidth;

  @override
  State<BorrowerAvatar> createState() => _BorrowerAvatarState();
}

class _BorrowerAvatarState extends State<BorrowerAvatar> {
  String? _resolvedUrl;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant BorrowerAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.avatarPath != widget.avatarPath ||
        oldWidget.client != widget.client) {
      _resolve();
    }
  }

  Future<void> _resolve() async {
    final path = widget.avatarPath?.trim();
    if (path == null || path.isEmpty) {
      if (_resolvedUrl != null && mounted) {
        setState(() => _resolvedUrl = null);
      }
      return;
    }
    final cached = ProfileAvatarUrlCache.peek(path);
    if (cached != null) {
      if (_resolvedUrl != cached && mounted) {
        setState(() => _resolvedUrl = cached);
      }
      return;
    }
    final client = widget.client;
    if (client == null) return;
    final url = await ProfileAvatarUrlCache.resolve(client, path);
    if (!mounted) return;
    if (widget.avatarPath?.trim() == path) {
      setState(() => _resolvedUrl = url);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = residentAvatarColor(widget.name, theme.brightness);
    final initials = residentInitials(widget.name);
    final ringColor = widget.borderColor ?? accent.withValues(alpha: 0.45);

    Widget fallback() => Container(
      width: widget.size,
      height: widget.size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: accent.withValues(alpha: 0.18),
      ),
      child: Text(
        initials,
        style: theme.textTheme.labelMedium?.copyWith(
          color: accent,
          fontWeight: FontWeight.w800,
          fontSize: widget.size * 0.36,
          letterSpacing: 0.2,
        ),
      ),
    );

    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: ringColor, width: widget.borderWidth),
      ),
      child: ClipOval(
        child: _resolvedUrl != null
            ? Image.network(
                _resolvedUrl!,
                width: widget.size,
                height: widget.size,
                fit: BoxFit.cover,
                loadingBuilder: (context, child, progress) =>
                    progress == null ? child : const HulamSkeletonImage(),
                errorBuilder: (_, _, _) => fallback(),
              )
            : fallback(),
      ),
    );
  }
}
