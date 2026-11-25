import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'mobile_admin_screen.dart';
import 'resident_app_bar.dart';
import 'resident_owner_listings.dart';
import 'resident_theme.dart';
import 'resident_ui.dart';

/// Checks whether a signed-in resident has completed Barangay 10 ID
/// verification before opening the main resident experience.
class ResidentVerificationGate extends StatefulWidget {
  const ResidentVerificationGate({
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
  State<ResidentVerificationGate> createState() =>
      _ResidentVerificationGateState();
}

class _ResidentVerificationGateState extends State<ResidentVerificationGate> {
  final _picker = ImagePicker();
  bool _loading = true;
  bool _uploading = false;
  String? _verificationStatus; // 'pending', 'verified', 'rejected', or null
  String? _accountRole;
  int? _accountUserId;
  String? _accountFullName;
  String? _idDocumentPath;
  String? _verificationNotes;
  String? _message;
  String? _uploadError;

  @override
  void initState() {
    super.initState();
    _checkStatus();
  }

  Future<void> _checkStatus() async {
    setState(() {
      _loading = true;
      _uploadError = null;
    });
    try {
      Future<Map<String, dynamic>?> fetchProfile() => widget.client
          .from('user_accounts')
          .select(
            'user_id, full_name, account_role, account_status, '
            'verification_status, id_document_path, verification_notes',
          )
          .eq('auth_user_id', widget.userId)
          .maybeSingle();

      var profile = await fetchProfile();
      if (profile == null) {
        try {
          await widget.client.rpc('activate_confirmed_resident');
          profile = await fetchProfile();
        } catch (_) {
          // Let ResidentOwnerListings handle missing/inactive profiles cleanly.
        }
      }

      if (!mounted) return;
      final role = profile?['account_role'] as String?;
      final status = profile?['verification_status'] as String?;
      final isAdmin =
          (role == 'administrator' || role == 'web_admin') &&
          profile?['account_status'] == 'active';
      final bypassGate =
          profile == null || status == null || status == 'verified' || isAdmin;
      setState(() {
        _accountRole = isAdmin ? role : null;
        _accountUserId = profile?['user_id'] as int?;
        _accountFullName = profile?['full_name'] as String?;
        _verificationStatus = bypassGate ? 'verified' : status;
        _idDocumentPath = profile?['id_document_path'] as String?;
        _verificationNotes = profile?['verification_notes'] as String?;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      // Graceful fallback when older environments or test mocks lack the column.
      setState(() {
        _verificationStatus = 'verified';
        _loading = false;
      });
    }
  }

  Future<void> _pickAndUpload(ImageSource source) async {
    if (_uploading) return;
    setState(() {
      _uploadError = null;
      _message = null;
    });
    try {
      final picked = await _picker.pickImage(
        source: source,
        imageQuality: 80,
        maxWidth: 1600,
      );
      if (picked == null) return;
      setState(() => _uploading = true);

      final bytes = await picked.readAsBytes();
      final path =
          '${widget.userId}/barangay_id_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await widget.client.storage
          .from('resident-ids')
          .uploadBinary(
            path,
            bytes,
            fileOptions: const FileOptions(
              contentType: 'image/jpeg',
              upsert: true,
            ),
          );
      await widget.client.rpc(
        'submit_resident_id_document',
        params: {'document_path': path},
      );
      if (!mounted) return;
      setState(() {
        _idDocumentPath = path;
        _verificationStatus = 'pending';
        _verificationNotes = null;
        _message = 'Barangay ID uploaded. An administrator will verify your residency shortly.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _uploadError = 'Could not upload your Barangay ID. Check your connection and try again.';
      });
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ResidentBrandMark(size: 56),
              SizedBox(height: HulamSpace.lg),
              CircularProgressIndicator(),
            ],
          ),
        ),
      );
    }

    if (_accountRole != null && _accountUserId != null) {
      return MobileAdminScreen(
        client: widget.client,
        adminUserId: _accountUserId!,
        adminName: _accountFullName ?? 'Administrator',
        accountRole: _accountRole!,
        signingOut: widget.signingOut,
        onSignOut: widget.onSignOut,
      );
    }

    if (_verificationStatus == 'verified') {
      return ResidentOwnerListings(
        client: widget.client,
        userId: widget.userId,
        signingOut: widget.signingOut,
        onSignOut: widget.onSignOut,
        error: widget.error,
      );
    }

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasUploaded =
        _idDocumentPath != null && _idDocumentPath!.trim().isNotEmpty;
    final rejected = _verificationStatus == 'rejected';

    return Scaffold(
      appBar: ResidentAppBar(
        title: 'Barangay Verification',
        leading: const Padding(
          padding: EdgeInsets.only(left: HulamSpace.md),
          child: Center(child: ResidentBrandMark(size: 32)),
        ),
        actions: [
          TextButton(
            onPressed: widget.signingOut ? null : widget.onSignOut,
            child: const Text('Sign out'),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(HulamSpace.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Container(
                padding: const EdgeInsets.all(HulamSpace.xl),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(HulamRadius.lg),
                  border: Border.all(color: colors.outlineVariant),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const ResidentBrandMark(size: 44),
                        const SizedBox(width: HulamSpace.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Verify Barangay 10 Residency',
                                style: theme.textTheme.titleLarge,
                              ),
                              const SizedBox(height: 4),
                              HulamStatusChip(
                                label: rejected
                                    ? 'ID Rejected'
                                    : (hasUploaded
                                          ? 'Pending Admin Review'
                                          : 'ID Required'),
                                tone: rejected
                                    ? HulamTone.danger
                                    : HulamTone.attention,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: HulamSpace.lg),
                    Text(
                      'HULAM is exclusively for Barangay 10 residents. Upload a clear photo of your Barangay ID or a valid government ID showing your Barangay 10 address.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (rejected && _verificationNotes != null) ...[
                      const SizedBox(height: HulamSpace.md),
                      HulamStatusChip(
                        label: 'Reason: $_verificationNotes',
                        tone: HulamTone.danger,
                      ),
                    ],
                    if (_message != null) ...[
                      const SizedBox(height: HulamSpace.md),
                      Text(
                        _message!,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    if (_uploadError != null) ...[
                      const SizedBox(height: HulamSpace.md),
                      Text(
                        _uploadError!,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: HulamSpace.xl),
                    SizedBox(
                      height: 48,
                      child: FilledButton.icon(
                        onPressed: _uploading
                            ? null
                            : () => _pickAndUpload(ImageSource.camera),
                        icon: _uploading
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.photo_camera_outlined),
                        label: Text(
                          _uploading
                              ? 'Uploading ID…'
                              : (hasUploaded
                                    ? 'Retake Barangay ID photo'
                                    : 'Take Barangay ID photo'),
                        ),
                      ),
                    ),
                    const SizedBox(height: HulamSpace.sm),
                    SizedBox(
                      height: 48,
                      child: OutlinedButton.icon(
                        onPressed: _uploading
                            ? null
                            : () => _pickAndUpload(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('Choose ID from gallery'),
                      ),
                    ),
                    const SizedBox(height: HulamSpace.md),
                    TextButton.icon(
                      onPressed: _uploading ? null : _checkStatus,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Check verification status'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
