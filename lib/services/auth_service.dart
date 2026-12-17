import 'package:firebase_auth/firebase_auth.dart';

import '../models/app_user.dart';
import '../models/signup_email.dart';
import 'service_exception.dart';
import 'user_service.dart';

/// Handles email/password authentication and auth state streaming.
abstract interface class AuthService {
  /// Emits the authenticated user's UID or `null` when signed out.
  Stream<String?> get authUidChanges;

  /// Current authenticated UID if signed in, otherwise `null`.
  String? get currentUid;

  /// Creates an account, checks username uniqueness, and persists `users/{uid}`.
  Future<AppUser> signUp({
    required String username,
    required String email,
    required String password,
    String? displayName,
  });

  /// Signs in with email and password and returns the user profile.
  Future<AppUser> signIn({required String email, required String password});

  /// Signs out the current user.
  Future<void> signOut();

  /// Whether the signed-in user has confirmed their email address.
  bool get isEmailVerified;

  /// Sends the verification email to the signed-in user again.
  Future<void> sendEmailVerification();

  /// Reloads the signed-in user from the server and returns whether their
  /// email is verified now.
  Future<bool> reloadEmailVerified();
}

/// Maps [FirebaseAuthException] and unexpected auth errors into user-facing
/// [AuthFailureException] messages.
AuthFailureException mapFirebaseAuthException(Object error) {
  if (error is AuthFailureException) return error;
  if (error is DataServiceException) {
    return AuthFailureException(error.message, code: error.code, cause: error);
  }
  if (error is FirebaseAuthException) {
    final code = error.code.trim().toLowerCase();
    final message = switch (code) {
      'invalid-credential' || 'wrong-password' || 'invalid_login_credentials' =>
        'Incorrect email or password. Please try again.',
      'user-not-found' => 'No account found with that email address.',
      'email-already-in-use' => 'An account with this email already exists.',
      'weak-password' => 'Password is too weak. Use at least 6 characters.',
      'invalid-email' => 'Please enter a valid email address.',
      'user-disabled' => 'This account has been disabled.',
      'too-many-requests' =>
        'Too many attempts. Please wait a moment and try again.',
      'network-request-failed' =>
        'Network error. Check your internet connection and try again.',
      _ => 'Authentication failed. Please try again.',
    };
    return AuthFailureException(
      message,
      code: code.isEmpty ? null : code,
      cause: error,
    );
  }
  return AuthFailureException(
    'Authentication failed. Please try again.',
    cause: error,
  );
}

/// [AuthService] backed by Firebase Authentication and [UserService].
class FirebaseAuthService implements AuthService {
  FirebaseAuthService({this._firebaseAuth, this._userService});

  final FirebaseAuth? _firebaseAuth;
  final UserService? _userService;

  FirebaseAuth get _auth => _firebaseAuth ?? FirebaseAuth.instance;
  UserService get _users => _userService ?? FirestoreUserService();

  @override
  Stream<String?> get authUidChanges =>
      _auth.authStateChanges().map((user) => user?.uid);

  @override
  String? get currentUid => _auth.currentUser?.uid;

  @override
  Future<AppUser> signUp({
    required String username,
    required String email,
    required String password,
    String? displayName,
  }) async {
    if (!isAllowedSignUpEmail(email)) {
      throw const AuthFailureException(
        '$signUpDomainMessage.',
        code: 'email-domain-not-allowed',
      );
    }
    final cleanUsername = _cleanUsername(username);
    final normalizedUsername = normalizeUsernameLookup(cleanUsername);
    if (normalizedUsername.isEmpty) {
      throw const AuthFailureException(
        'Enter a valid username.',
        code: 'invalid-username',
      );
    }

    UserCredential credential;
    try {
      credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    } catch (error) {
      throw mapFirebaseAuthException(error);
    }

    final fbUser = credential.user;
    if (fbUser == null) {
      throw const AuthFailureException(
        'Could not create account. Please try again.',
      );
    }

    try {
      // Check username after creating auth user so request.auth is non-null.
      final existing = await _users.findByUsername(normalizedUsername);
      if (existing != null && existing.id != fbUser.uid) {
        await _rollbackAuthUser(fbUser);
        throw const AuthFailureException(
          'That username is already taken.',
          code: 'username-already-in-use',
        );
      }

      final cleanDisplayName = (displayName ?? '').trim().isNotEmpty
          ? displayName!.trim()
          : cleanUsername;
      final appUser = AppUser(
        id: fbUser.uid,
        username: cleanUsername,
        displayName: cleanDisplayName,
        email: (fbUser.email ?? email).trim(),
        defaultCurrencyCode: 'EUR',
        createdAt: DateTime.now().toUtc(),
      );
      await _users.upsertUser(appUser);
      try {
        await fbUser.sendEmailVerification();
      } catch (_) {
        // The account exists; the verify screen offers to send it again.
      }
      return appUser;
    } catch (error) {
      if (error is AuthFailureException) rethrow;
      await _rollbackAuthUser(fbUser);
      throw mapFirebaseAuthException(error);
    }
  }

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    UserCredential credential;
    try {
      credential = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    } catch (error) {
      throw mapFirebaseAuthException(error);
    }

    final fbUser = credential.user;
    if (fbUser == null) {
      throw const AuthFailureException('Could not sign in. Please try again.');
    }

    try {
      final existing = await _users.getUser(fbUser.uid);
      if (existing != null) return existing;

      final resolvedEmail = (fbUser.email ?? email).trim();
      final prefix = _emailPrefix(resolvedEmail);
      final cleanDisplayName = (fbUser.displayName ?? '').trim();
      final fallbackUser = AppUser(
        id: fbUser.uid,
        username: prefix,
        displayName: cleanDisplayName.isNotEmpty ? cleanDisplayName : prefix,
        email: resolvedEmail,
        defaultCurrencyCode: 'EUR',
        createdAt: DateTime.now().toUtc(),
      );
      await _users.upsertUser(fallbackUser);
      return fallbackUser;
    } catch (error) {
      throw mapFirebaseAuthException(error);
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _auth.signOut();
    } catch (error) {
      throw mapFirebaseAuthException(error);
    }
  }

  @override
  bool get isEmailVerified => _auth.currentUser?.emailVerified ?? false;

  @override
  Future<void> sendEmailVerification() async {
    final user = _auth.currentUser;
    if (user == null) return;
    try {
      await user.sendEmailVerification();
    } catch (error) {
      throw mapFirebaseAuthException(error);
    }
  }

  @override
  Future<bool> reloadEmailVerified() async {
    final user = _auth.currentUser;
    if (user == null) return false;
    try {
      await user.reload();
    } catch (error) {
      throw mapFirebaseAuthException(error);
    }
    return _auth.currentUser?.emailVerified ?? false;
  }

  Future<void> _rollbackAuthUser(User user) async {
    try {
      await user.delete();
    } catch (_) {
      try {
        await _auth.signOut();
      } catch (_) {}
    }
  }

  static String _cleanUsername(String raw) {
    final trimmed = raw.trim();
    return trimmed.startsWith('@') ? trimmed.substring(1).trim() : trimmed;
  }

  static String _emailPrefix(String email) {
    final at = email.indexOf('@');
    final prefix = (at > 0 ? email.substring(0, at) : email).trim();
    return prefix.isEmpty ? 'user' : prefix;
  }
}
