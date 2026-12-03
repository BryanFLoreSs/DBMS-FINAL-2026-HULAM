import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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
  });

  final GoTrueClient? auth;
  final Session? session;
  final bool sessionError;
  final SupabaseClient? listingsClient;
  final Future<void> Function(String email)? onResetPassword;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _fullName = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _otpCode = TextEditingController();
  bool _busy = false;
  bool _hidePassword = true;
  bool _creatingAccount = false;
  bool _resettingPassword = false;
  bool _otpMode = false;
  bool _otpSent = false;
  Timer? _otpCooldownTimer;
  int _otpCooldownSeconds = 0;
  String? _error;
  String? _notice;

  static const _oauthRedirectUrl = 'io.supabase.hulam://login-callback/';
  static const int _otpCooldownDurationSeconds = 60;

  /// Active step of the sign-in progress bar, or null when idle.
  int? _step;
  bool _failed = false;
  int _shake = 0;

  /// Briefly keeps the success check on screen after signing in.
  bool _celebrate = false;

  List<HulamStep> get _steps => _resettingPassword
      ? const [
          HulamStep('Checking your email', Icons.alternate_email),
          HulamStep('Sending the reset link', Icons.outgoing_mail),
        ]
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
  void dispose() {
    _clearOtpCooldown();
    _fullName.dispose();
    _email.dispose();
    _password.dispose();
    _otpCode.dispose();
    super.dispose();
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
      return withTag('Could not request a reset link. Try again.');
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
      await auth.signInWithOtp(email: email);
      if (!mounted) return;
      setState(() {
        _startOtpCooldown();
        _notice =
            'We sent a new 6-digit OTP code to $email via Resend. Enter it below to sign in.';
      });
    } on AuthException catch (error) {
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
    if (_busy || auth == null) return;
    final signingIn = widget.session == null || widget.session!.isExpired;
    final signingUp = signingIn && _creatingAccount;
    if (signingIn && !_form.currentState!.validate()) {
      setState(() {
        _shake++;
        _step = null;
      });
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
      _failed = false;
      // Local checks passed, so the bar starts on the network step.
      _step = signingIn ? 1 : null;
    });

    try {
      if (signingIn && _resettingPassword) {
        await widget.onResetPassword!(_email.text.trim());
        if (!mounted) return;
        setState(() {
          _step = _steps.length;
          _notice = 'If this email matches an account, open the reset link in your inbox to choose a new password in your browser.';
        });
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
      } else if (signingUp) {
        final fullName = _fullName.text.trim();
        final response = await auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
          data: fullName.isEmpty ? null : {'full_name': fullName},
        );
        if (!mounted) return;
        _fullName.clear();
        _password.clear();
        setState(() {
          _step = null;
          _creatingAccount = false;
          if (response.session == null) {
            _notice =
                "If you receive a confirmation email, open the link before signing in. "
                "Already confirmed your email? Sign in with your existing password.";
          }
        });
      } else if (signingIn) {
        await auth.signInWithPassword(
          email: _email.text.trim(),
          password: _password.text,
        );
        if (!mounted) return;
        _password.clear();
        TextInput.finishAutofillContext(shouldSave: false);
        setState(() {
          _step = _steps.length;
          _celebrate = true;
        });
        await Future<void>.delayed(
          HulamMotion.of(context, const Duration(milliseconds: 900)),
        );
        if (mounted) setState(() => _celebrate = false);
      } else {
        await auth.signOut(scope: SignOutScope.local);
      }
    } on AuthException catch (error) {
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
    if (session != null && listingsClient != null && !_celebrate) {
      return ResidentVerificationGate(
        key: ValueKey(session.user.id),
        client: listingsClient,
        userId: session.user.id,
        signingOut: _busy,
        onSignOut: _submit,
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
                              Text('Welcome back! Opening your account…'),
                            ],
                          )
                        else if (session == null) ...[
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
                                '$_resettingPassword$_creatingAccount$_otpMode$_otpSent',
                              ),
                              width: double.infinity,
                              child: Text(
                                _resettingPassword
                                    ? 'Reset your password'
                                    : _otpMode
                                    ? (_otpSent
                                          ? 'Enter OTP code'
                                          : 'Sign in with Email OTP')
                                    : (_creatingAccount
                                          ? 'Create an account'
                                          : 'Sign in'),
                                style: theme.textTheme.headlineSmall,
                              ),
                            ),
                          ),
                          const SizedBox(height: HulamSpace.xs),
                          Text(
                            _resettingPassword
                                ? 'Enter your email and we will send a reset link to your inbox.'
                                : _otpMode
                                ? (_otpSent
                                      ? 'Enter the 6-digit verification code sent to your email.'
                                      : 'We will email you a 6-digit one-time sign-in code.')
                                : _creatingAccount
                                ? 'Takes under a minute. New residents verify their Barangay 10 ID after signing in.'
                                : 'Welcome back. Check active handovers or borrow from neighbors.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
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
                                          _fullName.clear();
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
                                  child: const Text('Forgot password?'),
                                ),
                            ],
                          ),
                        if (session == null &&
                            configured &&
                            _otpMode &&
                            _otpSent)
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
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => setState(() {
                                        _otpSent = false;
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
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: FilledButton(
                            onPressed: _busy || !configured || _celebrate
                                ? null
                                : _submit,
                            child: _ButtonLabel(
                              busy: _busy,
                              label: session == null
                                  ? (_resettingPassword
                                        ? (_busy
                                              ? 'Sending…'
                                              : 'Send reset link')
                                        : _otpMode
                                        ? (_otpSent
                                              ? (_busy
                                                    ? 'Verifying…'
                                                    : 'Verify OTP')
                                              : (_busy
                                                    ? 'Sending code…'
                                                    : 'Send OTP code'))
                                        : _creatingAccount
                                        ? (_busy
                                              ? 'Creating account…'
                                              : 'Create account')
                                        : (_busy ? 'Signing in…' : 'Sign in'))
                                  : (_busy ? 'Signing out…' : 'Sign out'),
                            ),
                          ),
                        ),
                        if (session == null &&
                            configured &&
                            !_resettingPassword &&
                            !_otpMode) ...[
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
                        if (session == null && configured) ...[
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
                                  : () => setState(() {
                                      if (_resettingPassword) {
                                        _resettingPassword = false;
                                      } else if (_otpMode) {
                                        _otpMode = false;
                                        _otpSent = false;
                                        _otpCode.clear();
                                      } else {
                                        _creatingAccount = !_creatingAccount;
                                      }
                                      _fullName.clear();
                                      _password.clear();
                                      _form.currentState?.reset();
                                      _step = null;
                                      _failed = false;
                                      _error = null;
                                      _notice = null;
                                    }),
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

  Widget _signInForm() {
    return AutofillGroup(
      child: Form(
        key: _form,
        // Check each field when the resident leaves it, not on every key.
        autovalidateMode: AutovalidateMode.onUnfocus,
        child: Column(
          children: [
            if (_creatingAccount && !_resettingPassword) ...[
              TextFormField(
                controller: _fullName,
                enabled: !_busy,
                decoration: const InputDecoration(
                  labelText: 'Full name',
                  hintText: 'Name shown to Barangay 10 neighbors',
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
            TextFormField(
              controller: _email,
              enabled: !_busy,
              readOnly: _otpMode && _otpSent,
              decoration: InputDecoration(
                labelText: 'Email',
                prefixIcon: const Icon(Icons.mail_outline),
                suffixIcon: ValueListenableBuilder(
                  valueListenable: _email,
                  builder: (context, value, _) => AnimatedSwitcher(
                    duration: HulamMotion.of(context, HulamMotion.medium),
                    transitionBuilder: (child, animation) =>
                        ScaleTransition(scale: animation, child: child),
                    child: _emailLooksValid(value.text)
                        ? Icon(
                            Icons.check_circle,
                            key: const ValueKey('valid'),
                            semanticLabel: 'Email looks valid',
                            color: HulamStatusColors.of(context)
                                .foreground[HulamTone.success],
                          )
                        : const SizedBox.shrink(key: ValueKey('empty')),
                  ),
                ),
              ),
              keyboardType: TextInputType.emailAddress,
              textInputAction: _resettingPassword || (_otpMode && !_otpSent)
                  ? TextInputAction.done
                  : TextInputAction.next,
              onFieldSubmitted: _resettingPassword || (_otpMode && !_otpSent)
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
            if (_otpMode && _otpSent) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _otpCode,
                enabled: !_busy,
                decoration: const InputDecoration(
                  labelText: '6-digit OTP code',
                  helperText: 'Check spam if you do not see the code.',
                  prefixIcon: Icon(Icons.pin_outlined),
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                autofillHints: const [AutofillHints.oneTimeCode],
                textInputAction: TextInputAction.done,
                validator: (value) {
                  final code = value?.trim() ?? '';
                  if (code.length != 6) {
                    return 'Enter the 6-digit code from your email.';
                  }
                  return null;
                },
                onFieldSubmitted: (_) => _submit(),
              ),
            ] else if (!_resettingPassword && !_otpMode) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _password,
                enabled: !_busy,
                decoration: InputDecoration(
                  labelText: 'Password',
                  prefixIcon: const Icon(Icons.lock_outline),
                  helperText: _creatingAccount
                      ? 'Use at least 6 characters.'
                      : null,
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
                autofillHints: [
                  _creatingAccount
                      ? AutofillHints.newPassword
                      : AutofillHints.password,
                ],
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Enter your password.';
                  }
                  if (_creatingAccount && value.length < 6) {
                    return 'Use at least 6 characters.';
                  }
                  return null;
                },
                onFieldSubmitted: (_) => _submit(),
              ),
            ],
          ],
        ),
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
