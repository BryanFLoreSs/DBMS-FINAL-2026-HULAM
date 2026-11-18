import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (widget.editable)
        TextButton(
          onPressed: _busy ? null : _upload,
          child: Text(_busy ? 'Updating photos…' : 'Add photo'),
        ),
      if (_error != null) Text(_error!),
      FutureBuilder<List<MapEntry<String, String>>>(
        future: _photos,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return TextButton(
              onPressed: () => setState(() => _photos = _load()),
              child: const Text('Could not load photos. Retry'),
            );
          }
          if (!snapshot.hasData) return const LinearProgressIndicator();
          return Wrap(
            spacing: 8,
            children: [
              for (final photo in snapshot.requireData)
                SizedBox(
                  width: 140,
                  child: Column(
                    children: [
                      Image.network(
                        photo.value,
                        width: 140,
                        height: 120,
                        fit: BoxFit.cover,
                        errorBuilder: (_, error, stack) =>
                            const Text('Photo unavailable'),
                      ),
                      if (widget.editable)
                        TextButton(
                          onPressed: _busy ? null : () => _remove(photo.key),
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
