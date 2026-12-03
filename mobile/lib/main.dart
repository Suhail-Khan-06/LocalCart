import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/config/app_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: AppConfig.firebaseOptions);
  if (AppConfig.useAuthEmulator) {
    await FirebaseAuth.instance.useAuthEmulator(AppConfig.devHost, AppConfig.authEmulatorPort);
    debugPrint('Using Firebase Auth Emulator at ${AppConfig.devHost}:${AppConfig.authEmulatorPort}');
  }
  if (kDebugMode) debugPrint('LocalCart API: ${AppConfig.apiBaseUrl}');

  runApp(
    // Automatic retries are disabled: screens show explicit "Try again" actions instead,
    // and network-level retries for safe requests happen in the API client.
    ProviderScope(retry: (_, _) => null, child: const LocalCartApp()),
  );
}
