import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'resident_notifications.dart';

/// Android channel shared with the `send-push` Edge Function (`channel_id`).
const AndroidNotificationChannel hulamUpdatesChannel =
    AndroidNotificationChannel(
      'hulam_updates',
      'HULAM updates',
      description: 'Booking, schedule, message, and account updates.',
      importance: Importance.high,
    );

/// Builds a notification item from the string map sent by `send-push`.
///
/// Returns null when the data is not a HULAM notification.
ResidentNotificationItem? residentNotificationFromPushData(
  Map<String, dynamic> data,
) {
  final id = int.tryParse('${data['notification_id'] ?? ''}');
  if (id == null) return null;
  Object? payload;
  final rawPayload = data['action_payload'];
  if (rawPayload is Map) {
    payload = rawPayload;
  } else if (rawPayload is String && rawPayload.isNotEmpty) {
    try {
      payload = jsonDecode(rawPayload);
    } on FormatException {
      payload = null;
    }
  }
  final actionType = '${data['action_type'] ?? ''}'.trim();
  return ResidentNotificationItem.fromRow({
    'notification_id': id,
    'audience': data['audience'],
    'category': data['category'],
    'title': data['title'],
    'body': data['body'],
    'action_type': actionType.isEmpty ? null : actionType,
    'action_payload': payload is Map ? payload : const <String, dynamic>{},
    'created_at': data['created_at'],
    'is_read': false,
  });
}

/// Native system notifications delivered through Firebase Cloud Messaging.
///
/// Everything here is optional: when Firebase is not configured for this
/// build (no `google-services.json` / `GoogleService-Info.plist`), every call
/// becomes a no-op and the in-app notification center keeps working.
class HulamPush {
  HulamPush._();

  static final HulamPush instance = HulamPush._();

  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  final StreamController<Map<String, dynamic>> _taps =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<void> _received = StreamController<void>.broadcast();

  bool _ready = false;
  Map<String, dynamic>? _pendingTap;
  String? _registeredToken;
  SupabaseClient? _client;
  StreamSubscription<String>? _tokenRefreshSub;

  /// Whether Firebase initialized and push can be used on this build.
  bool get isAvailable => _ready;

  /// Push taps (the FCM data map). Read [takePendingTap] when you subscribe,
  /// for a tap that opened the app before anyone was listening.
  Stream<Map<String, dynamic>> get taps => _taps.stream;

  /// Fires when a push arrives while the app is in the foreground.
  Stream<void> get received => _received.stream;

  /// Returns and clears a tap that arrived before [taps] had a listener.
  Map<String, dynamic>? takePendingTap() {
    final tap = _pendingTap;
    _pendingTap = null;
    return tap;
  }

  static bool get _supportedPlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Call once from `main` after `WidgetsFlutterBinding.ensureInitialized`.
  Future<void> initialize() async {
    if (_ready || !_supportedPlatform) return;
    try {
      await Firebase.initializeApp();
    } catch (error) {
      debugPrint('HULAM push disabled: Firebase is not configured ($error).');
      return;
    }

    try {
      await _local.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          // Permission is requested through FirebaseMessaging after sign-in.
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: (response) =>
            _emitTap(_decodePayload(response.payload)),
      );
      await _local
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(hulamUpdatesChannel);

      final messaging = FirebaseMessaging.instance;
      // iOS shows its own banner for foreground pushes; Android needs a local one.
      await messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );
      FirebaseMessaging.onMessage.listen(_onForegroundMessage);
      FirebaseMessaging.onMessageOpenedApp.listen((m) => _emitTap(m.data));

      _ready = true;

      final initial = await messaging.getInitialMessage();
      if (initial != null) _emitTap(initial.data);
      final launch = await _local.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        _emitTap(_decodePayload(launch?.notificationResponse?.payload));
      }
    } catch (error) {
      debugPrint('HULAM push setup failed: $error');
    }
  }

  /// Asks for notification permission and registers this device's token for
  /// the signed-in account. Safe to call repeatedly.
  Future<void> registerForSignedInUser(SupabaseClient client) async {
    if (!_ready) return;
    _client = client;
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;
      // The FCM registration token matches the HTTP v1 `message.token`
      // target used by the send-push Edge Function. register()/onRegistered
      // return an installation ID for a newer direct-send mode instead.
      // ignore: deprecated_member_use
      final token = await messaging.getToken();
      if (token == null || token.isEmpty) return;
      await _saveToken(client, token);
      // ignore: deprecated_member_use
      _tokenRefreshSub ??= messaging.onTokenRefresh.listen((fresh) {
        final current = _client;
        if (current != null) unawaited(_saveToken(current, fresh));
      });
    } catch (error) {
      // iOS without an APNs setup throws here; push simply stays off.
      debugPrint('HULAM push registration skipped: $error');
    }
  }

  /// Removes this device's token from the account. Call before sign-out,
  /// while the session is still valid.
  Future<void> unregister(SupabaseClient client) async {
    final token = _registeredToken;
    _client = null;
    _registeredToken = null;
    await _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
    if (!_ready || token == null) return;
    try {
      await client.rpc<void>(
        'unregister_push_device_token',
        params: {'p_token': token},
      );
    } catch (error) {
      debugPrint('HULAM push unregister failed: $error');
    }
  }

  Future<void> _saveToken(SupabaseClient client, String token) async {
    try {
      await client.rpc<void>(
        'register_push_device_token',
        params: {
          'p_token': token,
          'p_platform': Platform.isIOS ? 'ios' : 'android',
        },
      );
      _registeredToken = token;
    } catch (error) {
      debugPrint('HULAM push token save failed: $error');
    }
  }

  Future<void> _onForegroundMessage(RemoteMessage message) async {
    _received.add(null);
    if (!Platform.isAndroid) return;
    final notification = message.notification;
    final title = notification?.title ?? '${message.data['title'] ?? ''}';
    final body = notification?.body ?? '${message.data['body'] ?? ''}';
    if (title.isEmpty && body.isEmpty) return;
    final id =
        int.tryParse('${message.data['notification_id'] ?? ''}') ??
        message.hashCode;
    try {
      await _local.show(
        id: id & 0x7fffffff,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            hulamUpdatesChannel.id,
            hulamUpdatesChannel.name,
            channelDescription: hulamUpdatesChannel.description,
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
        payload: jsonEncode(message.data),
      );
    } catch (error) {
      debugPrint('HULAM foreground notification failed: $error');
    }
  }

  Map<String, dynamic> _decodePayload(String? payload) {
    if (payload == null || payload.isEmpty) return const {};
    try {
      final decoded = jsonDecode(payload);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : const {};
    } on FormatException {
      return const {};
    }
  }

  void _emitTap(Map<String, dynamic> data) {
    if (data.isEmpty) return;
    if (_taps.hasListener) {
      _taps.add(Map<String, dynamic>.from(data));
    } else {
      _pendingTap = Map<String, dynamic>.from(data);
    }
  }
}
