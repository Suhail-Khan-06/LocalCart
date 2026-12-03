import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config/app_config.dart';
import 'network/api_client.dart';

/// Root dependencies. Overridden with fakes in widget tests.
final firebaseAuthProvider = Provider<FirebaseAuth>((ref) => FirebaseAuth.instance);

final apiClientProvider = Provider<ApiClient>((ref) {
  final auth = ref.watch(firebaseAuthProvider);
  return ApiClient(
    baseUrl: AppConfig.apiBaseUrl,
    getToken: ({bool forceRefresh = false}) async => auth.currentUser?.getIdToken(forceRefresh),
  );
});
