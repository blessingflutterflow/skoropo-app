import 'package:flutter/material.dart';
import 'package:stream_video_flutter/stream_video_flutter.dart';

class CallScreen extends StatelessWidget {
  final Call call;
  const CallScreen({super.key, required this.call});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: StreamCallContainer(
        call: call,
        // Voice only — camera stays off, mic on
        callConnectOptions: CallConnectOptions(
          camera:     TrackOption.disabled(),
          microphone: TrackOption.enabled(),
        ),
        onCallDisconnected: (_) => Navigator.of(context).pop(),
        onBackPressed:      () => Navigator.of(context).pop(),
      ),
    );
  }
}
