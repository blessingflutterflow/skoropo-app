import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:stream_chat_flutter/stream_chat_flutter.dart';
import '../../features/provider/screens/incoming_job_screen.dart';
import '../../features/chat/screens/chat_channel_screen.dart';
import 'stream_service.dart';

/// Top-level handler — called when app is terminated/background.
/// Must be a top-level function.
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // Firebase is already initialised by the SDK before this runs.
  // The system notification is shown automatically — nothing extra needed here.
}

class NotificationService {
  static final _fcm = FirebaseMessaging.instance;

  /// Global navigator key — set on MaterialApp.
  static final navigatorKey = GlobalKey<NavigatorState>();

  /// Call once from main() after Firebase.initializeApp().
  static Future<void> init() async {
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

    // Create the Android notification channel used by the Cloud Function's sendFcm().
    // Must be registered before any FCM message arrives with channelId='skoropo_jobs',
    // otherwise Android 8+ silently drops the notification.
    await FlutterLocalNotificationsPlugin()
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(const AndroidNotificationChannel(
          'skoropo_jobs',
          'Skoropo — Jobs & Alerts',
          description: 'Job notifications, messages, and payment updates',
          importance: Importance.max,
        ));

    // Request permission (Android 13+ / iOS)
    await _fcm.requestPermission(
      alert:       true,
      badge:       true,
      sound:       true,
      provisional: false,
    );

    // Save token immediately and on every refresh
    _fcm.onTokenRefresh.listen(_saveToken);
    final token = await _fcm.getToken();
    if (token != null) await _saveToken(token);

    // Foreground message — show in-app banner
    FirebaseMessaging.onMessage.listen(_onForegroundMessage);

    // Background tap (app was backgrounded, notification tapped)
    FirebaseMessaging.onMessageOpenedApp.listen(_onNotificationTap);

    // Terminated tap (app was closed, notification tapped — cold start)
    final initial = await _fcm.getInitialMessage();
    if (initial != null) _onNotificationTap(initial);
  }

  static Future<void> _saveToken(String token) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .update({'fcmToken': token});
    // Register with Stream so it delivers push notifications for chat messages
    await StreamService.registerPushDevice(token);
  }

  /// Call this after the user has logged in to ensure the token is saved.
  /// Also saves device brand/model to the user doc for the profile screen.
  static Future<void> saveTokenForCurrentUser() async {
    final token = await _fcm.getToken();
    if (token != null) await _saveToken(token);
    await _saveDeviceInfo();
  }

  static Future<void> _saveDeviceInfo() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    try {
      final plugin = DeviceInfoPlugin();
      String brand = 'Unknown';
      String model = 'Unknown';
      String os    = 'Unknown';

      if (defaultTargetPlatform == TargetPlatform.android) {
        final info = await plugin.androidInfo;
        brand = info.brand;
        model = info.model;
        os    = 'Android ${info.version.release}';
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        final info = await plugin.iosInfo;
        brand = 'Apple';
        model = info.utsname.machine;
        os    = '${info.systemName} ${info.systemVersion}';
      }

      await FirebaseFirestore.instance.collection('users').doc(uid).update({
        'deviceBrand': brand,
        'deviceModel': model,
        'deviceOS':    os,
      });
    } catch (_) {}
  }

  /// Navigate to IncomingJobScreen from a notification tap.
  /// Fetches the full booking doc from Firestore using the bookingId in the data payload.
  static Future<void> _onNotificationTap(RemoteMessage message) async {
    final type      = message.data['type'] as String?;
    final bookingId = message.data['bookingId'] as String?;
    if (bookingId == null) return;

    // Wait for navigator to be ready (important on cold start)
    await Future.delayed(const Duration(milliseconds: 500));
    final nav = navigatorKey.currentState;
    if (nav == null) return;

    // ── Chat message tap → open that booking's channel ──────
    if (type == 'new_message') {
      await _openChatChannel(nav, bookingId);
      return;
    }

    // ── Job notification tap → open IncomingJobScreen ───────
    try {
      final doc = await FirebaseFirestore.instance
          .collection('bookings')
          .doc(bookingId)
          .get();
      if (!doc.exists) return;

      final data   = doc.data()!;
      final status = data['status'] as String?;
      if (status != 'pending') return;

      final uid = FirebaseAuth.instance.currentUser?.uid;

      nav.push(
        MaterialPageRoute(
          builder: (_) => IncomingJobScreen(
            bookingId:   bookingId,
            bookingData: {
              ...data,
              'assignedProviderId': uid,
              'providerName':       message.data['providerName'] ?? 'Provider',
              'providerRating':     4.8,
            },
          ),
        ),
      );
    } catch (_) {}
  }

  static Future<void> _openChatChannel(NavigatorState nav, String bookingId) async {
    try {
      final channel = StreamService.client.channel(
        'messaging',
        id: 'booking_$bookingId',
      );
      await channel.watch();
      nav.push(
        MaterialPageRoute(
          builder: (_) => StreamChannel(
            channel: channel,
            child:   const ChatChannelScreen(),
          ),
        ),
      );
    } catch (_) {}
  }

  static void _onForegroundMessage(RemoteMessage message) {
    final type = message.data['type'] as String?;

    // Job notification → navigate directly (provider needs to see it immediately)
    if (type == 'new_job') {
      _onNotificationTap(message);
      return;
    }

    final ctx = navigatorKey.currentContext;
    if (ctx == null) return;
    final title = message.notification?.title ?? 'Notification';
    final body  = message.notification?.body  ?? '';

    // Chat message → tappable snackbar that opens the channel
    final bookingId = message.data['bookingId'] as String?;
    ScaffoldMessenger.of(ctx).showSnackBar(
      SnackBar(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            if (body.isNotEmpty)
              Text(body, style: const TextStyle(fontSize: 12)),
          ],
        ),
        duration: const Duration(seconds: 5),
        behavior: SnackBarBehavior.floating,
        action: (type == 'new_message' && bookingId != null)
          ? SnackBarAction(
              label: 'Open',
              onPressed: () async {
                final nav = navigatorKey.currentState;
                if (nav != null) await _openChatChannel(nav, bookingId);
              },
            )
          : null,
      ),
    );
  }
}
