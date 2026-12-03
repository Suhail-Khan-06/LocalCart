import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Build-time configuration via `--dart-define` / `--dart-define-from-file`.
///
/// Local development (default): Firebase Auth Emulator + backend on this machine.
///   flutter run
/// Physical device on the same Wi-Fi:
///   flutter run --dart-define=DEV_HOST=192.168.1.20
/// Real Firebase project + hosted API:
///   flutter build apk --dart-define-from-file=env/prod.json   (file is git-ignored)
abstract final class AppConfig {
  static const _apiBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const _devHost = String.fromEnvironment('DEV_HOST');

  /// Uses the Firebase Auth Emulator unless a real project is configured.
  static const useAuthEmulator = bool.fromEnvironment('USE_AUTH_EMULATOR', defaultValue: true);

  /// One-tap demo logins on the sign-in screen: always with the emulator, opt-in for a hosted demo build.
  static const showDemoAccounts = bool.fromEnvironment('SHOW_DEMO_ACCOUNTS', defaultValue: useAuthEmulator);

  static const _fbApiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const _fbAppId = String.fromEnvironment('FIREBASE_APP_ID');
  static const _fbProjectId = String.fromEnvironment('FIREBASE_PROJECT_ID', defaultValue: 'demo-localcart');
  static const _fbSenderId = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
  static const _fbAuthDomain = String.fromEnvironment('FIREBASE_AUTH_DOMAIN');

  /// Host of the developer machine as seen from the running app.
  /// The Android emulator reaches the host machine at 10.0.2.2.
  static String get devHost {
    if (_devHost.isNotEmpty) return _devHost;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) return '10.0.2.2';
    return 'localhost';
  }

  static String get apiBaseUrl => _apiBaseUrl.isNotEmpty ? _apiBaseUrl : 'http://$devHost:8080';

  static const authEmulatorPort = 9099;

  /// True when real Firebase credentials were supplied at build time.
  static bool get hasRealFirebaseProject => _fbApiKey.isNotEmpty && _fbAppId.isNotEmpty;

  static FirebaseOptions get firebaseOptions {
    if (hasRealFirebaseProject) {
      return FirebaseOptions(
        apiKey: _fbApiKey,
        appId: _fbAppId,
        projectId: _fbProjectId,
        messagingSenderId: _fbSenderId,
        authDomain: _fbAuthDomain.isEmpty ? null : _fbAuthDomain,
      );
    }
    // "demo-" projects work only against the emulators and need no cloud setup.
    final platform = kIsWeb ? 'web' : 'android';
    return FirebaseOptions(
      apiKey: 'demo-api-key',
      appId: '1:000000000000:$platform:0000000000000000',
      projectId: 'demo-localcart',
      messagingSenderId: '000000000000',
      authDomain: kIsWeb ? 'demo-localcart.firebaseapp.com' : null,
    );
  }
}
