import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:stream_chat_flutter/stream_chat_flutter.dart';
import 'firebase_options.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/app_colors.dart';
import 'core/services/notification_service.dart';
import 'core/services/stream_service.dart';
import 'core/services/video_service.dart';
import 'core/services/background_location_service.dart';
import 'features/home/screens/splash_screen.dart';
import 'features/auth/screens/auth_screen.dart';
import 'features/auth/screens/verification_gate_screen.dart';
import 'features/call/screens/call_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  await StreamService.init();
  await BackgroundLocationService.initialize();
  // Init notifications after app starts — don't block main()
  NotificationService.init();
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor:          Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
  ));
  runApp(const SkoropoApp());
}

class SkoropoApp extends StatelessWidget {
  const SkoropoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title:                      "Skoropo",
      theme:                      AppTheme.theme,
      debugShowCheckedModeBanner: false,
      navigatorKey:               NotificationService.navigatorKey,
      // StreamChat must sit inside MaterialApp so Localizations is available
      builder: (ctx, child) => StreamChat(
        client: StreamService.client,
        streamChatThemeData: StreamChatThemeData(
          colorTheme: StreamColorTheme.light(
            accentPrimary: AppColors.orange,
          ),
          channelListHeaderTheme: const StreamChannelListHeaderThemeData(
            color: Colors.white,
          ),
        ),
        child: child!,
      ),
      home: const _Root(),
    );
  }
}

class _Root extends StatefulWidget {
  const _Root();
  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  bool _splashDone = false;

  @override
  void initState() {
    super.initState();
    VideoService.incomingCall.addListener(_onIncomingCall);
  }

  @override
  void dispose() {
    VideoService.incomingCall.removeListener(_onIncomingCall);
    super.dispose();
  }

  void _onIncomingCall() {
    final call = VideoService.incomingCall.value;
    if (call == null) return;
    final nav = NotificationService.navigatorKey.currentState;
    if (nav == null) return;
    nav.push(MaterialPageRoute(builder: (_) => CallScreen(call: call)));
  }

  @override
  Widget build(BuildContext context) {
    if (!_splashDone) {
      return SplashScreen(
        onDone: () => setState(() => _splashDone = true),
      );
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      return const VerificationGateScreen();
    }
    return const AuthScreen();
  }
}
