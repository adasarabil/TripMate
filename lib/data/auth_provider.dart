import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/app_user.dart';
import '../models/user_preferences.dart';
import '../services/auth_service.dart';
import '../services/in_memory_auth_service.dart';
import '../services/in_memory_user_service.dart';
import '../services/local_cache_service.dart';
import '../services/user_service.dart';
import '../ui/app_feedback.dart';
import 'settings_provider.dart';
import 'user_store.dart';

/// Lifecycle states for the active authentication session.
enum AuthStatus { initializing, authenticated, unauthenticated }

/// Coordinates Firebase/in-memory authentication, session restoration, and
/// loading the signed-in user's [AppUser] profile.
class AuthProvider extends ChangeNotifier {
  AuthProvider({
    AuthService? authService,
    UserService? userService,
    this._settingsProvider,
    this._userStore,
    this._localCache,
  }) : _authService = authService ?? InMemoryAuthService.seeded(),
       _userService = userService ?? InMemoryUserService.seeded() {
    final initialUid = _authService.currentUid;
    if (initialUid == null) {
      _status = AuthStatus.unauthenticated;
    } else {
      _status = AuthStatus.initializing;
      _loadProfileForUid(initialUid);
    }
    _authSubscription = _authService.authUidChanges.listen(_onAuthUidChanged);
  }

  final AuthService _authService;
  final UserService _userService;
  final SettingsProvider? _settingsProvider;
  final UserStore? _userStore;
  final LocalCacheService? _localCache;

  StreamSubscription<String?>? _authSubscription;
  AuthStatus _status = AuthStatus.initializing;
  AppUser? _currentUser;
  bool _isSubmitting = false;
  String? _errorMessage;
  String? _profileErrorMessage;
  bool _suppressAuthStream = false;
  int _authEpoch = 0;
  Future<void>? _cacheClearing;
  bool _disposed = false;

  AuthStatus get status => _status;
  bool get isInitializing => _status == AuthStatus.initializing;
  bool get isAuthenticated => _status == AuthStatus.authenticated;
  bool get isSubmitting => _isSubmitting;
  AppUser? get currentUser => _currentUser;
  String? get currentUid =>
      _currentUser?.id ?? (_isSignedInStatus ? _authService.currentUid : null);
  String? get errorMessage => _errorMessage;
  String? get profileErrorMessage => _profileErrorMessage;

  bool get _isSignedInStatus =>
      _status == AuthStatus.authenticated || _status == AuthStatus.initializing;

  void _onAuthUidChanged(String? uid) {
    if (_suppressAuthStream || _disposed) return;
    if (uid == null) {
      if (_status == AuthStatus.unauthenticated &&
          _currentUser == null &&
          _profileErrorMessage == null) {
        return;
      }
      _authEpoch++;
      unawaited(_clearLocalCache());
      _status = AuthStatus.unauthenticated;
      _currentUser = null;
      _profileErrorMessage = null;
      _notify();
      return;
    }
    if (_status == AuthStatus.authenticated &&
        _currentUser?.id == uid &&
        _profileErrorMessage == null) {
      return;
    }
    _loadProfileForUid(uid);
  }

  Future<void> _loadProfileForUid(String uid) async {
    final epoch = ++_authEpoch;
    _profileErrorMessage = null;
    if (_status != AuthStatus.authenticated) {
      _status = AuthStatus.initializing;
    }
    _notify();

    try {
      final fetched = await _userService.getUser(uid);
      if (_disposed || epoch != _authEpoch || _suppressAuthStream) return;
      final resolved =
          fetched ??
          AppUser(
            id: uid,
            username: uid,
            displayName: 'TripMate User',
            email: '',
            defaultCurrencyCode:
                _settingsProvider?.defaultCurrencyCode ?? 'EUR',
          );
      _currentUser = resolved;
      _profileErrorMessage = null;
      _status = AuthStatus.authenticated;
      _userStore?.putUser(resolved);
      await _syncCurrencyPreference(resolved.defaultCurrencyCode);
      _notify();
    } catch (error) {
      if (_disposed || epoch != _authEpoch || _suppressAuthStream) return;
      _profileErrorMessage = appErrorMessage(
        error,
        fallback: 'Could not load your profile. Please try again.',
      );
      _status = AuthStatus.authenticated;
      _notify();
    }
  }

  /// Retries loading the signed-in user's profile after a profile read error.
  Future<void> retryLoadProfile() async {
    final uid = _authService.currentUid ?? _currentUser?.id;
    if (uid == null) {
      _status = AuthStatus.unauthenticated;
      _profileErrorMessage = null;
      _notify();
      return;
    }
    await _loadProfileForUid(uid);
  }

