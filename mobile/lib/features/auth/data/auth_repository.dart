import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';

/// A sign-in/registration failure with a message safe to show users.
class AuthFailure implements Exception {
  const AuthFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Wraps Firebase Authentication (identity only — roles come from our backend).
class AuthRepository {
  AuthRepository(this._auth);
  final FirebaseAuth _auth;

  /// Name entered on the registration form, sent once to the backend session endpoint.
  String? pendingDisplayName;

  Stream<User?> authStateChanges() => _auth.authStateChanges();
  User? get currentUser => _auth.currentUser;

  Future<void> signInWithEmail(String email, String password) =>
      _guard(() => _auth.signInWithEmailAndPassword(email: email.trim(), password: password));

  Future<void> register({required String name, required String email, required String password}) async {
    pendingDisplayName = name.trim();
    await _guard(() async {
      final cred = await _auth.createUserWithEmailAndPassword(email: email.trim(), password: password);
      await cred.user?.updateDisplayName(name.trim());
    });
  }

  /// Google sign-in through Firebase's provider flow (popup on web, browser tab on Android).
  /// Against the Auth Emulator this opens the emulator's test account picker.
  Future<void> signInWithGoogle() => _guard(() {
    final provider = GoogleAuthProvider()..addScope('email');
    return kIsWeb ? _auth.signInWithPopup(provider) : _auth.signInWithProvider(provider);
  });

  Future<void> sendPasswordReset(String email) => _guard(() => _auth.sendPasswordResetEmail(email: email.trim()));

  Future<void> signOut() => _auth.signOut();

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_messageFor(e.code));
    }
  }

  static String _messageFor(String code) => switch (code) {
    'invalid-email' => 'That email address doesn\'t look right.',
    'user-disabled' => 'This account has been disabled.',
    'user-not-found' || 'wrong-password' || 'invalid-credential' => 'Incorrect email or password.',
    'email-already-in-use' => 'An account already exists for this email. Try signing in.',
    'weak-password' => 'Choose a stronger password (at least 6 characters).',
    'too-many-requests' => 'Too many attempts. Please wait a moment and try again.',
    'network-request-failed' => 'Network error. Check your connection.',
    'web-context-cancelled' || 'popup-closed-by-user' || 'canceled' => 'Sign-in was cancelled.',
    'operation-not-allowed' => 'This sign-in method is not enabled for this project.',
    _ => 'Sign-in failed ($code). Please try again.',
  };
}

final authRepositoryProvider = Provider<AuthRepository>((ref) => AuthRepository(ref.watch(firebaseAuthProvider)));
