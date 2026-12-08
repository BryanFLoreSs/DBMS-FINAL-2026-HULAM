import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hulam/resident_borrowing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _transparentPng = <int>[
  137,
  80,
  78,
  71,
  13,
  10,
  26,
  10,
  0,
  0,
  0,
  13,
  73,
  72,
  68,
  82,
  0,
  0,
  0,
  1,
  0,
  0,
  0,
  1,
  8,
  6,
  0,
  0,
  0,
  31,
  21,
  196,
  137,
  0,
  0,
  0,
  11,
  73,
  68,
  65,
  84,
  120,
  156,
  99,
  96,
  0,
  2,
  0,
  0,
  5,
  0,
  1,
  122,
  94,
  171,
  63,
  0,
  0,
  0,
  0,
  73,
  69,
  78,
  68,
  174,
  66,
  96,
  130,
];

void main() {
  testWidgets(
    'Explore cards and product hero load signed cover photos from Storage',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 915);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final listPaths = <String>[];
      final signPaths = <String>[];

      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            switch (request.url.path) {
              case '/rest/v1/equipment_categories':
                return _jsonResponse(request, []);
              case '/rest/v1/rpc/search_equipment_listings':
                return _jsonResponse(request, [
                  {
                    'listing_id': 10,
                    'item_name': 'Cordless drill',
                    'description': '18V hammer drill with charger.',
                    'rental_rate': null,
                    'rate_unit': null,
                  },
                ]);
              case '/storage/v1/object/list/equipment-photos':
                final body = jsonDecode(request.body) as Map<String, dynamic>;
                listPaths.add('${body['prefix']}');
                return _jsonResponse(request, [
                  {'id': 'file-1', 'name': 'cover.jpg'},
                ]);
              case '/storage/v1/object/sign/equipment-photos/10/cover.jpg':
                signPaths.add(request.url.path);
                return _jsonResponse(request, {
                  'signedURL':
                      '/object/sign/equipment-photos/10/cover.jpg?token=abc',
                });
              default:
                throw StateError('Unexpected path: ${request.url.path}');
            }
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));
      // Fake image bytes never finish decoding here, so photos stay in their
      // loading skeleton. Reduced motion keeps that shimmer still so the
      // tree can settle.
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );

      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(
          MaterialApp(home: BrowseBorrowListings(client: client)),
        );
        await tester.pumpAndSettle();

        expect(listPaths, contains('10'));
        expect(
          signPaths,
          contains('/storage/v1/object/sign/equipment-photos/10/cover.jpg'),
        );
        final cardImage = tester.widget<Image>(find.byType(Image).first);
        final provider = cardImage.image as NetworkImage;
        expect(provider.url, contains('/equipment-photos/10/cover.jpg'));

        await tester.tap(find.text('View details'));
        await tester.pumpAndSettle();

        expect(find.byType(Image), findsWidgets);
      }, createHttpClient: (_) => _FakeImageHttpClient());
    },
  );

  testWidgets(
    'Explore cards fall back to placeholder icons when storage has no photos or fails',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 915);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'https://hulam.example.invalid',
          'sb_publishable_test',
          httpClient: MockClient((request) async {
            switch (request.url.path) {
              case '/rest/v1/equipment_categories':
                return _jsonResponse(request, []);
              case '/rest/v1/rpc/search_equipment_listings':
                return _jsonResponse(request, [
                  {
                    'listing_id': 21,
                    'item_name': 'Step ladder',
                    'description': 'Aluminum 6ft ladder.',
                    'rental_rate': null,
                    'rate_unit': null,
                  },
                  {
                    'listing_id': 22,
                    'item_name': 'Grass cutter',
                    'description': 'Brush cutter for yard work.',
                    'rental_rate': 150,
                    'rate_unit': 'day',
                  },
                ]);
              case '/storage/v1/object/list/equipment-photos':
                final body = jsonDecode(request.body) as Map<String, dynamic>;
                if (body['prefix'] == '22') {
                  return http.Response('Storage error', 500, request: request);
                }
                return _jsonResponse(request, []);
              default:
                throw StateError('Unexpected path: ${request.url.path}');
            }
          }),
        ),
      ))!;
      addTearDown(() => tester.runAsync(client.dispose));

      await tester.pumpWidget(
        MaterialApp(home: BrowseBorrowListings(client: client)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Step ladder'), findsOneWidget);
      expect(find.byIcon(Icons.stairs_outlined), findsOneWidget);
      expect(find.text('Grass cutter'), findsOneWidget);
      expect(find.byIcon(Icons.grass), findsOneWidget);
    },
  );
}

http.Response _jsonResponse(
  http.Request request,
  Object body, [
  int statusCode = 200,
]) => http.Response(
  jsonEncode(body),
  statusCode,
  headers: {'content-type': 'application/json'},
  request: request,
);

class _FakeImageHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Duration? connectionTimeout;

  @override
  Duration idleTimeout = const Duration(seconds: 15);

  @override
  int? maxConnectionsPerHost;

  @override
  String? userAgent;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _FakeHttpClientRequest();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientRequest implements HttpClientRequest {
  @override
  final HttpHeaders headers = _FakeHttpHeaders();

  @override
  Future<HttpClientResponse> close() async => _FakeHttpClientResponse();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpHeaders implements HttpHeaders {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  @override
  int get statusCode => HttpStatus.ok;

  @override
  int get contentLength => _transparentPng.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(_transparentPng).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