  /// Signs in with [email] and [password]. Returns whether sign-in succeeded.
  Future<bool> signIn({required String email, required String password}) async {
    if (_isSubmitting) return false;
    _isSubmitting = true;
    _errorMessage = null;
    _profileErrorMessage = null;
    _suppressAuthStream = true;
    _authEpoch++;
    _notify();

    try {
      await _cacheClearing;
      final user = await _authService.signIn(email: email, password: password);
      if (_disposed) return false;
      _currentUser = user;
      _status = AuthStatus.authenticated;
      _profileErrorMessage = null;
      _userStore?.putUser(user);
      await _syncCurrencyPreference(user.defaultCurrencyCode);
      return true;
    } catch (error) {
      if (!_disposed) {
        _errorMessage = appErrorMessage(
          error,
          fallback: 'Authentication failed. Please try again.',
        );
      }
      return false;
    } finally {
      _suppressAuthStream = false;
      _isSubmitting = false;
      _notify();
    }
  }

  /// Registers a new user and persists their profile. Returns whether sign-up
  /// succeeded.
  Future<bool> signUp({
    required String username,
    required String email,
    required String password,
    String? displayName,
  }) async {
    if (_isSubmitting) return false;
    _isSubmitting = true;
    _errorMessage = null;
    _profileErrorMessage = null;
    _suppressAuthStream = true;
    _authEpoch++;
    _notify();

    try {
      await _cacheClearing;
      final user = await _authService.signUp(
        username: username,
        email: email,
        password: password,
        displayName: displayName,
      );
      if (_disposed) return false;
      _currentUser = user;
      _status = AuthStatus.authenticated;
      _profileErrorMessage = null;
      _userStore?.putUser(user);
      await _syncCurrencyPreference(user.defaultCurrencyCode);
      return true;
    } catch (error) {
      if (!_disposed) {
        _errorMessage = appErrorMessage(
          error,
          fallback: 'Could not create account. Please try again.',
        );
      }
      return false;
    } finally {
      _suppressAuthStream = false;
      _isSubmitting = false;
      _notify();
    }
  }

  /// Updates the signed-in user's default currency in Firestore and local
  /// device preferences.
  Future<void> updateDefaultCurrency(String code) async {
    final normalized = UserPreferences.parseCurrencyCode(code);
    final uid = currentUid;
    if (uid != null) {
      await _userService.updateDefaultCurrency(uid, normalized);
      final existing = _currentUser;
      if (existing != null && existing.id == uid) {
        final updated = existing.copyWith(defaultCurrencyCode: normalized);
        _currentUser = updated;
        _userStore?.putUser(updated);
      }
    }
    await _settingsProvider?.setDefaultCurrencyCode(normalized);
    _notify();
  }

  bool _sendingVerification = false;
  bool get isSendingVerification => _sendingVerification;

  /// Signed in, but the email address is not confirmed yet. The app shows
  /// the verify screen instead of the main screens until it is.
  bool get needsEmailVerification =>
      _status == AuthStatus.authenticated && !_authService.isEmailVerified;

  /// Sends the verification email again. Returns an error message, or null
  /// when it was sent.
  Future<String?> resendVerificationEmail() async {
    if (_sendingVerification) return null;
    _sendingVerification = true;
    _notify();
    try {
      await _authService.sendEmailVerification();
      return null;
    } catch (error) {
      return appErrorMessage(
        error,
        fallback: 'Could not send the email. Please try again.',
      );
    } finally {
      _sendingVerification = false;
      _notify();
    }
  }

  /// Asks the server whether the email was verified (after the user tapped
  /// the link) and opens the app when it was.
  Future<bool> checkEmailVerified() async {
    try {
      final verified = await _authService.reloadEmailVerified();
      _notify();
      return verified;
    } catch (_) {
      return false;
    }
  }

  /// Removes the ended session's records from the device. The next sign-in
  /// waits for it, so two users never share a cache.
  Future<void> _clearLocalCache() => _cacheClearing = () async {
    try {
      await _localCache?.clear().timeout(const Duration(seconds: 5));
    } catch (_) {
      // Signing out must work even when the device storage fails.
    }
  }();

  /// Signs out the active session and clears cached user state, also from the
  /// device.
  Future<void> signOut() async {
    _suppressAuthStream = true;
    _authEpoch++;
    try {
      await _authService.signOut();
      await _clearLocalCache();
    } finally {
      _currentUser = null;
      _errorMessage = null;
      _profileErrorMessage = null;
      _status = AuthStatus.unauthenticated;
      _suppressAuthStream = false;
      _notify();
    }
  }

  /// Clears any form-level auth error message.
  void clearError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    _notify();
  }

  Future<void> _syncCurrencyPreference(String currencyCode) async {
    final settings = _settingsProvider;
    if (settings == null || currencyCode.trim().isEmpty) return;
    try {
      await settings.setDefaultCurrencyCode(currencyCode);
    } catch (_) {
      // Device storage failure should not block sign-in.
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _authSubscription?.cancel();
    super.dispose();
  }
}
