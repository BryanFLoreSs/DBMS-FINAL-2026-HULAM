import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hulam/app_telemetry.dart';

void main() {
  setUp(() {
    AppTelemetry.resetForTest();
  });

  test('unauthenticated / null sender is a silent no-op', () async {
    AppTelemetry.configureSender(null);
    await AppTelemetry.reportError('explore_load', Exception('boom'));
    final value = await AppTelemetry.measure('ping', () async => 42);
    expect(value, 42);
  });

  test(
    'throttles duplicate errors within 60s and allows distinct errors',
    () async {
      final sent = <Map<String, dynamic>>[];
      AppTelemetry.configureSender((params) async {
        sent.add(params);
      });

      await AppTelemetry.reportError('catalog_load', Exception('timeout'));
      await AppTelemetry.reportError('catalog_load', Exception('timeout'));
      await AppTelemetry.reportError('booking_submit', Exception('timeout'));

      expect(sent.length, 2);
      expect(sent[0]['p_source'], 'mobile_flutter');
      expect(sent[0]['p_event_type'], 'error');
      expect(sent[0]['p_name'], 'catalog_load');
      expect(sent[1]['p_name'], 'booking_submit');
    },
  );

  test(
    'truncates long error messages to 500 chars and swallows sender errors',
    () async {
      final sent = <Map<String, dynamic>>[];
      AppTelemetry.configureSender((params) async {
        sent.add(params);
        throw StateError('network offline');
      });

      final longMessage = 'x' * 700;
      await AppTelemetry.reportError('long_op', Exception(longMessage));

      expect(sent.length, 1);
      expect(
        (sent.first['p_error_message'] as String).length,
        lessThanOrEqualTo(500),
      );

      final result = await AppTelemetry.measure(
        'measured_op',
        () async => 'ok',
      );
      expect(result, 'ok');
    },
  );

  test(
    'measure rethrows action errors while still reporting telemetry safely',
    () async {
      final sent = <Map<String, dynamic>>[];
      AppTelemetry.configureSender((params) async {
        sent.add(params);
      });

      await expectLater(
        AppTelemetry.measure<void>('failing_op', () async {
          throw ArgumentError('bad input');
        }),
        throwsArgumentError,
      );

      expect(sent.length, 1);
      expect(sent.first['p_event_type'], 'error');
      expect(sent.first['p_name'], 'failing_op');
    },
  );

  test(
    'measure returns immediately without waiting for slow/offline telemetry',
    () async {
      final neverCompletes = Completer<void>();
      AppTelemetry.configureSender((_) => neverCompletes.future);

      final result = await AppTelemetry.measure(
        'fast_op',
        () async => 'done',
      ).timeout(const Duration(milliseconds: 200));

      expect(result, 'done');
    },
  );
}
