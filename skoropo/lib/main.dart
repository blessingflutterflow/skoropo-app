import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'firebase_options.dart';
import 'core/theme/app_theme.dart';
import 'core/services/notification_service.dart';
import 'features/home/screens/splash_screen.dart';
import 'features/auth/screens/auth_screen.dart';
import 'features/home/screens/home_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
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
      title:                      "'Skoropo",
      theme:                      AppTheme.theme,
      debugShowCheckedModeBanner: false,
      navigatorKey:               NotificationService.navigatorKey,
      home:                       const _Root(),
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
  Widget build(BuildContext context) {
    if (!_splashDone) {
      return SplashScreen(
        onDone: () => setState(() => _splashDone = true),
      );
    }
    // If already logged in, skip auth screen entirely
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) return const HomeScreen();
    return const AuthScreen();
  }
}
