import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:battery_plus/battery_plus.dart';
import '../../firebase_options.dart';
import '../utils/location_quality_filter.dart';

/// Manages a foreground service (Android) / background task (iOS) that
/// streams GPS to Firestore regardless of app state.
///
/// Call [initialize] once at startup, then [start]/[stop] around active jobs.
@pragma('vm:entry-point')
class BackgroundLocationService {
  // ── Setup ────────────────────────────────────────────────

  static Future<void> initialize() async {
    if (kIsWeb) return;
    // Android requires the notification channel to exist before
    // startForeground() is called, otherwise the service crashes on API 31+.
    const channel = AndroidNotificationChannel(
      'skoropo_location',
      "'Skoropo — Location",
      description: 'Active while sharing your location during a job',
      importance: Importance.low,
    );
    await FlutterLocalNotificationsPlugin()
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(channel);

    final svc = FlutterBackgroundService();
    await svc.configure(
      androidConfiguration: AndroidConfiguration(
        onStart: _onStart,
        autoStart: false,
        isForegroundMode: true,
        notificationChannelId: 'skoropo_location',
        initialNotificationTitle: "'Skoropo",
        initialNotificationContent: 'Sharing your location…',
        foregroundServiceNotificationId: 888,
      ),
      iosConfiguration: IosConfiguration(
        autoStart: false,
        onForeground: _onStart,
        onBackground: _onIosBackground,
      ),
    );
  }

  // ── Service entry points ─────────────────────────────────

  @pragma('vm:entry-point')
  static Future<bool> _onIosBackground(ServiceInstance service) async => true;

  @pragma('vm:entry-point')
  static void _onStart(ServiceInstance service) async {
    // Firebase must be re-initialised in this isolate
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    final battery = Battery();
    final filter = LocationQualityFilter();

    String? uid;
    String? bookingId;
    StreamSubscription<Position>? gpsSub;

    Future<void> startGps() async {
      await gpsSub?.cancel();
      filter.reset();

      int battLevel = 100;
      try {
        battLevel = await battery.batteryLevel;
      } catch (_) {}

      final settings = _adaptiveSettings(battLevel, null);
      final locRef = FirebaseFirestore.instance
          .collection('provider_locations')
          .doc(uid);

      gpsSub = Geolocator.getPositionStream(locationSettings: settings).listen((
        pos,
      ) async {
        if (uid == null || bookingId == null) return;
        if (!filter.shouldAccept(
          lat: pos.latitude,
          lng: pos.longitude,
          accuracyM: pos.accuracy,
          speedKmh: pos.speed * 3.6,
          timestamp: pos.timestamp,
        )) {
          return;
        }

        try {
          await locRef.set({
            'lat': pos.latitude,
            'lng': pos.longitude,
            'heading': pos.heading,
            'speed': pos.speed * 3.6,
            'bookingId': bookingId,
            'isAvailable': false,
            'isOnline': true,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        } catch (_) {}
      });
    }

    // Receive job details from main isolate
    service.on('init').listen((data) async {
      uid = data?['uid'] as String?;
      bookingId = data?['bookingId'] as String?;
      if (uid != null && bookingId != null) await startGps();
    });

    service.on('stop').listen((_) async {
      uid = null;
      bookingId = null;
      await gpsSub?.cancel();
      service.stopSelf();
    });
  }

  // ── Public API ───────────────────────────────────────────

  static Future<void> start(String bookingId, String uid) async {
    if (kIsWeb) return;
    final svc = FlutterBackgroundService();
    if (!await svc.isRunning()) await svc.startService();
    svc.invoke('init', {'uid': uid, 'bookingId': bookingId});
  }

  static Future<void> stop() async {
    if (kIsWeb) return;
    FlutterBackgroundService().invoke('stop');
  }

  static Future<bool> isRunning() async {
    if (kIsWeb) return false;
    return FlutterBackgroundService().isRunning();
  }

  // ── Adaptive settings ────────────────────────────────────

  static LocationSettings _adaptiveSettings(int battery, double? speedKmh) {
    if (battery < 20) {
      return const LocationSettings(
        accuracy: LocationAccuracy.medium,
        distanceFilter: 50,
      );
    }
    if (speedKmh != null && speedKmh > 40) {
      return const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 30,
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 10,
    );
  }
}
