import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:stream_video_flutter/stream_video_flutter.dart';

/// Manages the Stream Video singleton for voice/video calling.
/// Call [connect] after the user logs in (reuses the same Stream JWT as chat).
/// Call [disconnect] on logout.
class VideoService {
  VideoService._();

  static const _apiKey = 'fxxzgsks9hww';

  // Notifier watched by _RootState to show the incoming call screen.
  static final _incomingCall = ValueNotifier<Call?>(null);
  static ValueListenable<Call?> get incomingCall => _incomingCall;

  static StreamSubscription<Call?>? _incomingSub;

  /// Initialise StreamVideo for [uid] using the same JWT [token] as chat.
  static Future<void> connect(String uid, String name, String token) async {
    try {
      if (StreamVideo.isInitialized()) {
        await StreamVideo.reset(disconnect: false);
      }
      StreamVideo(
        _apiKey,
        user: User.regular(userId: uid, name: name),
        userToken: token,
        failIfSingletonExists: false,
      );
      _incomingSub?.cancel();
      _incomingSub = StreamVideo.instance.state.incomingCall.listen((call) {
        _incomingCall.value = call;
      });
    } catch (e) {
      debugPrint('[VideoService] connect failed: $e');
    }
  }

  static Future<void> disconnect() async {
    try {
      _incomingSub?.cancel();
      _incomingCall.value = null;
      if (StreamVideo.isInitialized()) {
        await StreamVideo.reset(disconnect: true);
      }
    } catch (_) {}
  }

  /// Create a call for [bookingId] and ring [otherUserId].
  /// Returns the [Call] so the caller can navigate to [CallScreen].
  static Future<Call?> startCall(String bookingId, String otherUserId) async {
    if (!StreamVideo.isInitialized()) return null;
    try {
      final call = StreamVideo.instance.makeCall(
        callType: StreamCallType.defaultType(),
        id:       'call_$bookingId',
      );
      await call.getOrCreate(
        memberIds: [otherUserId],
        ringing:   true,
        video:     false,
      );
      return call;
    } catch (e) {
      debugPrint('[VideoService] startCall failed: $e');
      return null;
    }
  }
}
