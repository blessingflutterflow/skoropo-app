import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:cloud_functions/cloud_functions.dart';
import 'package:stream_chat_flutter/stream_chat_flutter.dart';
import 'video_service.dart';

/// Singleton wrapper around [StreamChatClient].
/// Call [StreamService.init()] once in main() before runApp().
/// Call [StreamService.connectCurrentUser()] after Firebase Auth confirms a user.
class StreamService {
  StreamService._();

  // ── Replace with your actual key from getstream.io dashboard ──
  static const _apiKey = 'fxxzgsks9hww';

  static late final StreamChatClient _client;
  static StreamChatClient get client => _client;

  /// Initialise the client once at app start (before runApp).
  static Future<void> init() async {
    _client = StreamChatClient(_apiKey, logLevel: Level.WARNING);
  }

  /// Connect the currently signed-in Firebase user to Stream.
  /// Safe to call multiple times — no-ops if already connected.
  static Future<void> connectCurrentUser() async {
    final firebaseUser = fb.FirebaseAuth.instance.currentUser;
    if (firebaseUser == null) return;

    // Already connected with the same user — skip
    if (_client.state.currentUser?.id == firebaseUser.uid) return;

    try {
      final fn    = FirebaseFunctions.instance.httpsCallable('generateStreamToken');
      final res   = await fn.call<Map<String, dynamic>>();
      final token = res.data['token'] as String;

      final name = firebaseUser.displayName ?? firebaseUser.email ?? 'User';
      await _client.connectUser(User(id: firebaseUser.uid, name: name), token);

      // Init video with the same JWT — no extra Cloud Function call needed
      await VideoService.connect(firebaseUser.uid, name, token);
    } catch (e, st) {
      // Non-fatal — chat tab shows retry state, rest of app unaffected
      // ignore: avoid_print
      print('[StreamService] connectUser FAILED: $e\n$st');
    }
  }

  /// Register an FCM device token with Stream so it can send push notifications.
  /// Call after connectCurrentUser() and whenever the FCM token refreshes.
  static Future<void> registerPushDevice(String fcmToken) async {
    try {
      await _client.addDevice(fcmToken, PushProvider.firebase, pushProviderName: 'firebase');
    } catch (_) {}
  }

  /// Disconnect cleanly on logout.
  static Future<void> disconnectUser() async {
    try {
      await _client.disconnectUser();
      await VideoService.disconnect();
    } catch (_) {}
  }

  /// Create or watch the per-booking messaging channel.
  /// Call this on the provider side right after accepting a job.
  /// Adds both customer and provider as members so both can see the channel.
  static Future<void> watchBookingChannel(
    String bookingId, {
    required String customerId,
    required String providerId,
  }) async {
    try {
      final channel = _client.channel(
        'messaging',
        id:        'booking_$bookingId',
        extraData: {'name': 'Booking #${bookingId.length > 8 ? bookingId.substring(0, 8) : bookingId}'},
      );
      await channel.watch();
      // Add both parties — idempotent if already members
      await channel.addMembers([customerId, providerId]);
    } catch (e) {
      // ignore: avoid_print
      print('[StreamService] watchBookingChannel failed: $e');
    }
  }
}
