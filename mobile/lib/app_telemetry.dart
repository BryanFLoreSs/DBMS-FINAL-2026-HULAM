import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef TelemetrySender = Future<void> Function(Map<String, dynamic> params);

/// Lightweight, non-blocking client telemetry reporter for HULAM mobile.
/// Sends sanitized errors and API timings to `public.log_app_telemetry`.
class AppTelemetry {
  AppTelemetry._();

  static const _dedupWindow = Duration(seconds: 60);
  static const _maxMessageLen = 500;
  static const _maxNameLen = 120;
  static const _maxStatusLen = 32;

  static TelemetrySender? _sender;
  static final Map<String, DateTime> _recentFingerprints = {};
  static bool _installed = false;

  /// Installs global Flutter error hooks backed by [client].
  /// Safe to call with a null client (preview mode).
  static void install(SupabaseClient? client) {
    if (client == null) {
      _sender = null;
    } else {
      _sender = (params) async {
        if (client.auth.currentSession == null) return;
        await client.rpc('log_app_telemetry', params: params);
      };
    }

    if (_installed) return;
    _installed = true;

    final previousFlutterError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      unawaited(
        reportError(
          'flutter.error',
          details.exception,
          metadata: {'library': details.library ?? 'unknown'},
        ),
      );
      if (previousFlutterError != null) {
        previousFlutterError(details);
      } else {
        FlutterError.presentError(details);
      }
    };

    final previousPlatformError = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      unawaited(reportError('platform.error', error));
      if (previousPlatformError != null) {
        return previousPlatformError(error, stack);
      }
      return false;
    };
  }

  /// Overrides the RPC sender in unit tests.
  @visibleForTesting
  static void configureSender(TelemetrySender? sender) {
    _sender = sender;
  }

  /// Clears deduplication state and sender for tests.
  @visibleForTesting
  static void resetForTest() {
    _sender = null;
    _recentFingerprints.clear();
  }

  static String _truncate(String value, int maxLen) {
    final trimmed = value.trim();
    return trimmed.length <= maxLen ? trimmed : trimmed.substring(0, maxLen);
  }

  static bool _shouldThrottle(String fingerprint) {
    final now = DateTime.now();
    final last = _recentFingerprints[fingerprint];
    if (last != null && now.difference(last) < _dedupWindow) {
      return true;
    }
    _recentFingerprints[fingerprint] = now;
    if (_recentFingerprints.length > 100) {
      _recentFingerprints.remove(_recentFingerprints.keys.first);
    }
    return false;
  }

  static Future<void> _send(Map<String, dynamic> params) async {
    final sender = _sender;
    if (sender == null) return;
    try {
      await sender(params);
    } catch (_) {
      // Telemetry must never disrupt resident UX.
    }
  }

  /// Reports a sanitized error event to Supabase telemetry.
  static Future<void> reportError(
    String name,
    Object error, {
    String? statusCode,
    Map<String, dynamic>? metadata,
  }) async {
    try {
      final trimmedName = name.trim();
      final safeName = _truncate(
        trimmedName.isEmpty ? 'mobile_error' : trimmedName,
        _maxNameLen,
      );
      final safeMsg = _truncate(error.toString(), _maxMessageLen);
      final fingerprint = '$safeName:$safeMsg';
      if (_shouldThrottle(fingerprint)) return;

      await _send({
        'p_source': 'mobile_flutter',
        'p_event_type': 'error',
        'p_name': safeName,
        'p_duration_ms': null,
        'p_status_code': statusCode == null
            ? null
            : _truncate(statusCode, _maxStatusLen),
        'p_error_message': safeMsg,
        'p_metadata': metadata ?? const <String, dynamic>{},
      });
    } catch (_) {
      // Telemetry must never throw synchronously or asynchronously.
    }
  }

  /// Measures an async operation's duration and reports `api_timing` or `error`
  /// without blocking the caller on network telemetry.
  static Future<T> measure<T>(
    String name,
    Future<T> Function() action, {
    Map<String, dynamic>? metadata,
  }) async {
    final sw = Stopwatch()..start();
    try {
      final result = await action();
      sw.stop();
      final trimmedName = name.trim();
      unawaited(
        _send({
          'p_source': 'mobile_flutter',
          'p_event_type': 'api_timing',
          'p_name': _truncate(
            trimmedName.isEmpty ? 'operation' : trimmedName,
            _maxNameLen,
          ),
          'p_duration_ms': sw.elapsedMilliseconds.clamp(0, 600000),
          'p_status_code': 'ok',
          'p_error_message': null,
          'p_metadata': metadata ?? const <String, dynamic>{},
        }),
      );
      return result;
    } catch (error) {
      sw.stop();
      unawaited(reportError(name, error, metadata: metadata));
      rethrow;
    }
  }
}
