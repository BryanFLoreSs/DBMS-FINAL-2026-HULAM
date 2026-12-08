import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/legal/legal_content.dart';
import 'package:hulam/resident_auth.dart';
import 'package:hulam/resident_theme.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('password recovery submits the email without a password', (
    tester,
  ) async {
    final emails = <String>[];
    final client = (await tester.runAsync(
      () async => SupabaseClient(
        'https://hulam.example.invalid',
        'sb_publishable_test',
      ),
    ))!;
    addTearDown(() => tester.runAsync(client.dispose));

    await tester.pumpWidget(
      MaterialApp(
        home: AuthScreen(
          auth: client.auth,
          session: null,
          sessionError: false,
          onResetPassword: (email) async => emails.add(email),
        ),
      ),
    );
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, 'Password'), findsNothing);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'resident@example.invalid',
    );
    await tester.tap(find.text('Send reset code'));
    await tester.pumpAndSettle();
    expect(emails, ['resident@example.invalid']);
    expect(find.textContaining('verification code'), findsWidgets);
    expect(find.text('Verify code'), findsOneWidget);
  });

  testWidgets('invalid credentials show an error and allow retrying', (
    tester,
  ) async {
    final attempts = <Uri>[];
    final client = (await tester.runAsync(
      () async => SupabaseClient(
        'https://hulam.example.invalid',
        'sb_publishable_test',
        httpClient: MockClient((request) async {
          attempts.add(request.url);
          return http.Response(
            jsonEncode({
              'code': 'invalid_credentials',
              'msg': 'Invalid login credentials',
            }),
            400,
            headers: {
              'content-type': 'application/json',
              'x-supabase-api-version': '2024-01-01',
            },
            request: request,
          );
        }),
      ),
    ))!;
    addTearDown(() => tester.runAsync(client.dispose));

    await tester.pumpWidget(
      MaterialApp(
        home: AuthScreen(auth: client.auth, session: null, sessionError: false),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'resident@example.invalid',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'incorrect-password',
    );

    final signIn = find.widgetWithText(FilledButton, 'Sign in');
    await tester.tap(signIn);
    await tester.pumpAndSettle();

    expect(attempts.single.path, '/auth/v1/token');
    expect(attempts.single.queryParameters['grant_type'], 'password');
    expect(find.text('The email or password is incorrect.'), findsOneWidget);
    // The progress bar shows which step failed instead of vanishing.
    expect(
      find.bySemanticsLabel('Stopped at: Signing in securely'),
      findsOneWidget,
    );
    expect(client.auth.currentSession, isNull);
    expect(tester.widget<FilledButton>(signIn).onPressed, isNotNull);

    await tester.tap(signIn);
    await tester.pumpAndSettle();
    expect(attempts, hasLength(2));
  });

  testWidgets(
    'signup without a session explains confirmation and existing sign-in',
    (tester) async {
      final requests = <http.Request>[];
      ImageSource? capturedSource;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          authOptions: const AuthClientOptions(
            authFlowType: AuthFlowType.implicit,
          ),
          httpClient: MockClient((request) async {
            requests.add(request);
            if (request.url.path == '/auth/v1/verify') {
              return http.Response(
                jsonEncode({
                  'access_token': 'header.payload.signature',
                  'token_type': 'bearer',
                  'expires_in': 3600,
                  'refresh_token': 'refresh-123',
                  'user': {
                    'id': '453831b0-1580-4efe-bd04-c8c43171c930',
                    'aud': 'authenticated',
                    'role': 'authenticated',
                    'email': 'resident@example.invalid',
                  },
                }),
                200,
                headers: {'content-type': 'application/json'},
                request: request,
              );
            }
            return http.Response(
              jsonEncode({
                'id': '453831b0-1580-4efe-bd04-c8c43171c930',
                'aud': 'authenticated',
                'email': 'resident@example.invalid',
                'created_at': '2026-11-15T00:00:00Z',
              }),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: AuthScreen(
            auth: client.auth,
            session: null,
            sessionError: false,
            pickIdImage: (source) async {
              capturedSource = source;
              return XFile.fromData(
                Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]),
                name: 'id_photo.jpg',
                mimeType: 'image/jpeg',
              );
            },
          ),
        ),
      );
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();

      // Step 1: Confirm password mismatch is caught locally.
      expect(find.text('Account'), findsOneWidget);
      expect(find.text('Email OTP'), findsOneWidget);
      expect(find.text('Valid ID'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email'),
        'resident@example.invalid',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        'StrongPass1!',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirm password'),
        'wrong-password',
      );
      final nextButton = find.widgetWithText(FilledButton, 'Next');
      await tester.ensureVisible(nextButton);
      await tester.tap(nextButton);
      await tester.pumpAndSettle();
      expect(find.text('Passwords do not match.'), findsOneWidget);
      expect(requests, isEmpty);

      // Matching confirm password submits signup and advances to Step 2 (OTP).
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirm password'),
        'StrongPass1!',
      );
      await acceptLegalAgreement(tester);
      await tester.ensureVisible(nextButton);
      await tester.tap(nextButton);
      await tester.pumpAndSettle();

      expect(requests.single.url.path, '/auth/v1/signup');
      expect(requests.single.method, 'POST');
      expect(
        jsonDecode(requests.single.body),
        containsPair('email', 'resident@example.invalid'),
      );
      expect(find.text('Verify your email'), findsOneWidget);
      expect(find.text('Resend in 60s'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Previous'), findsOneWidget);

      // Step 2: Verify 6-digit OTP advances to Step 3 (Valid ID camera upload).
      await tester.enterText(
        find.widgetWithText(TextFormField, '6-digit OTP code'),
        '654321',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Next'));
      await tester.pumpAndSettle();

      expect(requests, hasLength(2));
      expect(requests.last.url.path, '/auth/v1/verify');
      expect(find.text('Upload a valid ID'), findsOneWidget);

      // Step 3: Open camera picks low-MB image and shows preview size.
      await tester.tap(find.text('Open camera'));
      await tester.pumpAndSettle();
      expect(capturedSource, ImageSource.camera);
      expect(find.textContaining('Low MB'), findsOneWidget);

      final finishButton = find.widgetWithText(FilledButton, 'Finish & upload');
      await tester.ensureVisible(finishButton);
      await tester.tap(finishButton);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
    },
  );

  testWidgets('an incomplete email is caught before any network request', (
    tester,
  ) async {
    final attempts = <Uri>[];
    final client = (await tester.runAsync(
      () async => SupabaseClient(
        'https://hulam.example.invalid',
        'sb_publishable_test',
        httpClient: MockClient((request) async {
          attempts.add(request.url);
          return http.Response('{}', 500, request: request);
        }),
      ),
    ))!;
    addTearDown(() => tester.runAsync(client.dispose));

    await tester.pumpWidget(
      MaterialApp(
        home: AuthScreen(auth: client.auth, session: null, sessionError: false),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'resident',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'some-password',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(
      find.text('Enter a full email address, like name@example.com.'),
      findsOneWidget,
    );
    expect(attempts, isEmpty);
  });

  testWidgets('signup passes full_name metadata when provided', (tester) async {
    final requests = <http.Request>[];
    final client = (await tester.runAsync(
      () async => SupabaseClient(
        'https://hulam.example.invalid',
        'sb_publishable_test',
        authOptions: const AuthClientOptions(
          authFlowType: AuthFlowType.implicit,
        ),
        httpClient: MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode({
              'id': '453831b0-1580-4efe-bd04-c8c43171c930',
              'aud': 'authenticated',
              'email': 'marco@example.invalid',
              'created_at': '2026-11-25T00:00:00Z',
            }),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      ),
    ))!;
    addTearDown(() => tester.runAsync(client.dispose));

    await tester.pumpWidget(
      MaterialApp(
        home: AuthScreen(auth: client.auth, session: null, sessionError: false),
      ),
    );
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Full name'),
      'Marco Reyes',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'marco@example.invalid',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'StrongPass1!',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Confirm password'),
      'StrongPass1!',
    );
    final nextButton = find.widgetWithText(FilledButton, 'Next');
    await tester.ensureVisible(nextButton);
    await tester.tap(nextButton);
    await tester.pumpAndSettle();

    // Sign-up is blocked until the Privacy Policy and Terms are accepted.
    expect(requests, isEmpty);
    expect(
      find.text('Agree to the Privacy Policy and Terms to create an account.'),
      findsOneWidget,
    );

    await acceptLegalAgreement(tester);
    await tester.ensureVisible(nextButton);
    await tester.tap(nextButton);
    await tester.pumpAndSettle();

    expect(requests.single.url.path, '/auth/v1/signup');
    final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
    expect(body['email'], 'marco@example.invalid');
    expect(body['data'], containsPair('full_name', 'Marco Reyes'));
    expect(body['data'], containsPair('legal_version', legalVersion));
    expect(body['data'], contains('legal_accepted_at'));
  });

  testWidgets('signup detects already-registered email and stays on Step 1', (
    tester,
  ) async {
    final client = (await tester.runAsync(
      () async => SupabaseClient(
        'https://hulam.example.invalid',
        'sb_publishable_test',
        authOptions: const AuthClientOptions(
          authFlowType: AuthFlowType.implicit,
        ),
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({
              'id': '453831b0-1580-4efe-bd04-c8c43171c930',
              'aud': 'authenticated',
              'email': 'existing@example.invalid',
              'created_at': '2026-11-15T00:00:00Z',
              'identities': <dynamic>[],
            }),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      ),
    ))!;
    addTearDown(() => tester.runAsync(client.dispose));

    await tester.pumpWidget(
      MaterialApp(
        theme: residentTheme(),
        home: AuthScreen(auth: client.auth, session: null, sessionError: false),
      ),
    );
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'existing@example.invalid',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'StrongPass1!',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Confirm password'),
      'StrongPass1!',
    );
    await acceptLegalAgreement(tester);
    final nextButton = find.widgetWithText(FilledButton, 'Next');
    await tester.ensureVisible(nextButton);
    await tester.tap(nextButton);
    await tester.pumpAndSettle();

    expect(
      find.text(
        'This email is already registered. Go back to sign in with your password or Email OTP instead. (user_already_exists)',
      ),
      findsOneWidget,
    );
    expect(find.text('Verify your email'), findsNothing);
    expect(find.text('Resend in 60s'), findsNothing);
  });

  testWidgets(
    'Email OTP supports resend code, change email, digit-only 6-char formatting, and verification',
    (tester) async {
      final requests = <http.Request>[];
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          authOptions: const AuthClientOptions(
            authFlowType: AuthFlowType.implicit,
          ),
          httpClient: MockClient((request) async {
            requests.add(request);
            if (request.url.path == '/auth/v1/otp') {
              return http.Response(
                jsonEncode({}),
                200,
                headers: {'content-type': 'application/json'},
                request: request,
              );
            }
            if (request.url.path == '/auth/v1/verify') {
              return http.Response(
                jsonEncode({
                  'access_token': 'header.payload.signature',
                  'token_type': 'bearer',
                  'expires_in': 3600,
                  'refresh_token': 'refresh-123',
                  'user': {
                    'id': '453831b0-1580-4efe-bd04-c8c43171c930',
                    'aud': 'authenticated',
                    'role': 'authenticated',
                    'email': 'ana@example.invalid',
                  },
                }),
                200,
                headers: {'content-type': 'application/json'},
                request: request,
              );
            }
            return http.Response('{}', 404, request: request);
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: AuthScreen(
            auth: client.auth,
            session: null,
            sessionError: false,
          ),
        ),
      );

      await tester.tap(find.text('Email OTP'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email'),
        'typo@example.invalid',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Send OTP code'));
      await tester.pumpAndSettle();

      expect(requests, hasLength(1));
      expect(requests.last.url.path, '/auth/v1/otp');
      expect(
        find.textContaining(
          'We sent a 6-digit OTP code to typo@example.invalid',
        ),
        findsOneWidget,
      );
      expect(find.text('Resend in 60s'), findsOneWidget);
      expect(find.text('Change email'), findsOneWidget);

      // Tapping while in 60s cooldown must not fire a second OTP request.
      await tester.tap(find.text('Resend in 60s'));
      await tester.pump();
      expect(requests, hasLength(1));

      // After 60 seconds, Resend code re-enables.
      await tester.pump(const Duration(seconds: 60));
      expect(find.text('Resend code'), findsOneWidget);

      await tester.tap(find.text('Resend code'));
      await tester.pumpAndSettle();

      expect(requests, hasLength(2));
      expect(requests.last.url.path, '/auth/v1/otp');
      expect(find.text('Resend in 60s'), findsOneWidget);
      expect(
        find.textContaining(
          'We sent a new 6-digit OTP code to typo@example.invalid',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Change email'));
      await tester.pumpAndSettle();

      expect(
        find.widgetWithText(FilledButton, 'Send OTP code'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(TextFormField, '6-digit OTP code'),
        findsNothing,
      );

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email'),
        'ana@example.invalid',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Send OTP code'));
      await tester.pumpAndSettle();

      expect(requests, hasLength(3));
      await tester.enterText(
        find.widgetWithText(TextFormField, '6-digit OTP code'),
        '12a34b5678',
      );
      await tester.pump();
      final otpField = tester.widget<TextFormField>(
        find.widgetWithText(TextFormField, '6-digit OTP code'),
      );
      expect(otpField.controller!.text, '123456');

      await tester.tap(find.widgetWithText(FilledButton, 'Verify OTP'));
      await tester.pump(const Duration(milliseconds: 950));
      await tester.pumpAndSettle();

      expect(requests, hasLength(4));
      expect(requests.last.url.path, '/auth/v1/verify');
      expect(jsonDecode(requests.last.body), containsPair('token', '123456'));
    },
  );

  testWidgets('Email OTP rate-limit error shows clear message and error code', (
    tester,
  ) async {
    final client = (await tester.runAsync(
      () async => SupabaseClient(
        'https://hulam.example.invalid',
        'sb_publishable_test',
        authOptions: const AuthClientOptions(
          authFlowType: AuthFlowType.implicit,
        ),
        httpClient: MockClient((request) async {
          return http.Response(
            jsonEncode({
              'code': 'over_email_send_rate_limit',
              'error_code': 'over_email_send_rate_limit',
              'msg': 'email rate limit exceeded',
            }),
            429,
            headers: {
              'content-type': 'application/json',
              'x-supabase-api-version': '2024-01-01',
            },
            request: request,
          );
        }),
      ),
    ))!;
    addTearDown(() => tester.runAsync(client.dispose));

    await tester.pumpWidget(
      MaterialApp(
        theme: residentTheme(),
        home: AuthScreen(auth: client.auth, session: null, sessionError: false),
      ),
    );

    await tester.tap(find.text('Email OTP'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'ana@example.invalid',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Send OTP code'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'You are sending requests too quickly. Please wait 1 minute before trying again. (over_email_send_rate_limit)',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'AuthScreen stacks OAuth buttons and preserves >=48dp touch targets at 1.6x text scale',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: AuthScreen(
            auth: client.auth,
            session: null,
            sessionError: false,
            onResetPassword: (_) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final google = find.widgetWithText(OutlinedButton, 'Google');
      final facebook = find.widgetWithText(OutlinedButton, 'Facebook');
      expect(google, findsOneWidget);
      expect(facebook, findsOneWidget);

      final googleRect = tester.getRect(google);
      final facebookRect = tester.getRect(facebook);
      expect(googleRect.height, greaterThanOrEqualTo(48));
      expect(facebookRect.height, greaterThanOrEqualTo(48));
      expect(facebookRect.top, greaterThan(googleRect.bottom));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'signup password strength bar stays visible, turns red on weak or name/email patterns, and turns green when strong',
    (tester) async {
      final requests = <http.Request>[];
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            requests.add(request);
            return http.Response('{}', 500, request: request);
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: AuthScreen(
            auth: client.auth,
            session: null,
            sessionError: false,
          ),
        ),
      );
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();

      // Always visible before typing, with requirements shown upfront.
      final barFinder = find.byKey(const ValueKey('password_strength_bar'));
      expect(barFinder, findsOneWidget);
      expect(find.text('Password strength'), findsOneWidget);
      expect(find.text('At least 8 characters'), findsOneWidget);
      expect(find.text('At least one capital letter (A–Z)'), findsOneWidget);
      expect(find.text('Number (0–9)'), findsOneWidget);
      expect(find.text('Valid symbol like ( ) ! @ # \$'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Full name'),
        'Bryan Flores',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email'),
        'bryan.flores@example.invalid',
      );

      // Weak password turns the progress bar red and blocks submission.
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        'weak',
      );
      await tester.pumpAndSettle();
      expect(find.text('Weak'), findsOneWidget);
      final weakBar = tester.widget<LinearProgressIndicator>(barFinder);
      expect(
        weakBar.color,
        HulamStatusColors.light.foreground[HulamTone.danger],
      );

      // Password containing a name or email pattern turns red with clear warning.
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        'Bryan123!',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirm password'),
        'Bryan123!',
      );
      await tester.pumpAndSettle();
      expect(find.text('Avoid email or name'), findsOneWidget);
      expect(
        find.text(
          'Do not include your name or email address in your password.',
        ),
        findsAtLeastNWidgets(1),
      );
      final personalBar = tester.widget<LinearProgressIndicator>(barFinder);
      expect(
        personalBar.color,
        HulamStatusColors.light.foreground[HulamTone.danger],
      );

      final nextButton = find.widgetWithText(FilledButton, 'Next');
      await tester.ensureVisible(nextButton);
      await tester.tap(nextButton);
      await tester.pumpAndSettle();
      expect(requests, isEmpty);

      // Strong password without personal patterns turns green.
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        'K9#mP2vQ!',
      );
      await tester.pumpAndSettle();
      expect(find.text('Strong'), findsOneWidget);
      final strongBar = tester.widget<LinearProgressIndicator>(barFinder);
      expect(
        strongBar.color,
        HulamStatusColors.light.foreground[HulamTone.success],
      );
    },
  );
}

/// Ticks the sign-up "I agree" checkbox for the Privacy Policy and Terms.
Future<void> acceptLegalAgreement(WidgetTester tester) async {
  final checkbox = find.byKey(const ValueKey('legal_agreement_checkbox'));
  await tester.ensureVisible(checkbox);
  await tester.tap(checkbox);
  await tester.pumpAndSettle();
}
