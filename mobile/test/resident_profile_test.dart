import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/legal/legal_content.dart';
import 'package:hulam/legal/legal_document_screen.dart';
import 'package:hulam/resident_borrower_indicators.dart';
import 'package:hulam/resident_profile.dart';
import 'package:hulam/resident_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

http.Response _jsonResponse(
  http.Request request,
  Object? body, {
  int statusCode = 200,
}) => http.Response(
  jsonEncode(body),
  statusCode,
  headers: {'content-type': 'application/json'},
  request: request,
);

void main() {
  testWidgets(
    'ResidentProfileTab edits display name, validates input, and notifies parent',
    (tester) async {
      final rpcPayloads = <Object?>[];
      String currentFullName = 'Juan Dela Cruz';
      String? notifiedName;

      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            switch (request.url.path) {
              case '/rest/v1/user_accounts':
                return _jsonResponse(request, {
                  'user_id': 42,
                  'full_name': currentFullName,
                  'avatar_path': null,
                });
              case '/rest/v1/rpc/get_borrower_rating_summary':
              case '/rest/v1/equipment_listings':
              case '/rest/v1/equipment_requests':
              case '/rest/v1/rpc/get_my_wallet_summary':
                return _jsonResponse(request, []);
              case '/rest/v1/rpc/update_my_display_name':
                final body = jsonDecode(request.body) as Map<String, dynamic>;
                rpcPayloads.add(body);
                currentFullName = body['new_full_name'] as String;
                return _jsonResponse(request, currentFullName);
              case '/auth/v1/user':
                return _jsonResponse(request, {
                  'id': 'auth-42',
                  'email': 'juan@example.invalid',
                });
              default:
                return _jsonResponse(request, []);
            }
          }),
        ),
      ))!;
      addTearDown(client.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: residentTheme(),
          home: ResidentProfileTab(
            client: client,
            authUserId: 'auth-42',
            verificationStatus: 'verified',
            hasIdDocument: true,
            signingOut: false,
            onSignOut: () {},
            onNavigateTab: (_) {},
            onDisplayNameChanged: (name) => notifiedName = name,
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Juan Dela Cruz'), findsOneWidget);

      await tester.tap(find.byTooltip('Edit display name'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField), 'A');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(
        find.text('Display name must be at least 2 characters.'),
        findsOneWidget,
      );
      expect(rpcPayloads, isEmpty);

      await tester.enterText(find.byType(TextFormField), '  Maria   Clara  ');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(rpcPayloads, [
        {'new_full_name': 'Maria Clara'},
      ]);
      expect(find.text('Maria Clara'), findsOneWidget);
      expect(notifiedName, 'Maria Clara');
      expect(find.text('Display name updated.'), findsOneWidget);
    },
  );

  testWidgets('Profile opens the Privacy Policy and Terms readers', (
    tester,
  ) async {
    final client = (await tester.runAsync(
      () async => SupabaseClient(
        'https://hulam.example.invalid',
        'sb_publishable_test',
        httpClient: MockClient((request) async => _jsonResponse(request, [])),
      ),
    ))!;
    addTearDown(client.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: residentTheme(),
        home: ResidentProfileTab(
          client: client,
          authUserId: 'auth-42',
          verificationStatus: 'verified',
          hasIdDocument: true,
          signingOut: false,
          onSignOut: () {},
          onNavigateTab: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (final document in [privacyPolicy, termsAndConditions]) {
      final entry = find.widgetWithText(ListTile, document.title);
      await tester.scrollUntilVisible(
        entry,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(entry);
      await tester.pumpAndSettle();

      expect(find.byType(LegalDocumentScreen), findsOneWidget);
      expect(find.text(document.sections.first.heading), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
    'ResidentProfileTab preserves avatar_path across reload and fallback errors',
    (tester) async {
      final selectQueries = <String?>[];
      var failAvatarSelect = false;

      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            switch (request.url.path) {
              case '/rest/v1/user_accounts':
                final select = request.url.queryParameters['select'];
                selectQueries.add(select);
                if (failAvatarSelect &&
                    (select?.contains('avatar_path') ?? false)) {
                  return _jsonResponse(request, {
                    'code': '42501',
                    'message': 'permission denied for table user_accounts',
                  }, statusCode: 403);
                }
                return _jsonResponse(request, {
                  'user_id': 42,
                  'full_name': 'Juan Dela Cruz',
                  if (select?.contains('avatar_path') ?? false)
                    'avatar_path': '42/avatar_1.webp',
                });
              case '/rest/v1/rpc/get_borrower_rating_summary':
              case '/rest/v1/equipment_listings':
              case '/rest/v1/equipment_requests':
              case '/rest/v1/rpc/get_my_wallet_summary':
                return _jsonResponse(request, []);
              case '/storage/v1/object/sign/profile-avatars/42/avatar_1.webp':
                return _jsonResponse(request, {
                  'signedURL': '/object/sign/profile-avatars/42/avatar_1.webp?token=test',
                });
              default:
                return _jsonResponse(request, []);
            }
          }),
        ),
      ))!;
      addTearDown(client.dispose);

      Widget buildTab(int refreshToken) => MaterialApp(
        theme: residentTheme(),
        home: ResidentProfileTab(
          client: client,
          authUserId: 'auth-42',
          verificationStatus: 'verified',
          hasIdDocument: true,
          signingOut: false,
          onSignOut: () {},
          onNavigateTab: (_) {},
          refreshToken: refreshToken,
        ),
      );

      await tester.pumpWidget(buildTab(0));
      await tester.pumpAndSettle();

      expect(
        selectQueries.any((s) => s != null && s.contains('avatar_path')),
        isTrue,
      );
      var avatar = tester.widget<BorrowerAvatar>(find.byType(BorrowerAvatar));
      expect(avatar.avatarPath, '42/avatar_1.webp');

      // Simulate reload with avatar_path readable.
      await tester.pumpWidget(buildTab(1));
      await tester.pumpAndSettle();

      avatar = tester.widget<BorrowerAvatar>(find.byType(BorrowerAvatar));
      expect(avatar.avatarPath, '42/avatar_1.webp');

      // Simulate reload where avatar_path select falls back (403): preserve in-memory path.
      failAvatarSelect = true;
      await tester.pumpWidget(buildTab(2));
      await tester.pumpAndSettle();

      avatar = tester.widget<BorrowerAvatar>(find.byType(BorrowerAvatar));
      expect(avatar.avatarPath, '42/avatar_1.webp');
    },
  );
}
