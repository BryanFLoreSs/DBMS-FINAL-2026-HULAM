import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'hulam_push.dart';
import 'legal/legal_content.dart';
import 'legal/legal_document_screen.dart';
import 'resident_app_bar.dart';
import 'resident_theme.dart';
import 'resident_ui.dart';
import 'resident_verification.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    required this.auth,
    required this.session,
    required this.sessionError,
    this.listingsClient,
    this.onResetPassword,
    this.pickIdImage,
  });

  final GoTrueClient? auth;
  final Session? session;
  final bool sessionError;
  final SupabaseClient? listingsClient;
  final Future<void> Function(String email)? onResetPassword;
  final Future<XFile?> Function(ImageSource source)? pickIdImage;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _fullName = TextEditingController();
  bool _acceptedLegal = false;
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  final _otpCode = TextEditingController();
  final _idPicker = ImagePicker();
  bool _busy = false;
  bool _pickingId = false;
  bool _hidePassword = true;
  bool _hideConfirmPassword = true;
  bool _creatingAccount = false;
  int _signUpStep = 0;
  Uint8List? _selectedIdBytes;
  String? _selectedIdName;
  bool _resettingPassword = false;
  int _resetStep = 0;
  bool _holdingForRecovery = false;
  bool _attemptedResetPasswordSubmit = false;
  bool _otpMode = false;
  bool _otpSent = false;
  Timer? _otpCooldownTimer;
  int _otpCooldownSeconds = 0;
  Timer? _emailCheckTimer;
  bool _checkingEmail = false;
  String? _checkedEmail;
  bool? _checkedEmailAvailable;
  String? _error;
  String? _notice;

  static const _oauthRedirectUrl = 'io.supabase.hulam://login-callback/';
  static const int _otpCooldownDurationSeconds = 60;
  static const int _maxLowMbIdBytes = 2 * 1024 * 1024;

  /// Active step of the sign-in progress bar, or null when idle.
  int? _step;
  bool _failed = false;
  int _shake = 0;
  bool _attemptedSignUpSubmit = false;

  /// Briefly keeps the success check on screen after signing in.
  bool _celebrate = false;

  List<HulamStep> get _steps => _resettingPassword
      ? switch (_resetStep) {
          1 => const [
            HulamStep('Checking your code', Icons.pin_outlined),
            HulamStep('Verifying reset code', Icons.mark_email_read_outlined),
          ],
          2 => const [
            HulamStep('Checking your password', Icons.lock_outline),
            HulamStep('Updating your password', Icons.lock_reset_outlined),
          ],
          _ => const [
            HulamStep('Checking your email', Icons.alternate_email),
            HulamStep('Sending the reset code', Icons.outgoing_mail),
          ],
        }
      : _otpMode && !_otpSent
      ? const [
          HulamStep('Checking your email', Icons.alternate_email),
          HulamStep('Sending one-time code', Icons.outgoing_mail),
        ]
      : _otpMode
      ? const [
          HulamStep('Checking your code', Icons.pin_outlined),
          HulamStep('Verifying one-time code', Icons.mark_email_read_outlined),
        ]
      : _creatingAccount
      ? const [
          HulamStep('Checking your details', Icons.fact_check_outlined),
          HulamStep('Creating your account', Icons.person_add_alt),
          HulamStep('Sending a confirmation email', Icons.outgoing_mail),
        ]
      : const [
          HulamStep('Checking your details', Icons.fact_check_outlined),
          HulamStep('Signing in securely', Icons.lock_outline),
          HulamStep('Opening your account', Icons.storefront_outlined),
        ];

  void _startOtpCooldown([int seconds = _otpCooldownDurationSeconds]) {
    _otpCooldownTimer?.cancel();
    _otpCooldownSeconds = seconds;
    _otpCooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_otpCooldownSeconds <= 1) {
        timer.cancel();
        setState(() => _otpCooldownSeconds = 0);
      } else {
        setState(() => _otpCooldownSeconds--);
      }
    });
  }

  void _clearOtpCooldown() {
    _otpCooldownTimer?.cancel();
    _otpCooldownTimer = null;
    _otpCooldownSeconds = 0;
  }

  @override
  void didUpdateWidget(covariant AuthScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasSignedIn =
        oldWidget.session != null && !oldWidget.session!.isExpired;
    final isSignedIn = widget.session != null && !widget.session!.isExpired;
    if (wasSignedIn && !isSignedIn) {
      _email.clear();
      _password.clear();
      _confirmPassword.clear();
      _otpCode.clear();
      _fullName.clear();
      _error = null;
      _notice = null;
      _failed = false;
    }
  }

  @override
  void dispose() {
    _clearOtpCooldown();
    _emailCheckTimer?.cancel();
    _fullName.dispose();
    _email.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    _otpCode.dispose();
    super.dispose();
  }

  void _resetEmailAvailability() {
    _emailCheckTimer?.cancel();
    _checkingEmail = false;
    _checkedEmail = null;
    _checkedEmailAvailable = null;
  }

  void _scheduleEmailAvailabilityCheck(String raw) {
    if (!_creatingAccount || _signUpStep != 0) return;
    final email = raw.trim().toLowerCase();
    _emailCheckTimer?.cancel();
    if (!_emailLooksValid(email)) {
      if (_checkingEmail || _checkedEmail != null) {
        setState(_resetEmailAvailability);
      }
      return;
    }
    if (_checkedEmail == email && _checkedEmailAvailable != null) {
      return;
    }
    final client = widget.listingsClient;
    if (client == null) return;
    setState(() {
      _checkingEmail = true;
      _checkedEmail = email;
      _checkedEmailAvailable = null;
    });
    _emailCheckTimer = Timer(const Duration(milliseconds: 500), () async {
      try {
        final result = await client.rpc(
          'is_signup_email_available',
          params: {'target_email': email},
        );
        if (!mounted || _email.text.trim().toLowerCase() != email) return;
        setState(() {
          _checkingEmail = false;
          _checkedEmail = email;
          _checkedEmailAvailable = result == true;
        });
      } catch (_) {
        if (!mounted || _email.text.trim().toLowerCase() != email) return;
        setState(() {
          _checkingEmail = false;
          _checkedEmailAvailable = null;
        });
      }
    });
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(0)} KB';
    return '${(kb / 1024).toStringAsFixed(2)} MB';
  }

  Future<void> _pickSignUpId(ImageSource source) async {
    if (_busy || _pickingId) return;
    setState(() {
      _pickingId = true;
      _error = null;
      _notice = null;
      _failed = false;
    });
    try {
      final pick =
          widget.pickIdImage ??
          (src) => _idPicker.pickImage(
            source: src,
            imageQuality: 50,
            maxWidth: 1024,
            maxHeight: 1024,
          );
      final picked = await pick(source);
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      if (bytes.length > _maxLowMbIdBytes) {
        setState(() {
          _error =
              'Photo is too large (${_formatBytes(bytes.length)}). Please retake a smaller photo under 2 MB.';
        });
        return;
      }
      setState(() {
        _selectedIdBytes = bytes;
        _selectedIdName = picked.name;
        _notice =
            'ID photo ready (${_formatBytes(bytes.length)} · low-MB JPEG). Tap Finish & upload to continue.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not open the camera or read the photo. Try again.';
      });
    } finally {
      if (mounted) setState(() => _pickingId = false);
    }
  }

  void _finishSignUpFlow({String? notice}) {
    _clearOtpCooldown();
    _fullName.clear();
    _password.clear();
    _confirmPassword.clear();
    _otpCode.clear();
    setState(() {
      _creatingAccount = false;
      _signUpStep = 0;
      _attemptedSignUpSubmit = false;
      _selectedIdBytes = null;
      _selectedIdName = null;
      _step = null;
      _failed = false;
      _error = null;
      _notice = notice;
    });
  }

  void _previousSignUpStep() {
    if (_busy || !_creatingAccount || _signUpStep == 0) return;
    setState(() {
      if (_signUpStep == 1) {
        _signUpStep = 0;
        _otpCode.clear();
      } else if (_signUpStep == 2) {
        _signUpStep = 1;
      }
      _step = null;
      _failed = false;
      _error = null;
      _notice = null;
    });
  }

  Future<void> _signInWithProvider(OAuthProvider provider) async {
    final auth = widget.auth;
    if (_busy || auth == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await auth.signInWithOAuth(provider, redirectTo: _oauthRedirectUrl);
    } on AuthException {
      if (!mounted) return;
      setState(() {
        _error =
            'Could not start ${provider == OAuthProvider.google ? 'Google' : 'Facebook'} sign-in. Make sure the provider is enabled in Supabase.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Check your connection and try again.';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static bool _isRateLimitError(AuthException error) {
    final code = (error.code ?? '').toLowerCase();
    final msg = error.message.toLowerCase();
    return code == 'over_email_send_rate_limit' ||
        code == 'over_request_rate_limit' ||
        code == 'too_many_requests' ||
        error.statusCode == '429' ||
        msg.contains('rate limit') ||
        msg.contains('for security purposes');
  }

  String _formatAuthError(
    AuthException error, {
    required bool signingIn,
    required bool signingUp,
    bool resending = false,
  }) {
    final code = error.code?.trim();
    final status = error.statusCode?.trim();
    final tag = (code != null && code.isNotEmpty)
        ? code
        : (status != null && status.isNotEmpty)
        ? 'HTTP $status'
        : null;
    String withTag(String message) => tag == null ? message : '$message ($tag)';

    if (_isRateLimitError(error)) {
      final secondsMatch = RegExp(
        r'after\s+(\d+)\s+seconds?',
        caseSensitive: false,
      ).firstMatch(error.message);
      final waitLabel = secondsMatch != null
          ? '${secondsMatch.group(1)} seconds'
          : '1 minute';
      return withTag(
        'You are sending requests too quickly. Please wait $waitLabel before trying again.',
      );
    }

    switch (code) {
      case 'invalid_credentials':
        return 'The email or password is incorrect.';
      case 'email_not_confirmed':
        return withTag('Confirm your email before signing in.');
      case 'signup_disabled':
        return withTag('Account creation is unavailable right now.');
      case 'weak_password':
        return withTag('Choose a stronger password and try again.');
      case 'otp_expired':
      case 'invalid_otp':
        return withTag(
          'That OTP code is invalid or expired. Request a new code and try again.',
        );
      case 'otp_disabled':
        return withTag('Email OTP sign-in is disabled on the server.');
      case 'hook_timeout':
      case 'hook_payload_invalid_content_type':
      case 'hook_payload_over_size_limit':
        return withTag(
          'The email delivery service did not respond in time. Please try again.',
        );
    }

    final detail = error.message.trim();
    if (detail.isNotEmpty) {
      final clean = detail.endsWith('.') ? detail : '$detail.';
      return withTag(clean);
    }
    if (resending) {
      return withTag(
        'Could not resend the OTP code. Wait a moment and try again.',
      );
    }
    if (_resettingPassword) {
      if (_resetStep == 1) {
        return withTag(
          'That verification code is invalid or expired. Check your email or resend a new code.',
        );
      }
      if (_resetStep == 2) {
        return withTag('Could not update your password. Try again.');
      }
      return withTag('Could not send a reset code. Try again.');
    }
    if (signingUp) {
      return withTag('Could not create your account. Try again.');
    }
    return withTag(
      signingIn ? 'Sign-in failed. Try again.' : 'Sign-out failed. Try again.',
    );
  }

  Future<void> _resendOtp() async {
    final auth = widget.auth;
    if (_busy || auth == null || _otpCooldownSeconds > 0) return;
    final email = _email.text.trim();
    if (!_emailLooksValid(email)) {
      setState(() {
        _error = 'Enter a full email address, like name@example.com.';
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
      _failed = false;
    });
    try {
      if (_creatingAccount && _signUpStep == 1) {
        await auth.resend(type: OtpType.signup, email: email);
      } else if (_resettingPassword && _resetStep == 1) {
        if (widget.onResetPassword != null) {
          await widget.onResetPassword!(email);
        } else {
          await auth.resetPasswordForEmail(email);
        }
      } else {
        await auth.signInWithOtp(email: email);
      }
      if (!mounted) return;
      setState(() {
        _startOtpCooldown();
        _notice = _resettingPassword
            ? 'We sent a new verification code to $email. Enter it below to reset your password.'
            : 'We sent a new 6-digit OTP code to $email via Resend. Enter it below to continue.';
      });
    } on AuthException catch (error) {
      TextInput.finishAutofillContext(shouldSave: false);
      if (!mounted) return;
      final isRateLimited = _isRateLimitError(error);
      setState(() {
        _failed = true;
        _shake++;
        if (isRateLimited) {
          _startOtpCooldown();
        }
        _error = _formatAuthError(
          error,
          signingIn: true,
          signingUp: false,
          resending: true,
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _shake++;
        _error = 'Check your connection and try again.';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    final auth = widget.auth;
    if (_busy || _pickingId || auth == null) return;
    FocusScope.of(context).unfocus();
    final signingIn = widget.session == null || widget.session!.isExpired;
    final inSignUpWizard = _creatingAccount && (signingIn || _signUpStep == 2);
    final inResetWizard = _resettingPassword && (signingIn || _resetStep == 2);
    final signingUp = inSignUpWizard;
    final needsFormValidation =
        (signingIn && !_creatingAccount) ||
        (inSignUpWizard && _signUpStep != 2) ||
        inResetWizard;
    if (needsFormValidation && !(_form.currentState?.validate() ?? false)) {
      setState(() {
        _shake++;
        _step = null;
        if (inSignUpWizard && _signUpStep == 0) {
          _attemptedSignUpSubmit = true;
        }
        if (inResetWizard && _resetStep == 2) {
          _attemptedResetPasswordSubmit = true;
        }
      });
      return;
    }
    if (inSignUpWizard &&
        _signUpStep == 0 &&
        _checkedEmail == _email.text.trim().toLowerCase() &&
        _checkedEmailAvailable == false) {
      setState(() {
        _shake++;
        _step = null;
        _failed = true;
        _error = 'This email is already registered. Go back to sign in with your password or Email OTP instead. (user_already_exists)';
      });
      return;
    }
    if (inSignUpWizard && _signUpStep == 2 && _selectedIdBytes == null) {
      setState(() {
        _shake++;
        _error =
            'Take a photo or choose a valid ID image, or tap Skip for now.';
      });
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
      _failed = false;
      // Local checks passed, so the bar starts on the network step.
      _step = (signingIn || inSignUpWizard || inResetWizard) ? 1 : null;
    });

    try {
      if (inResetWizard) {
        final email = _email.text.trim();
        if (_resetStep == 0) {
          if (widget.onResetPassword != null) {
            await widget.onResetPassword!(email);
          } else {
            await auth.resetPasswordForEmail(email);
          }
          if (!mounted) return;
          _otpCode.clear();
          setState(() {
            _step = null;
            _resetStep = 1;
            _startOtpCooldown();
            _notice =
                'We sent a verification code to $email. Enter it below to reset your password.';
          });
        } else if (_resetStep == 1) {
          // Hold on AuthScreen when verifyOTP creates a recovery session
          // without flashing step 2 before OTP verification succeeds.
          setState(() => _holdingForRecovery = true);
          try {
            await auth.verifyOTP(
              email: email,
              token: _otpCode.text.trim(),
              type: OtpType.recovery,
            );
          } catch (_) {
            if (mounted) setState(() => _holdingForRecovery = false);
            rethrow;
          }
          if (!mounted) return;
          _clearOtpCooldown();
          _otpCode.clear();
          _password.clear();
          _confirmPassword.clear();
          setState(() {
            _holdingForRecovery = false;
            _resetStep = 2;
            _step = null;
            _attemptedResetPasswordSubmit = false;
            _notice = 'Code verified. Choose a strong new password below.';
          });
        } else {
          await auth.updateUser(UserAttributes(password: _password.text));
          await auth.signOut(scope: SignOutScope.local);
          if (!mounted) return;
          _password.clear();
          _confirmPassword.clear();
          _otpCode.clear();
          _form.currentState?.reset();
          setState(() {
            _resettingPassword = false;
            _resetStep = 0;
            _holdingForRecovery = false;
            _attemptedResetPasswordSubmit = false;
            _step = null;
            _failed = false;
            _notice = 'Password updated. Sign in with your new password.';
          });
        }
      } else if (signingIn && _otpMode) {
        final email = _email.text.trim();
        if (!_otpSent) {
          await auth.signInWithOtp(email: email);
          if (!mounted) return;
          setState(() {
            _step = null;
            _otpSent = true;
            _startOtpCooldown();
            _notice =
                'We sent a 6-digit OTP code to $email via Resend. Enter it below to sign in.';
          });
        } else {
          await auth.verifyOTP(
            email: email,
            token: _otpCode.text.trim(),
            type: OtpType.email,
          );
          if (!mounted) return;
          _clearOtpCooldown();
          _otpCode.clear();
          setState(() {
            _step = _steps.length;
            _celebrate = true;
          });
          await Future<void>.delayed(
            HulamMotion.of(context, const Duration(milliseconds: 900)),
          );
          if (mounted) setState(() => _celebrate = false);
        }
      } else if (inSignUpWizard) {
        final email = _email.text.trim();
        if (_signUpStep == 0) {
          final fullName = _fullName.text.trim();
          final response = await auth.signUp(
            email: email,
            password: _password.text,
            data: {
              if (fullName.isNotEmpty) 'full_name': fullName,
              // Records which Privacy Policy and Terms version was accepted.
              'legal_version': legalVersion,
              'legal_accepted_at': DateTime.now().toUtc().toIso8601String(),
            },
          );
          if (!mounted) return;
          final identities = response.user?.identities;
          if (response.session == null &&
              identities != null &&
              identities.isEmpty) {
            setState(() {
              _step = null;
              _failed = true;
              _shake++;
              _checkingEmail = false;
              _checkedEmail = email.toLowerCase();
              _checkedEmailAvailable = false;
              _error = 'This email is already registered. Go back to sign in with your password or Email OTP instead. (user_already_exists)';
            });
            return;
          }
          setState(() {
            _step = null;
            _attemptedSignUpSubmit = false;
            if (response.session != null) {
              _signUpStep = 2;
              _notice = 'Account created! Upload any valid ID photo (low MB) or skip for now.';
            } else {
              _signUpStep = 1;
              _startOtpCooldown();
              _notice =
                  'We sent a 6-digit verification code to $email. Enter it below to continue.';
            }
          });
        } else if (_signUpStep == 1) {
          await auth.verifyOTP(
            email: email,
            token: _otpCode.text.trim(),
            type: OtpType.signup,
          );
          if (!mounted) return;
          _clearOtpCooldown();
          _otpCode.clear();
          final listingsClient = widget.listingsClient;
          if (listingsClient != null) {
            try {
              await listingsClient.rpc('activate_confirmed_resident');
            } catch (_) {
              // ResidentVerificationGate also calls activate_confirmed_resident.
            }
          }
          if (!mounted) return;
          setState(() {
            _step = null;
            _signUpStep = 2;
            _notice = 'Email verified! Take a photo of any valid ID (saved in low MB) or skip for now.';
          });
        } else {
          final bytes = _selectedIdBytes!;
          final listingsClient = widget.listingsClient;
          final userId =
              widget.session?.user.id ?? auth.currentSession?.user.id;
          if (listingsClient != null && userId != null) {
            try {
              await listingsClient.rpc('activate_confirmed_resident');
            } catch (_) {
              // Ignore if profile already exists.
            }
            final path =
                '$userId/valid_id_${DateTime.now().millisecondsSinceEpoch}.jpg';
            await listingsClient.storage
                .from('resident-ids')
                .uploadBinary(
                  path,
                  bytes,
                  fileOptions: const FileOptions(
                    contentType: 'image/jpeg',
                    upsert: true,
                  ),
                );
            await listingsClient.rpc(
              'submit_resident_id_document',
              params: {'document_path': path},
            );
          }
          if (!mounted) return;
          _finishSignUpFlow(
            notice: listingsClient == null
                ? 'Account setup complete. Sign in to continue.'
                : null,
          );
        }
      } else if (signingIn) {
        await auth.signInWithPassword(
          email: _email.text.trim(),
          password: _password.text,
        );
        if (!mounted) return;
        _password.clear();
        TextInput.finishAutofillContext(shouldSave: true);
        setState(() {
          _step = _steps.length;
          _celebrate = true;
        });
        await Future<void>.delayed(
          HulamMotion.of(context, const Duration(milliseconds: 900)),
        );
        if (mounted) setState(() => _celebrate = false);
      } else {
        final pushClient = widget.listingsClient;
        if (pushClient != null) {
          await HulamPush.instance.unregister(pushClient);
        }
        await auth.signOut(scope: SignOutScope.local);
        if (mounted) {
          _email.clear();
          _password.clear();
          _confirmPassword.clear();
          _otpCode.clear();
        }
      }
    } on AuthException catch (error) {
      TextInput.finishAutofillContext(shouldSave: false);
      if (!mounted) return;
      setState(() {
        _failed = true;
        _shake++;
        if (_otpMode && _isRateLimitError(error)) {
          _startOtpCooldown();
        }
        _error = _formatAuthError(
          error,
          signingIn: signingIn,
          signingUp: signingUp,
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _shake++;
        _error = 'Check your connection and try again.';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmAndSignOut() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final dialogColors = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('Sign out of HULAM?'),
          content: const Text(
            'You will need to sign in again to manage bookings, listings, or messages.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: dialogColors.error,
                foregroundColor: dialogColors.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Sign out'),
            ),
          ],
        );
      },
    );
    if (!mounted || confirmed != true) return;
    await _submit();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session?.isExpired == false ? widget.session : null;
    final configured = widget.auth != null;
    final theme = Theme.of(context);
    final error =
        _error ??
        ((widget.sessionError || widget.session?.isExpired == true)
            ? 'Your session could not be restored. Sign in again.'
            : null);
    final listingsClient = widget.listingsClient;
    final finishingSignUpIdStep = _creatingAccount && _signUpStep == 2;
    final finishingPasswordReset =
        _resettingPassword && (_resetStep == 2 || _holdingForRecovery);
    if (session != null &&
        listingsClient != null &&
        !_celebrate &&
        !finishingSignUpIdStep &&
        !finishingPasswordReset) {
      return ResidentVerificationGate(
        key: ValueKey(session.user.id),
        client: listingsClient,
        userId: session.user.id,
        signingOut: _busy,
        onSignOut: _confirmAndSignOut,
        error: error,
      );
    }
    final colors = theme.colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: HulamSpace.lg,
              vertical: HulamSpace.md,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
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
                              'HULAM',
                              style: theme.textTheme.headlineMedium?.copyWith(
                                color: colors.primary,
                              ),
                            ),
                            Text(
                              'BARANGAY 10 · TOOL SHARING',
                              style: theme.textTheme.labelSmall?.copyWith(
                                letterSpacing: 0.7,
                                color: colors.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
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
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_celebrate)
                          const Column(
                            children: [
                              HulamSuccessCheck(),
                              SizedBox(height: HulamSpace.md),
                              Text(
                                'Welcome back! Opening your account…',
                                textAlign: TextAlign.center,
                              ),
                            ],
                          )
                        else if (session == null ||
                            finishingSignUpIdStep ||
                            finishingPasswordReset) ...[
                          AnimatedSwitcher(
                            duration: HulamMotion.of(
                              context,
                              HulamMotion.medium,
                            ),
                            layoutBuilder: (currentChild, previousChildren) =>
                                Stack(
                                  alignment: Alignment.centerLeft,
                                  children: [
                                    ...previousChildren,
                                    ?currentChild,
                                  ],
                                ),
                            child: SizedBox(
                              key: ValueKey(
                                '$_resettingPassword$_resetStep$_creatingAccount$_signUpStep$_otpMode$_otpSent',
                              ),
                              width: double.infinity,
                              child: Text(
                                _resettingPassword
                                    ? switch (_resetStep) {
                                        1 => 'Enter reset code',
                                        2 => 'Choose a new password',
                                        _ => 'Reset your password',
                                      }
                                    : _otpMode
                                    ? (_otpSent
                                          ? 'Enter OTP code'
                                          : 'Sign in with Email OTP')
                                    : (_creatingAccount
                                          ? switch (_signUpStep) {
                                              1 => 'Verify your email',
                                              2 => 'Upload a valid ID',
                                              _ => 'Create an account',
                                            }
                                          : 'Sign in'),
                                style: theme.textTheme.headlineSmall,
                              ),
                            ),
                          ),
                          const SizedBox(height: HulamSpace.xs),
                          Text(
                            _resettingPassword
                                ? switch (_resetStep) {
                                    1 => 'Enter the verification code sent to your email.',
                                    2 => 'Create a strong new password for your account.',
                                    _ => 'Enter your email and we will send a verification code to your inbox.',
                                  }
                                : _otpMode
                                ? (_otpSent
                                      ? 'Enter the 6-digit verification code sent to your email.'
                                      : 'We will email you a 6-digit one-time sign-in code.')
                                : _creatingAccount
                                ? switch (_signUpStep) {
                                    1 => 'Step 2 of 3 · Enter the 6-digit OTP code sent to your email.',
                                    2 => 'Step 3 of 3 · Capture any valid ID photo (saved in low MB to save storage).',
                                    _ => 'Step 1 of 3 · Enter your details and confirm your password.',
                                  }
                                : 'Welcome back. Check active handovers or borrow from neighbors.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          if (_creatingAccount) ...[
                            const SizedBox(height: HulamSpace.md),
                            _SignUpStepIndicator(currentStep: _signUpStep),
                          ],
                          const SizedBox(height: HulamSpace.lg),
                          HulamShake(trigger: _shake, child: _signInForm()),
                        ] else
                          Text(
                            'Signed in as ${session.user.email ?? 'HULAM user'}',
                          ),
                        if (session == null &&
                            configured &&
                            !_creatingAccount &&
                            !_resettingPassword)
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: HulamSpace.xs,
                            children: [
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => setState(() {
                                        _otpMode = !_otpMode;
                                        _otpSent = false;
                                        _clearOtpCooldown();
                                        _otpCode.clear();
                                        _password.clear();
                                        _step = null;
                                        _failed = false;
                                        _error = null;
                                        _notice = null;
                                      }),
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(48, 44),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: HulamSpace.xs,
                                  ),
                                ),
                                child: Text(
                                  _otpMode ? 'Use password' : 'Email OTP',
                                ),
                              ),
                              if (widget.onResetPassword != null && !_otpMode)
                                TextButton(
                                  onPressed: _busy
                                      ? null
                                      : () => setState(() {
                                          _resettingPassword = true;
                                          _resetStep = 0;
                                          _attemptedResetPasswordSubmit = false;
                                          _fullName.clear();
                                          _password.clear();
                                          _confirmPassword.clear();
                                          _otpCode.clear();
                                          _step = null;
                                          _failed = false;
                                          _error = null;
                                          _notice = null;
                                        }),
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(48, 44),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: HulamSpace.xs,
                                    ),
                                  ),
                                  child: const Text('Forgot password?'),
                                ),
                            ],
                          ),
                        if (session == null &&
                            configured &&
                            _resettingPassword &&
                            _resetStep == 0)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _busy
                                  ? null
                                  : () {
                                      final email = _email.text.trim();
                                      if (!_emailLooksValid(email)) {
                                        _form.currentState?.validate();
                                        return;
                                      }
                                      setState(() {
                                        _resetStep = 1;
                                        _otpCode.clear();
                                        _step = null;
                                        _failed = false;
                                        _error = null;
                                        _notice = 'Enter the verification code from your email.';
                                      });
                                    },
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 44),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: HulamSpace.xs,
                                ),
                              ),
                              child: const Text('Already have a code?'),
                            ),
                          ),
                        if (session == null &&
                            configured &&
                            ((_otpMode && _otpSent) ||
                                (_creatingAccount && _signUpStep == 1) ||
                                (_resettingPassword && _resetStep == 1)))
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: HulamSpace.xs,
                            children: [
                              TextButton(
                                onPressed: _busy || _otpCooldownSeconds > 0
                                    ? null
                                    : _resendOtp,
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(48, 44),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: HulamSpace.xs,
                                  ),
                                ),
                                child: Text(
                                  _otpCooldownSeconds > 0
                                      ? 'Resend in ${_otpCooldownSeconds}s'
                                      : 'Resend code',
                                ),
                              ),
                              if (_otpMode || _resettingPassword)
                                TextButton(
                                  onPressed: _busy
                                      ? null
                                      : () => setState(() {
                                          if (_resettingPassword) {
                                            _resetStep = 0;
                                          } else {
                                            _otpSent = false;
                                          }
                                          _clearOtpCooldown();
                                          _otpCode.clear();
                                          _step = null;
                                          _failed = false;
                                          _error = null;
                                          _notice = null;
                                        }),
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(48, 44),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: HulamSpace.xs,
                                    ),
                                  ),
                                  child: const Text('Change email'),
                                ),
                            ],
                          ),
                        // Progress and messages grow into place instead of jumping.
                        AnimatedSize(
                          duration: HulamMotion.of(context, HulamMotion.medium),
                          curve: HulamMotion.enter,
                          alignment: Alignment.topCenter,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_step case final step? when !_celebrate)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: HulamSpace.md,
                                  ),
                                  child: HulamStepProgress(
                                    steps: _steps,
                                    current: step,
                                    failed: _failed,
                                  ),
                                ),
                              if (error != null)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: HulamSpace.md,
                                  ),
                                  child: _Banner(
                                    message: error,
                                    tone: HulamTone.danger,
                                  ),
                                ),
                              if (!configured)
                                const Padding(
                                  padding: EdgeInsets.only(top: HulamSpace.md),
                                  child: _Banner(
                                    message:
                                        'Connect Supabase to enable sign-in.',
                                    tone: HulamTone.info,
                                  ),
                                ),
                              if (_notice case final notice?)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: HulamSpace.md,
                                  ),
                                  child: _Banner(
                                    message: notice,
                                    tone: HulamTone.success,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: HulamSpace.md),
                        if (_creatingAccount &&
                            (session == null || finishingSignUpIdStep)) ...[
                          Row(
                            children: [
                              if (_signUpStep > 0) ...[
                                Expanded(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minHeight: 48,
                                    ),
                                    child: OutlinedButton(
                                      onPressed: _busy
                                          ? null
                                          : _previousSignUpStep,
                                      child: const Text('Previous'),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: HulamSpace.sm),
                              ],
                              Expanded(
                                flex: _signUpStep > 0 ? 2 : 1,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minHeight: 48,
                                  ),
                                  child: FilledButton(
                                    onPressed:
                                        _busy ||
                                            _pickingId ||
                                            !configured ||
                                            _celebrate
                                        ? null
                                        : _submit,
                                    child: _ButtonLabel(
                                      busy: _busy,
                                      label: switch (_signUpStep) {
                                        1 => _busy ? 'Verifying…' : 'Next',
                                        2 =>
                                          _busy
                                              ? 'Uploading…'
                                              : 'Finish & upload',
                                        _ => _busy ? 'Sending code…' : 'Next',
                                      },
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_signUpStep == 2) ...[
                            const SizedBox(height: HulamSpace.xs),
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _finishSignUpFlow(
                                      notice: listingsClient == null
                                          ? 'Account created. Sign in to continue.'
                                          : null,
                                    ),
                              child: const Text('Skip for now'),
                            ),
                          ],
                        ] else
                          Semantics(
                            identifier: 'auth_primary_submit',
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: FilledButton(
                                onPressed: _busy || !configured || _celebrate
                                    ? null
                                    : _submit,
                                child: _ButtonLabel(
                                  busy: _busy,
                                  label:
                                      (session == null ||
                                          finishingPasswordReset)
                                      ? (_resettingPassword
                                            ? switch (_resetStep) {
                                                1 =>
                                                  _busy
                                                      ? 'Verifying…'
                                                      : 'Verify code',
                                                2 =>
                                                  _busy
                                                      ? 'Updating…'
                                                      : 'Update password',
                                                _ =>
                                                  _busy
                                                      ? 'Sending code…'
                                                      : 'Send reset code',
                                              }
                                            : _otpMode
                                            ? (_otpSent
                                                  ? (_busy
                                                        ? 'Verifying…'
                                                        : 'Verify OTP')
                                                  : (_busy
                                                        ? 'Sending code…'
                                                        : 'Send OTP code'))
                                            : (_busy
                                                  ? 'Signing in…'
                                                  : 'Sign in'))
                                      : (_busy ? 'Signing out…' : 'Sign out'),
                                ),
                              ),
                            ),
                          ),
                        if (session == null &&
                            configured &&
                            !_resettingPassword &&
                            !_otpMode &&
                            (!_creatingAccount || _signUpStep == 0)) ...[
                          const SizedBox(height: HulamSpace.md),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final textScale = MediaQuery.textScalerOf(context)
                                  .scale(1);
                              final stackOAuth =
                                  textScale >= 1.35 ||
                                  constraints.maxWidth < 280;
                              final googleButton = ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                child: OutlinedButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () => _signInWithProvider(
                                          OAuthProvider.google,
                                        ),
                                  icon: const Icon(
                                    Icons.g_mobiledata,
                                    size: 22,
                                  ),
                                  label: const Text('Google'),
                                ),
                              );
                              final facebookButton = ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                child: OutlinedButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () => _signInWithProvider(
                                          OAuthProvider.facebook,
                                        ),
                                  icon: const Icon(Icons.facebook, size: 18),
                                  label: const Text('Facebook'),
                                ),
                              );
                              if (stackOAuth) {
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    googleButton,
                                    const SizedBox(height: HulamSpace.sm),
                                    facebookButton,
                                  ],
                                );
                              }
                              return Row(
                                children: [
                                  Expanded(child: googleButton),
                                  const SizedBox(width: HulamSpace.sm),
                                  Expanded(child: facebookButton),
                                ],
                              );
                            },
                          ),
                        ],
                        if ((session == null || finishingPasswordReset) &&
                            configured) ...[
                          const SizedBox(height: HulamSpace.lg),
                          Divider(
                            height: 1,
                            color: colors.outlineVariant.withValues(alpha: 0.7),
                          ),
                          const SizedBox(height: HulamSpace.md),
                          ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: OutlinedButton(
                              onPressed: _busy
                                  ? null
                                  : () async {
                                      if (finishingPasswordReset &&
                                          widget.auth != null) {
                                        setState(() {
                                          _busy = true;
                                          _error = null;
                                        });
                                        try {
                                          await widget.auth!.signOut(
                                            scope: SignOutScope.local,
                                          );
                                        } catch (_) {
                                          if (!mounted) return;
                                          setState(() {
                                            _busy = false;
                                            _error = 'Could not clear your reset session. Try again.';
                                          });
                                          return;
                                        }
                                        if (!mounted) return;
                                      }
                                      setState(() {
                                        _busy = false;
                                        _holdingForRecovery = false;
                                        if (_resettingPassword) {
                                          _resettingPassword = false;
                                          _resetStep = 0;
                                          _attemptedResetPasswordSubmit = false;
                                        } else if (_otpMode) {
                                          _otpMode = false;
                                          _otpSent = false;
                                          _otpCode.clear();
                                        } else {
                                          _creatingAccount = !_creatingAccount;
                                          _signUpStep = 0;
                                          _attemptedSignUpSubmit = false;
                                          _selectedIdBytes = null;
                                          _selectedIdName = null;
                                        }
                                        _clearOtpCooldown();
                                        _resetEmailAvailability();
                                        _fullName.clear();
                                        _password.clear();
                                        _confirmPassword.clear();
                                        _otpCode.clear();
                                        _form.currentState?.reset();
                                        _step = null;
                                        _failed = false;
                                        _error = null;
                                        _notice = null;
                                      });
                                    },
                              style: OutlinedButton.styleFrom(
                                side: BorderSide(color: colors.outlineVariant),
                              ),
                              child: Text(
                                _creatingAccount ||
                                        _resettingPassword ||
                                        _otpMode
                                    ? 'Back to sign in'
                                    : 'Create an account',
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: HulamSpace.lg),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        size: 15,
                        color: colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Barangay 10 · Verified resident accounts',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static bool _emailLooksValid(String text) =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(text.trim());

  void _clearTransientFailureOnEdit() {
    if (_failed || _step != null || _error != null) {
      setState(() {
        _step = null;
        _failed = false;
        _error = null;
      });
    }
  }

  Widget _signInForm() {
    if (_creatingAccount && _signUpStep == 2) {
      return _signUpIdUploadStep();
    }
    final showOtpInput =
        (_otpMode && _otpSent) ||
        (_creatingAccount && _signUpStep == 1) ||
        (_resettingPassword && _resetStep == 1);
    final settingNewPassword =
        _creatingAccount || (_resettingPassword && _resetStep == 2);
    final showPasswordInput =
        (!_resettingPassword || _resetStep == 2) &&
        !_otpMode &&
        (!_creatingAccount || _signUpStep == 0);
    return AutofillGroup(
      child: Form(
        key: _form,
        // Check each field when the resident leaves it, not on every key.
        autovalidateMode: AutovalidateMode.onUnfocus,
        child: Column(
          children: [
            if (_creatingAccount &&
                _signUpStep == 0 &&
                !_resettingPassword) ...[
              TextFormField(
                controller: _fullName,
                enabled: !_busy,
                decoration: const InputDecoration(
                  labelText: 'Full name',
                  hintText: 'Optional · Name shown to neighbors',
                  prefixIcon: Icon(Icons.person_outline),
                ),
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
                validator: (value) {
                  if ((value?.trim().length ?? 0) > 120) {
                    return 'Keep your name under 120 characters.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
            ],
            if (!(_resettingPassword && _resetStep == 2))
              TextFormField(
                controller: _email,
                enabled: !_busy,
                readOnly: showOtpInput,
                onChanged: (value) {
                  _clearTransientFailureOnEdit();
                  _scheduleEmailAvailabilityCheck(value);
                },
                decoration: InputDecoration(
                  labelText: 'Email',
                  prefixIcon: const Icon(Icons.mail_outline),
                  errorText:
                      _creatingAccount &&
                          _signUpStep == 0 &&
                          _checkedEmail == _email.text.trim().toLowerCase() &&
                          _checkedEmailAvailable == false
                      ? 'This email is already registered. Sign in instead.'
                      : null,
                  suffixIcon: ValueListenableBuilder(
                    valueListenable: _email,
                    builder: (context, value, _) {
                      final normalized = value.text.trim().toLowerCase();
                      final isCurrentChecked = _checkedEmail == normalized;
                      final statusColors = HulamStatusColors.of(context);
                      Widget icon;
                      if (_creatingAccount && _signUpStep == 0) {
                        if (_checkingEmail && isCurrentChecked) {
                          icon = const Padding(
                            key: ValueKey('checking'),
                            padding: EdgeInsets.all(14),
                            child: SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          );
                        } else if (isCurrentChecked &&
                            _checkedEmailAvailable == false) {
                          icon = Icon(
                            Icons.error_outline,
                            key: const ValueKey('taken'),
                            semanticLabel: 'Email already registered',
                            color: statusColors.foreground[HulamTone.danger],
                          );
                        } else if (isCurrentChecked &&
                            _checkedEmailAvailable == true) {
                          icon = Icon(
                            Icons.check_circle,
                            key: const ValueKey('available'),
                            semanticLabel: 'Email is available',
                            color: statusColors.foreground[HulamTone.success],
                          );
                        } else {
                          icon = const SizedBox.shrink(key: ValueKey('empty'));
                        }
                      } else if (_error == null &&
                          _emailLooksValid(value.text)) {
                        icon = Icon(
                          Icons.check_circle,
                          key: const ValueKey('valid'),
                          semanticLabel: 'Email looks valid',
                          color: statusColors.foreground[HulamTone.success],
                        );
                      } else {
                        icon = const SizedBox.shrink(key: ValueKey('empty'));
                      }
                      return AnimatedSwitcher(
                        duration: HulamMotion.of(context, HulamMotion.medium),
                        transitionBuilder: (child, animation) =>
                            ScaleTransition(scale: animation, child: child),
                        child: icon,
                      );
                    },
                  ),
                ),
                keyboardType: TextInputType.emailAddress,
                textInputAction: _resettingPassword || (_otpMode && !_otpSent)
                    ? TextInputAction.done
                    : TextInputAction.next,
                onFieldSubmitted:
                    (_resettingPassword && _resetStep == 0) ||
                        (_otpMode && !_otpSent)
                    ? (_) => _submit()
                    : null,
                autofillHints: const [AutofillHints.username],
                validator: (value) {
                  final email = value?.trim() ?? '';
                  if (email.isEmpty) return 'Enter your email address.';
                  if (!_emailLooksValid(email)) {
                    return 'Enter a full email address, like name@example.com.';
                  }
                  return null;
                },
              ),
            if (showOtpInput) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _otpCode,
                enabled: !_busy,
                decoration: InputDecoration(
                  labelText: _resettingPassword
                      ? 'Verification code'
                      : '6-digit OTP code',
                  helperText: 'Check spam if you do not see the code.',
                  prefixIcon: const Icon(Icons.pin_outlined),
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(_resettingPassword ? 8 : 6),
                ],
                autofillHints: const [AutofillHints.oneTimeCode],
                textInputAction: TextInputAction.done,
                validator: (value) {
                  final code = value?.trim() ?? '';
                  if (_resettingPassword) {
                    if (code.length < 6 || code.length > 8) {
                      return 'Enter the 6 to 8 digit code from your email.';
                    }
                    return null;
                  }
                  if (code.length != 6) {
                    return 'Enter the 6-digit code from your email.';
                  }
                  return null;
                },
                onFieldSubmitted: (_) => _submit(),
              ),
            ] else if (showPasswordInput) ...[
              if (!(_resettingPassword && _resetStep == 2))
                const SizedBox(height: 12),
              TextFormField(
                controller: _password,
                enabled: !_busy,
                onChanged: (_) => _clearTransientFailureOnEdit(),
                decoration: InputDecoration(
                  labelText: _resettingPassword ? 'New password' : 'Password',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    tooltip: _hidePassword ? 'Show password' : 'Hide password',
                    onPressed: () =>
                        setState(() => _hidePassword = !_hidePassword),
                    icon: Icon(
                      _hidePassword ? Icons.visibility : Icons.visibility_off,
                    ),
                  ),
                ),
                obscureText: _hidePassword,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: settingNewPassword
                    ? TextInputAction.next
                    : TextInputAction.done,
                autofillHints: [
                  settingNewPassword
                      ? AutofillHints.newPassword
                      : AutofillHints.password,
                ],
                validator: (value) {
                  final text = value ?? '';
                  if (text.isEmpty) {
                    return settingNewPassword
                        ? 'Enter a password.'
                        : 'Enter your password.';
                  }
                  if (settingNewPassword) {
                    final eval = _PasswordEvaluation.evaluate(
                      password: text,
                      fullName: _fullName.text,
                      email: _email.text,
                    );
                    if (eval.containsPersonalInfo) {
                      return 'Do not include your email address or name in your password.';
                    }
                    if (!eval.isValid) {
                      return 'Use at least 8 characters with a capital letter, a number, and a valid symbol like ( ) ! @ # \$.';
                    }
                  }
                  return null;
                },
                onFieldSubmitted: settingNewPassword ? null : (_) => _submit(),
              ),
              if (settingNewPassword) ...[
                const SizedBox(height: HulamSpace.sm),
                AnimatedBuilder(
                  animation: Listenable.merge([_password, _fullName, _email]),
                  builder: (context, _) => _PasswordStrengthCard(
                    evaluation: _PasswordEvaluation.evaluate(
                      password: _password.text,
                      fullName: _fullName.text,
                      email: _email.text,
                    ),
                    showError: _creatingAccount
                        ? _attemptedSignUpSubmit
                        : _attemptedResetPasswordSubmit,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _confirmPassword,
                  enabled: !_busy,
                  decoration: InputDecoration(
                    labelText: 'Confirm password',
                    prefixIcon: const Icon(Icons.lock_reset_outlined),
                    suffixIcon: IconButton(
                      tooltip: _hideConfirmPassword
                          ? 'Show confirm password'
                          : 'Hide confirm password',
                      onPressed: () => setState(
                        () => _hideConfirmPassword = !_hideConfirmPassword,
                      ),
                      icon: Icon(
                        _hideConfirmPassword
                            ? Icons.visibility
                            : Icons.visibility_off,
                      ),
                    ),
                  ),
                  obscureText: _hideConfirmPassword,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.newPassword],
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Confirm your password.';
                    }
                    if (value != _password.text) {
                      return 'Passwords do not match.';
                    }
                    return null;
                  },
                  onFieldSubmitted: (_) => _submit(),
                ),
                if (_creatingAccount) ...[
                  const SizedBox(height: HulamSpace.md),
                  _LegalAgreementField(
                    enabled: !_busy,
                    value: _acceptedLegal,
                    onChanged: (value) =>
                        setState(() => _acceptedLegal = value),
                  ),
                ],
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _signUpIdUploadStep() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bytes = _selectedIdBytes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(HulamSpace.md),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(HulamRadius.md),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: bytes == null
              ? Column(
                  children: [
                    Icon(Icons.badge_outlined, size: 40, color: colors.primary),
                    const SizedBox(height: HulamSpace.xs),
                    Text(
                      'Any valid ID (school, government, or local ID)',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Photos are automatically compressed to low MB to save memory and storage.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(HulamRadius.sm),
                      child: Image.memory(
                        bytes,
                        height: 150,
                        fit: BoxFit.cover,
                        semanticLabel: 'Selected valid ID photo preview',
                        errorBuilder: (_, _, _) => Container(
                          height: 100,
                          alignment: Alignment.center,
                          color: colors.surfaceContainerHigh,
                          child: const Icon(Icons.image_outlined, size: 36),
                        ),
                      ),
                    ),
                    const SizedBox(height: HulamSpace.xs),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            Icons.check_circle_outline,
                            size: 16,
                            color: colors.primary,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${_selectedIdName ?? 'valid_id.jpg'} · ${_formatBytes(bytes.length)} (Low MB)',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
        ),
        const SizedBox(height: HulamSpace.md),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: FilledButton.tonalIcon(
            onPressed: _busy || _pickingId
                ? null
                : () => _pickSignUpId(ImageSource.camera),
            icon: const Icon(Icons.photo_camera_outlined),
            label: Text(bytes == null ? 'Open camera' : 'Retake photo'),
          ),
        ),
        const SizedBox(height: HulamSpace.xs),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: OutlinedButton.icon(
            onPressed: _busy || _pickingId
                ? null
                : () => _pickSignUpId(ImageSource.gallery),
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Choose from gallery'),
          ),
        ),
      ],
    );
  }
}

/// Visual 3-step indicator for Create Account (Account → Email OTP → Valid ID).
class _SignUpStepIndicator extends StatelessWidget {
  const _SignUpStepIndicator({required this.currentStep});

  final int currentStep;

  static const _labels = ['Account', 'Email OTP', 'Valid ID'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      label:
          'Step ${currentStep + 1} of ${_labels.length}: ${_labels[currentStep]}',
      child: Row(
        children: [
          for (var i = 0; i < _labels.length; i++) ...[
            if (i > 0)
              Expanded(
                child: Container(
                  height: 2,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  color: i <= currentStep
                      ? colors.primary
                      : colors.outlineVariant,
                ),
              ),
            Flexible(
              flex: 2,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 13,
                    backgroundColor: i <= currentStep
                        ? colors.primary
                        : colors.surfaceContainerHighest,
                    foregroundColor: i <= currentStep
                        ? colors.onPrimary
                        : colors.onSurfaceVariant,
                    child: i < currentStep
                        ? const Icon(Icons.check, size: 15)
                        : Text(
                            '${i + 1}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: i == currentStep
                                  ? colors.onPrimary
                                  : colors.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _labels[i],
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: i == currentStep
                          ? colors.primary
                          : colors.onSurfaceVariant,
                      fontWeight: i == currentStep
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// An inline message with an icon that slides in, so feedback is not
/// conveyed by color alone and is announced to screen readers.
class _Banner extends StatelessWidget {
  const _Banner({required this.message, required this.tone});

  final String message;
  final HulamTone tone;

  @override
  Widget build(BuildContext context) {
    final status = HulamStatusColors.of(context);
    final foreground = status.foreground[tone]!;
    return HulamFadeSlideIn(
      key: ValueKey(message),
      child: Semantics(
        liveRegion: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: status.background[tone],
            borderRadius: BorderRadius.circular(HulamRadius.md),
          ),
          child: Padding(
            padding: const EdgeInsets.all(HulamSpace.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  HulamStatusChip.defaultIcon(tone),
                  size: 20,
                  color: foreground,
                ),
                const SizedBox(width: HulamSpace.sm),
                Expanded(
                  child: Text(message, style: TextStyle(color: foreground)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Required "I agree" checkbox for the Privacy Policy and Terms, with links
/// to read each one. Validates with the surrounding [Form].
class _LegalAgreementField extends StatelessWidget {
  const _LegalAgreementField({
    required this.enabled,
    required this.value,
    required this.onChanged,
  });

  final bool enabled;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FormField<bool>(
      initialValue: value,
      validator: (_) => value
          ? null
          : 'Agree to the Privacy Policy and Terms to create an account.',
      builder: (field) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MergeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(
                  key: const ValueKey('legal_agreement_checkbox'),
                  value: value,
                  onChanged: enabled
                      ? (checked) {
                          onChanged(checked ?? false);
                          field.didChange(checked ?? false);
                        }
                      : null,
                ),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: enabled
                        ? () {
                            onChanged(!value);
                            field.didChange(!value);
                          }
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        'I am 18 or older, a Barangay 10 resident, and I agree '
                        'to the HULAM Privacy Policy and Terms and Conditions.',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 40),
            child: Wrap(
              spacing: HulamSpace.xs,
              children: [
                TextButton(
                  onPressed: () =>
                      LegalDocumentScreen.open(context, privacyPolicy),
                  child: const Text('Read Privacy Policy'),
                ),
                TextButton(
                  onPressed: () =>
                      LegalDocumentScreen.open(context, termsAndConditions),
                  child: const Text('Read Terms'),
                ),
              ],
            ),
          ),
          if (field.hasError)
            Padding(
              padding: const EdgeInsets.only(left: 48),
              child: Text(
                field.errorText!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A button label that shows a spinner beside the text while busy.
class _ButtonLabel extends StatelessWidget {
  const _ButtonLabel({required this.busy, required this.label});

  final bool busy;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      AnimatedSize(
        duration: HulamMotion.of(context, HulamMotion.quick),
        child: busy
            ? const Padding(
                padding: EdgeInsets.only(right: HulamSpace.sm),
                child: SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              )
            : const SizedBox.shrink(),
      ),
      Flexible(child: Text(label, textAlign: TextAlign.center)),
    ],
  );
}

/// Evaluates signup password strength and checks for name or email patterns.
class _PasswordEvaluation {
  const _PasswordEvaluation({
    required this.hasInput,
    required this.hasMinLength,
    required this.hasUppercase,
    required this.hasNumber,
    required this.hasSymbol,
    required this.containsPersonalInfo,
  });

  factory _PasswordEvaluation.evaluate({
    required String password,
    required String fullName,
    required String email,
  }) {
    final hasInput = password.isNotEmpty;
    final hasMinLength = password.length >= 8;
    final hasUppercase = RegExp(r'[A-Z]').hasMatch(password);
    final hasNumber = RegExp(r'[0-9]').hasMatch(password);
    final hasSymbol = RegExp(r'[^A-Za-z0-9\s]').hasMatch(password);
    final containsPersonalInfo =
        hasInput &&
        _containsPersonalPattern(
          password: password,
          fullName: fullName,
          email: email,
        );
    return _PasswordEvaluation(
      hasInput: hasInput,
      hasMinLength: hasMinLength,
      hasUppercase: hasUppercase,
      hasNumber: hasNumber,
      hasSymbol: hasSymbol,
      containsPersonalInfo: containsPersonalInfo,
    );
  }

  final bool hasInput;
  final bool hasMinLength;
  final bool hasUppercase;
  final bool hasNumber;
  final bool hasSymbol;
  final bool containsPersonalInfo;

  int get metCount =>
      (hasMinLength ? 1 : 0) +
      (hasUppercase ? 1 : 0) +
      (hasNumber ? 1 : 0) +
      (hasSymbol ? 1 : 0);

  bool get isValid =>
      hasMinLength &&
      hasUppercase &&
      hasNumber &&
      hasSymbol &&
      !containsPersonalInfo;

  double progress({required bool showError}) {
    if (!hasInput) return showError ? 0.15 : 0.0;
    if (containsPersonalInfo) return (metCount / 4).clamp(0.25, 0.75);
    return (metCount / 4).clamp(0.15, 1.0);
  }

  static bool _containsPersonalPattern({
    required String password,
    required String fullName,
    required String email,
  }) {
    final lowerPassword = password.toLowerCase();
    final tokens = <String>{};

    void addTokens(String raw) {
      final cleaned = raw.trim().toLowerCase();
      if (cleaned.length >= 3) {
        tokens.add(cleaned);
      }
      for (final part in cleaned.split(RegExp(r'[^a-z0-9]+'))) {
        if (part.length >= 3) {
          tokens.add(part);
        }
      }
      for (final match in RegExp(r'[a-z]{3,}').allMatches(cleaned)) {
        tokens.add(match.group(0)!);
      }
    }

    addTokens(fullName);
    final emailLocal = email.trim().toLowerCase().split('@').first;
    addTokens(emailLocal);

    for (final token in tokens) {
      if (lowerPassword.contains(token)) return true;
    }
    return false;
  }
}

/// Always-visible password strength progress bar and requirements card for signup.
class _PasswordStrengthCard extends StatelessWidget {
  const _PasswordStrengthCard({
    required this.evaluation,
    required this.showError,
  });

  final _PasswordEvaluation evaluation;
  final bool showError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);

    final isDanger =
        evaluation.containsPersonalInfo ||
        (showError && !evaluation.isValid) ||
        (evaluation.hasInput && !evaluation.isValid);
    final isStrong = evaluation.isValid;

    final HulamTone? tone = isDanger
        ? HulamTone.danger
        : isStrong
        ? HulamTone.success
        : null;

    final barColor = tone == null
        ? colors.outlineVariant
        : status.foreground[tone]!;
    final labelText = evaluation.containsPersonalInfo
        ? 'Avoid email or name'
        : isStrong
        ? 'Strong'
        : isDanger
        ? 'Weak'
        : 'Required';
    final progressValue = evaluation.progress(showError: showError);

    final backgroundColor = isDanger
        ? status.background[HulamTone.danger]!.withValues(alpha: 0.45)
        : colors.surfaceContainerLowest;
    final borderColor = isDanger
        ? status.foreground[HulamTone.danger]!.withValues(alpha: 0.45)
        : colors.outlineVariant;

    final activeCheck = evaluation.hasInput || showError;

    return AnimatedContainer(
      duration: HulamMotion.of(context, HulamMotion.quick),
      padding: const EdgeInsets.all(HulamSpace.md),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(HulamRadius.md),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Password strength',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                labelText,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: tone == null ? colors.onSurfaceVariant : barColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: HulamSpace.xs + 2),
          Semantics(
            label: 'Password strength: $labelText',
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: progressValue),
              duration: HulamMotion.of(context, HulamMotion.medium),
              curve: HulamMotion.enter,
              builder: (context, value, _) => ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  key: const ValueKey('password_strength_bar'),
                  value: value,
                  minHeight: 6,
                  color: barColor,
                  backgroundColor: colors.surfaceContainerHighest,
                ),
              ),
            ),
          ),
          const SizedBox(height: HulamSpace.sm),
          Wrap(
            spacing: HulamSpace.md,
            runSpacing: HulamSpace.xs,
            children: [
              _PasswordRuleRow(
                label: 'At least 8 characters',
                met: evaluation.hasMinLength,
                active: activeCheck,
              ),
              _PasswordRuleRow(
                label: 'At least one capital letter (A–Z)',
                met: evaluation.hasUppercase,
                active: activeCheck,
              ),
              _PasswordRuleRow(
                label: 'Number (0–9)',
                met: evaluation.hasNumber,
                active: activeCheck,
              ),
              _PasswordRuleRow(
                label: 'Valid symbol like ( ) ! @ # \$',
                met: evaluation.hasSymbol,
                active: activeCheck,
              ),
            ],
          ),
          const SizedBox(height: HulamSpace.xs + 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                evaluation.containsPersonalInfo
                    ? Icons.error_outline
                    : evaluation.hasInput
                    ? Icons.check_circle
                    : Icons.shield_outlined,
                size: 15,
                color: evaluation.containsPersonalInfo
                    ? status.foreground[HulamTone.danger]
                    : evaluation.hasInput
                    ? status.foreground[HulamTone.success]
                    : colors.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  evaluation.containsPersonalInfo
                      ? 'Do not include your name or email address in your password.'
                      : 'Tip: Include at least one capital letter, use a valid symbol like ( ) ! @ # \$ _ -, and do not include your email address in your password.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: evaluation.containsPersonalInfo
                        ? status.foreground[HulamTone.danger]
                        : colors.onSurfaceVariant,
                    fontWeight: evaluation.containsPersonalInfo
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PasswordRuleRow extends StatelessWidget {
  const _PasswordRuleRow({
    required this.label,
    required this.met,
    required this.active,
  });

  final String label;
  final bool met;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = HulamStatusColors.of(context);
    final color = met
        ? status.foreground[HulamTone.success]!
        : active
        ? status.foreground[HulamTone.danger]!
        : colors.onSurfaceVariant;
    final icon = met
        ? Icons.check_circle
        : active
        ? Icons.cancel_outlined
        : Icons.radio_button_unchecked;

    return Semantics(
      label:
          '${met
              ? 'Met'
              : active
              ? 'Not met'
              : 'Required'}: $label',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 14, color: color),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: color,
                fontWeight: met || active ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
