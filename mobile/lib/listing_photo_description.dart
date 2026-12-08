import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'listing_photos.dart';

/// Thrown when a photo description cannot be drafted. [message] is safe to
/// show to the resident.
class ListingPhotoDescriptionException implements Exception {
  const ListingPhotoDescriptionException(this.message);

  final String message;

  @override
  String toString() => message;
}

const _fallbackMessage =
    'Could not describe that photo. Please type a description.';

/// Asks the `describe-listing-photo` Edge Function to draft a listing
/// description from [photo]. The NVIDIA key stays on the server.
Future<String> describeListingPhoto(
  SupabaseClient client,
  CompressedListingPhoto photo,
) async {
  final jpeg = await _smallJpeg(photo.bytes);
  try {
    final response = await client.functions.invoke(
      'describe-listing-photo',
      body: {'image_base64': base64Encode(jpeg), 'content_type': 'image/jpeg'},
    );
    final data = response.data;
    final description = data is Map ? data['description'] as String? : null;
    if (description == null || description.trim().isEmpty) {
      throw const ListingPhotoDescriptionException(_fallbackMessage);
    }
    return description.trim();
  } on FunctionException catch (error) {
    final details = error.details;
    final message = details is Map ? details['error']?.toString() : null;
    throw ListingPhotoDescriptionException(message ?? _fallbackMessage);
  } on ListingPhotoDescriptionException {
    rethrow;
  } catch (_) {
    throw const ListingPhotoDescriptionException(_fallbackMessage);
  }
}

/// Vision models reliably accept JPEG (not always WebP), and a 768px image is
/// plenty to describe an item while keeping the request small.
Future<Uint8List> _smallJpeg(Uint8List bytes) async {
  try {
    final result = await FlutterImageCompress.compressWithList(
      bytes,
      minWidth: 768,
      minHeight: 768,
      quality: 75,
      format: CompressFormat.jpeg,
      keepExif: false,
    );
    if (result.isNotEmpty) return result;
  } catch (_) {
    // Fall through; the server rejects formats it cannot use.
  }
  throw const ListingPhotoDescriptionException(_fallbackMessage);
}
