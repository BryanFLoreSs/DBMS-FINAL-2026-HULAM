import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/resident_auth.dart';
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
    await tester.tap(find.text('Send reset link'));
    await tester.pumpAndSettle();
    expect(emails, ['resident@example.invalid']);
    expect(find.textContaining('open the reset link'), findsOneWidget);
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
          home: AuthScreen(
            auth: client.auth,
            session: null,
            sessionError: false,
          ),
        ),
      );
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email'),
        'resident@example.invalid',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'),
        'test-password',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle();

      expect(requests.single.url.path, '/auth/v1/signup');
      expect(requests.single.method, 'POST');
      expect(
        jsonDecode(requests.single.body),
        containsPair('email', 'resident@example.invalid'),
      );
      expect(
        find.text(
          "If you receive a confirmation email, open the link before signing in. "
          "Already confirmed your email? Sign in with your existing password.",
        ),
        findsOneWidget,
      );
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
      'test-password',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await tester.pumpAndSettle();

    expect(requests.single.url.path, '/auth/v1/signup');
    final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
    expect(body['email'], 'marco@example.invalid');
    expect(body['data'], containsPair('full_name', 'Marco Reyes'));
  });

  testWidgets(
    'Email OTP flow supports sending, resending, changing email, and verifying',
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
            if (request.url.path.endsWith('/auth/v1/otp')) {
              return http.Response(
                jsonEncode({}),
                200,
                headers: {'content-type': 'application/json'},
                request: request,
              );
            }
            if (request.url.path.endsWith('/auth/v1/verify')) {
              final payload = jsonDecode(request.body) as Map<String, dynamic>;
              if (payload['token'] == '000000') {
                return http.Response(
                  jsonEncode({
                    'code': 'otp_expired',
                    'msg': 'Token has expired or is invalid',
                  }),
                  403,
                  headers: {
                    'content-type': 'application/json',
                    'x-supabase-api-version': '2024-01-01',
                  },
                  request: request,
                );
              }
              return http.Response(
                jsonEncode({
                  'access_token': 'header.payload.signature',
                  'token_type': 'bearer',
                  'expires_in': 3600,
                  'refresh_token': 'refresh-token',
                  'user': {
                    'id': '453831b0-1580-4efe-bd04-c8c43171c930',
                    'aud': 'authenticated',
                    'email': 'resident@example.invalid',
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
          home: AuthScreen(
            auth: client.auth,
            session: null,
            sessionError: false,
          ),
        ),
      );

      await tester.tap(find.text('Email OTP'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in with Email OTP'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email'),
        'resident@example.invalid',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Send OTP code'));
      await tester.pumpAndSettle();

      expect(
        requests.where((r) => r.url.path.endsWith('/auth/v1/otp')),
        hasLength(1),
      );
      expect(find.text('Enter OTP code'), findsOneWidget);
      expect(find.text('Resend code'), findsOneWidget);
      expect(find.text('Change email'), findsOneWidget);

      // Email field is locked while waiting for OTP verification.
      final emailField = tester.widget<TextFormField>(
        find.widgetWithText(TextFormField, 'Email'),
      );
      expect(emailField.enabled, isFalse);

      // Resending sends another OTP request and updates notice.
      await tester.tap(find.text('Resend code'));
      await tester.pumpAndSettle();
      expect(
        requests.where((r) => r.url.path.endsWith('/auth/v1/otp')),
        hasLength(2),
      );
      expect(
        find.textContaining('Sent a fresh 6-digit OTP code'),
        findsOneWidget,
      );

      // Expired/wrong OTP shows actionable message.
      await tester.enterText(
        find.widgetWithText(TextFormField, '6-digit OTP code'),
        '000000',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Verify OTP'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'That OTP code has expired. Tap Resend code to get a new one.',
        ),
        findsOneWidget,
      );

      // Change email unlocks email input and returns to step 1 of OTP.
      await tester.tap(find.text('Change email'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in with Email OTP'), findsOneWidget);
      final unlockedEmailField = tester.widget<TextFormField>(
        find.widgetWithText(TextFormField, 'Email'),
      );
      expect(unlockedEmailField.enabled, isTrue);
    },
  );

  testWidgets('AuthScreen stacks OAuth buttons cleanly at 1.8x text scale', (
    tester,
  ) async {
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
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.8)),
          child: child!,
        ),
        home: AuthScreen(auth: client.auth, session: null, sessionError: false),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
    expect(find.text('Google'), findsOneWidget);
    expect(find.text('Facebook'), findsOneWidget);
    expect(find.text('Create an account'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
