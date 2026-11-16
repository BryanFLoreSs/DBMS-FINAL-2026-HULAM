import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/main.dart';
import 'package:hulam/resident_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('resident sign-out clears the session and shows sign in', (
    tester,
  ) async {
    const email = 'resident@example.invalid';
    final expiration = DateTime.now().add(const Duration(hours: 1));
    String segment(Object value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    final token =
        '${segment({'alg': 'HS256'})}.'
        '${segment({'exp': expiration.millisecondsSinceEpoch ~/ 1000})}.'
        'test';
    final logoutScopes = <String?>[];
    final client = (await tester.runAsync(() async {
      final client = SupabaseClient(
        'https://hulam.example.invalid',
        'sb_publishable_test',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          if (request.url.path == '/auth/v1/logout') {
            logoutScopes.add(request.url.queryParameters['scope']);
            return http.Response('', 204, request: request);
          }
          final body = switch (request.url.path) {
            '/auth/v1/token' => {
              'access_token': token,
              'refresh_token': 'fixture-refresh-token',
              'token_type': 'bearer',
              'user': {
                'id': '453831b0-1580-4efe-bd04-c8c43171c930',
                'aud': 'authenticated',
                'email': email,
                'created_at': '2026-11-16T00:00:00Z',
              },
            },
            '/rest/v1/user_accounts' => [
              {'user_id': 42},
            ],
            '/rest/v1/equipment_listings' => [],
            _ => throw StateError(
              'Unexpected request path: ${request.url.path}',
            ),
          };
          return http.Response(
            jsonEncode(body),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      await client.auth.signInWithPassword(
        email: email,
        password: 'fixture-password',
      );
      return client;
    }))!;
    addTearDown(() => tester.runAsync(client.dispose));

    await tester.pumpWidget(HulamApp(client: client, preview: false));
    await tester.pumpAndSettle();
    expect(find.text('My listings'), findsOneWidget);
    expect(client.auth.currentSession, isNotNull);

    await tester.tap(find.widgetWithText(TextButton, 'Sign out'));
    await tester.pumpAndSettle();

    expect(logoutScopes, ['local']);
    expect(client.auth.currentSession, isNull);
    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
    expect(find.text('My listings'), findsNothing);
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
}
