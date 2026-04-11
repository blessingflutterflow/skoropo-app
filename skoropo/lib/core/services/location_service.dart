import 'dart:async';
import 'package:geolocator/geolocator.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Streams the provider's GPS position to Firestore while a job is active.
/// Customers subscribe to provider_locations/{uid} to get live position.
class LocationService {
  StreamSubscription<Position>? _sub;
  bool _sharing = false;

  static Future<bool> requestPermission() async {
    bool svc = await Geolocator.isLocationServiceEnabled();
    if (!svc) return false;

    LocationPermission perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    return perm == LocationPermission.whileInUse ||
           perm == LocationPermission.always;
  }

  /// Start writing GPS updates to Firestore every ~5 seconds.
  Future<void> startSharing(String bookingId) async {
    if (_sharing) return;
    final granted = await requestPermission();
    if (!granted) return;

    _sharing = true;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    _sub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy:          LocationAccuracy.high,
        distanceFilter:    10, // update every 10 metres
      ),
    ).listen((pos) {
      FirebaseFirestore.instance
          .collection('provider_locations')
          .doc(uid)
          .set({
            'lat':       pos.latitude,
            'lng':       pos.longitude,
            'heading':   pos.heading,
            'bookingId': bookingId,
            'updatedAt': FieldValue.serverTimestamp(),
          });
    });
  }

  /// Stop sharing and remove the document.
  Future<void> stopSharing() async {
    _sharing = false;
    await _sub?.cancel();
    _sub = null;

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    await FirebaseFirestore.instance
        .collection('provider_locations')
        .doc(uid)
        .delete();
  }
}
