import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'mobile_admin_screen.dart';
import 'resident_app_bar.dart';
import 'resident_owner_listings.dart';
import 'resident_theme.dart';
import 'resident_ui.dart';

/// Routes admins to [MobileAdminScreen] and residents straight into
/// [ResidentOwnerListings] without blocking sign-in on ID upload.
/// If a resident has not uploaded or verified their Barangay 10 ID yet,
/// their dashboard shows a "Not verified" status with an optional upload flow.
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
  bool _loading = true;
  String? _loadError;
  String _verificationStatus = 'verified';
  String? _accountRole;
  int? _accountUserId;
  String? _accountFullName;
  String? _idDocumentPath;
  String? _verificationNotes;

  @override
  void initState() {
    super.initState();
    _checkStatus();
  }

  Future<void> _checkStatus() async {
    if (mounted && (!_loading || _loadError != null)) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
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
      setState(() {
        _accountRole = isAdmin ? role : null;
        _accountUserId = profile?['user_id'] as int?;
        _accountFullName = profile?['full_name'] as String?;
        _verificationStatus = (profile == null || status == null || isAdmin)
            ? 'verified'
            : status;
        _idDocumentPath = profile?['id_document_path'] as String?;
        _verificationNotes = profile?['verification_notes'] as String?;
        _loadError = null;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Could not load your account details. Check your connection and try again.';
        _loading = false;
      });
    }
  }

  Future<void> _openVerificationScreen() async {
    final updated = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => BarangayIdUploadScreen(
          client: widget.client,
          userId: widget.userId,
          verificationStatus: _verificationStatus,
          hasIdDocument:
              _idDocumentPath != null && _idDocumentPath!.trim().isNotEmpty,
          verificationNotes: _verificationNotes,
        ),
      ),
    );
    if (mounted && updated == true) {
      await _checkStatus();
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

    if (_loadError case final loadError?) {
      return Scaffold(
        appBar: ResidentAppBar(
          title: 'HULAM',
          actions: [
            TextButton(
              onPressed: widget.signingOut ? null : widget.onSignOut,
              child: Text(widget.signingOut ? 'Signing out…' : 'Sign out'),
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              child: HulamStateMessage(
                icon: Icons.cloud_off_outlined,
                title: 'Connection needed',
                message: loadError,
                actionLabel: 'Retry',
                onAction: _checkStatus,
                tone: HulamTone.danger,
              ),
            ),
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

    final hasIdDocument =
        _idDocumentPath != null && _idDocumentPath!.trim().isNotEmpty;

    return ResidentOwnerListings(
      client: widget.client,
      userId: widget.userId,
      signingOut: widget.signingOut,
      onSignOut: widget.onSignOut,
      error: widget.error,
      verificationStatus: _verificationStatus,
      hasIdDocument: hasIdDocument,
      verificationNotes: _verificationNotes,
      onOpenVerification: _openVerificationScreen,
      onRefreshVerification: _checkStatus,
    );
  }
}

/// Optional on-demand screen where a signed-in resident can upload or update
/// their Barangay 10 ID photo to become verified.
class BarangayIdUploadScreen extends StatefulWidget {
  const BarangayIdUploadScreen({
    super.key,
    required this.client,
    required this.userId,
    required this.verificationStatus,
    required this.hasIdDocument,
    this.verificationNotes,
    this.onPickImage,
  });

  final SupabaseClient client;
  final String userId;
  final String verificationStatus;
  final bool hasIdDocument;
  final String? verificationNotes;
  final Future<XFile?> Function(ImageSource source)? onPickImage;

  @override
  State<BarangayIdUploadScreen> createState() => _BarangayIdUploadScreenState();
}

class _BarangayIdUploadScreenState extends State<BarangayIdUploadScreen> {
  final _picker = ImagePicker();
  bool _uploading = false;
  late bool _hasUploaded = widget.hasIdDocument;
  String? _message;
  String? _uploadError;

  Future<void> _pickAndUpload(ImageSource source) async {
    if (_uploading) return;
    setState(() {
      _uploadError = null;
      _message = null;
    });
    try {
      final picked = await (widget.onPickImage != null
          ? widget.onPickImage!(source)
          : _picker.pickImage(
              source: source,
              imageQuality: 80,
              maxWidth: 1600,
              maxHeight: 1600,
            ));
      if (picked == null) return;
      setState(() => _uploading = true);

      final bytes = await picked.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024) {
        if (!mounted) return;
        setState(() {
          _uploadError = 'Choose a Barangay ID photo smaller than 5 MB.';
        });
        return;
      }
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
        _hasUploaded = true;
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final rejected = widget.verificationStatus == 'rejected';
    final rejectionReason = widget.verificationNotes?.trim();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_uploading) {
          Navigator.pop(context, _hasUploaded != widget.hasIdDocument);
        }
      },
      child: Scaffold(
        appBar: ResidentAppBar(
          title: 'Barangay Verification',
          leading: IconButton(
            icon: const BackButtonIcon(),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: _uploading
                ? null
                : () => Navigator.pop(
                    context,
                    _hasUploaded != widget.hasIdDocument,
                  ),
          ),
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
                                      ? 'Not verified · Rejected'
                                      : (_hasUploaded
                                            ? 'Not verified · Pending review'
                                            : 'Not verified'),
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
                        'Upload a clear photo of your Barangay 10 ID or a valid government ID showing your Barangay 10 address to unlock borrowing and listing equipment.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      if (rejected &&
                          rejectionReason != null &&
                          rejectionReason.isNotEmpty) ...[
                        const SizedBox(height: HulamSpace.md),
                        HulamStatusBanner(
                          message: 'Reason: $rejectionReason',
                          tone: HulamTone.danger,
                        ),
                      ],
                      if (_message != null) ...[
                        const SizedBox(height: HulamSpace.md),
                        HulamStatusBanner(
                          message: _message!,
                          tone: HulamTone.success,
                        ),
                      ],
                      if (_uploadError != null) ...[
                        const SizedBox(height: HulamSpace.md),
                        HulamStatusBanner(
                          message: _uploadError!,
                          tone: HulamTone.danger,
                        ),
                      ],
                      const SizedBox(height: HulamSpace.xl),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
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
                                : (_hasUploaded
                                      ? 'Retake Barangay ID photo'
                                      : 'Take Barangay ID photo'),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                      const SizedBox(height: HulamSpace.sm),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: OutlinedButton.icon(
                          onPressed: _uploading
                              ? null
                              : () => _pickAndUpload(ImageSource.gallery),
                          icon: const Icon(Icons.photo_library_outlined),
                          label: const Text(
                            'Choose ID from gallery',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
