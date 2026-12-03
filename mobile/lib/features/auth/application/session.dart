import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../data/auth_repository.dart';
import '../domain/app_user.dart';

/// Firebase identity stream (null = signed out).
final authStateProvider = StreamProvider<User?>((ref) => ref.watch(authRepositoryProvider).authStateChanges());

/// The LocalCart session: Firebase identity + profile/role from our backend.
/// `AsyncData(null)` = signed out; `AsyncError` = signed in but the backend is unreachable.
class SessionNotifier extends AsyncNotifier<AppUser?> {
  @override
  Future<AppUser?> build() async {
    final firebaseUser = await ref.watch(authStateProvider.future);
    if (firebaseUser == null) return null;
    return _loadProfile();
  }

  Future<AppUser> _loadProfile() async {
    final repo = ref.read(authRepositoryProvider);
    final res = await ref.read(apiClientProvider).post<Map<String, dynamic>>(
      '/auth/session',
      body: {if (repo.pendingDisplayName != null) 'display_name': repo.pendingDisplayName},
    );
    repo.pendingDisplayName = null;
    return AppUser.fromJson((res['data'] as Map).cast<String, dynamic>());
  }

  /// Re-fetches the profile (e.g. after editing it or retrying after a network error).
  Future<void> reload() async {
    state = const AsyncLoading<AppUser?>();
    state = await AsyncValue.guard(() async {
      final user = ref.read(authRepositoryProvider).currentUser;
      return user == null ? null : _loadProfile();
    });
  }

  void updateProfile(AppUser user) => state = AsyncData(user);

  Future<void> signOut() => ref.read(authRepositoryProvider).signOut();
}

final sessionProvider = AsyncNotifierProvider<SessionNotifier, AppUser?>(SessionNotifier.new);

/// The signed-in user, or null. Widgets that stay mounted while signing out (the shell
/// tabs) watch this one, because they rebuild once more before the router redirects.
final maybeCurrentUserProvider = Provider<AppUser?>((ref) => ref.watch(sessionProvider).value);

/// Convenience: the signed-in user (throws if none). Use for one-off reads in callbacks.
final currentUserProvider = Provider<AppUser>((ref) {
  final user = ref.watch(sessionProvider).value;
  if (user == null) throw StateError('No signed-in user');
  return user;
});

/// The signed-in user's id. Per-user state (cart, wishlist, addresses, notifications)
/// watches this so it is rebuilt from scratch when a different account signs in.
final sessionUserIdProvider = Provider<String?>((ref) => ref.watch(sessionProvider.select((s) => s.value?.id)));
