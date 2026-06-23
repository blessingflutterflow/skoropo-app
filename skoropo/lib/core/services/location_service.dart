import 'package:geolocator/geolocator.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'background_location_service.dart';

/// Manages provider GPS sharing during an active job.
///
/// [startSharing] writes an immediate GPS fix (fixes the provider_found_screen
/// race condition where the doc had no lat/lng) then hands off to
/// [BackgroundLocationService] so tracking survives screen lock / app background.
///
/// [stopSharing] stops the background service and marks the provider available.
class LocationService {
  static Future<bool> requestPermission(BuildContext context) async {
    if (!await Geolocator.isLocationServiceEnabled()) return false;
    var perm = await Geolocator.checkPermission();

    if (perm == LocationPermission.denied) {
      // ── Google Play Prominent Disclosure ──
      final proceed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Location Background Usage'),
          content: const Text(
            'Skoropo collects location data to enable real-time tracking for your customers even when the app is closed or not in use. This ensures the customer receives an accurate ETA while you are on your way.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Not now'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFF6B35),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Accept & Continue'),
            ),
          ],
        ),
      );

      if (proceed != true) return false;
      perm = await Geolocator.requestPermission();
    }

    if (perm == LocationPermission.deniedForever) return false;

    // For background tracking on Android 10+, we need 'Always' permission.
    if (perm == LocationPermission.whileInUse) {
      final alwaysProceed = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (ctx) => AlertDialog(
              shape:
                  RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: const Text('Background Access'),
              content: const Text(
                'To track your arrival while the app is in your pocket, please select "Allow all the time" in the next screen.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Skip'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFF6B35),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Open Settings'),
                ),
              ],
            ),
          ) ??
          false;

      if (alwaysProceed) {
        perm = await Geolocator.requestPermission();
      }
    }

    return perm == LocationPermission.whileInUse ||
        perm == LocationPermission.always;
  }

  Future<void> startSharing(BuildContext context, String bookingId) async {
    if (!await LocationService.requestPermission(context)) return;

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    final locRef = FirebaseFirestore.instance
        .collection('provider_locations')
        .doc(uid);

    // Write an immediate GPS fix so provider_found_screen doesn't race against
    // the background service's first position update.
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      ).timeout(const Duration(seconds: 6));

      await locRef.set({
        'lat':         pos.latitude,
        'lng':         pos.longitude,
        'heading':     pos.heading,
        'bookingId':   bookingId,
        'isAvailable': false,
        'isOnline':    true,
        'updatedAt':   FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {
      // GPS timed out — write booking metadata so the CF doesn't re-dispatch,
      // background service will populate lat/lng as soon as it gets a fix.
      await locRef.set({
        'bookingId':   bookingId,
        'isAvailable': false,
        'isOnline':    true,
        'updatedAt':   FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }

    // Background service streams GPS continuously, even when screen is locked.
    await BackgroundLocationService.start(bookingId, uid);
  }

  Future<void> stopSharing() async {
    await BackgroundLocationService.stop();

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    await FirebaseFirestore.instance
        .collection('provider_locations')
        .doc(uid)
        .update({
      'bookingId':   FieldValue.delete(),
      'isAvailable': true,
      'updatedAt':   FieldValue.serverTimestamp(),
    });
  }
}
