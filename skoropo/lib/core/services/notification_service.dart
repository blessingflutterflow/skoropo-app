import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../features/provider/screens/incoming_job_screen.dart';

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
  }

  /// Call this after the user has logged in to ensure the token is saved.
  static Future<void> saveTokenForCurrentUser() async {
    final token = await _fcm.getToken();
    if (token != null) await _saveToken(token);
  }

  /// Navigate to IncomingJobScreen from a notification tap.
  /// Fetches the full booking doc from Firestore using the bookingId in the data payload.
  static Future<void> _onNotificationTap(RemoteMessage message) async {
    final bookingId = message.data['bookingId'] as String?;
    if (bookingId == null) return;

    // Wait for navigator to be ready (important on cold start)
    await Future.delayed(const Duration(milliseconds: 500));
    final nav = navigatorKey.currentState;
    if (nav == null) return;

    try {
      final doc = await FirebaseFirestore.instance
          .collection('bookings')
          .doc(bookingId)
          .get();
      if (!doc.exists) return;

      final data   = doc.data()!;
      final status = data['status'] as String?;

      // Only open if still pending — don't open if already accepted/cancelled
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

  static void _onForegroundMessage(RemoteMessage message) {
    // If it's a job notification, navigate directly instead of just a snackbar
    final type = message.data['type'] as String?;
    if (type == 'new_job') {
      _onNotificationTap(message);
      return;
    }

    final ctx = navigatorKey.currentContext;
    if (ctx == null) return;
    final title = message.notification?.title ?? 'Notification';
    final body  = message.notification?.body  ?? '';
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
      ),
    );
  }
}
