import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        throw UnsupportedError('iOS not configured yet — add GoogleService-Info.plist when ready.');
      default:
        throw UnsupportedError('Unsupported platform.');
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey:            'AIzaSyCPTznH0o5ySnZ4Uy3WQJvRVeGYMQTICP4',
    appId:             '1:808484903553:android:66ecdf8d6c9ff64815cb80',
    messagingSenderId: '808484903553',
    projectId:         'skoropo',
    storageBucket:     'skoropo.firebasestorage.app',
  );

  static const FirebaseOptions web = FirebaseOptions(
    apiKey:            'AIzaSyD17QofEQpp1Gj8FlR1_ToboIZAQtW5Lto',
    appId:             '1:808484903553:web:2fa5b89e1b2e4d0e15cb80',
    messagingSenderId: '808484903553',
    projectId:         'skoropo',
    storageBucket:     'skoropo.firebasestorage.app',
    authDomain:        'skoropo.firebaseapp.com',
    measurementId:     'G-WYMDDHSHP3',
  );
}
