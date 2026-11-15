import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'resident_app_bar.dart';
import 'resident_owner_listings.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    required this.auth,
    required this.session,
    required this.sessionError,
    this.listingsClient,
  });

  final GoTrueClient? auth;
  final Session? session;
  final bool sessionError;
  final SupabaseClient? listingsClient;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  static const _androidCallback = 'com.hulam.hulam://auth-callback/';
  static const _googleEnabled = bool.fromEnvironment('HULAM_GOOGLE_SIGN_IN');
  static const _facebookEnabled = bool.fromEnvironment(
    'HULAM_FACEBOOK_SIGN_IN',
  );
  static final _isAndroid =
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _hidePassword = true;
  bool _creatingAccount = false;
  String? _error;
  String? _notice;

  Future<void> _signInWithProvider(OAuthProvider provider, String name) async {
    final auth = widget.auth;
    if (_busy || auth == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final opened = await auth.signInWithOAuth(
        provider,
        redirectTo: _androidCallback,
        authScreenLaunchMode: LaunchMode.externalApplication,
      );
      if (!opened && mounted) {
        setState(() => _error = 'Could not open $name sign-in.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not start $name sign-in. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final auth = widget.auth;
    if (_busy || auth == null) return;
    final signingIn = widget.session == null || widget.session!.isExpired;
    final signingUp = signingIn && _creatingAccount;
    if (signingIn && !_form.currentState!.validate()) return;

    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });

    try {
      if (signingUp) {
        final response = await auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
        );
        if (!mounted) return;
        _password.clear();
        setState(() {
          _creatingAccount = false;
          if (response.session == null) {
            _notice = 'Check your email for a confirmation link, then sign in.';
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
      } else {
        await auth.signOut(scope: SignOutScope.local);
      }
    } on AuthException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = switch (error.code) {
          'invalid_credentials' => 'The email or password is incorrect.',
          'email_not_confirmed' => 'Confirm your email before signing in.',
          'signup_disabled' => 'Account creation is unavailable right now.',
          'weak_password' => 'Choose a stronger password and try again.',
          _ when signingUp => 'Could not create your account. Try again.',
          _ =>
            signingIn
                ? 'Sign-in failed. Try again.'
                : 'Sign-out failed. Try again.',
        };
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Check your connection and try again.');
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
    if (session != null && listingsClient != null) {
      return ResidentOwnerListings(
        key: ValueKey(session.user.id),
        client: listingsClient,
        userId: session.user.id,
        signingOut: _busy,
        onSignOut: _submit,
        error: error,
      );
    }
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: ResidentBrandMark(),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'HULAM',
                    style: theme.textTheme.headlineLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 28),
                  if (session == null) ...[
                    Text(
                      _creatingAccount ? 'Create an account' : 'Sign in',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 16),
                    _signInForm(),
                  ] else
                    Text('Signed in as ${session.user.email ?? 'HULAM user'}'),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          error,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ),
                  if (!configured)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        'Connect Supabase to enable sign-in.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  if (_notice case final notice?)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Semantics(liveRegion: true, child: Text(notice)),
                    ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _busy || !configured ? null : _submit,
                    child: Text(
                      session == null
                          ? (_creatingAccount
                                ? (_busy
                                      ? 'Creating account…'
                                      : 'Create account')
                                : (_busy ? 'Signing in…' : 'Sign in'))
                          : (_busy ? 'Signing out…' : 'Sign out'),
                    ),
                  ),
                  if (session == null && configured)
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _creatingAccount = !_creatingAccount;
                              _password.clear();
                              _form.currentState?.reset();
                              _error = null;
                              _notice = null;
                            }),
                      child: Text(
                        _creatingAccount
                            ? 'Back to sign in'
                            : 'Create an account',
                      ),
                    ),
                  if (session == null && configured && _isAndroid) ...[
                    if (_googleEnabled)
                      OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => _signInWithProvider(
                                OAuthProvider.google,
                                'Google',
                              ),
                        child: const Text('Continue with Google'),
                      ),
                    if (_facebookEnabled)
                      OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => _signInWithProvider(
                                OAuthProvider.facebook,
                                'Facebook',
                              ),
                        child: const Text('Continue with Facebook'),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _signInForm() {
    return AutofillGroup(
      child: Form(
        key: _form,
        child: Column(
          children: [
            TextFormField(
              controller: _email,
              enabled: !_busy,
              decoration: const InputDecoration(labelText: 'Email'),
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.username],
              validator: (value) => value == null || !value.trim().contains('@')
                  ? 'Enter your email address.'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _password,
              enabled: !_busy,
              decoration: InputDecoration(
                labelText: 'Password',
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
              validator: (value) => value == null || value.isEmpty
                  ? 'Enter your password.'
                  : null,
              onFieldSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
    );
  }
}
