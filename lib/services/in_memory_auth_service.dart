import 'dart:async';

import '../data/demo_seed_data.dart';
import '../models/app_user.dart';
import 'auth_service.dart';
import 'in_memory_user_service.dart';
import 'service_exception.dart';
import 'user_service.dart';

typedef _Credential = ({String uid, String password});

/// [AuthService] backed by in-memory credentials and a [UserService].
///
/// Used when running without Firebase (e.g. widget tests and standalone
/// local runs).
class InMemoryAuthService implements AuthService {
  InMemoryAuthService({
    UserService? userService,
    Map<String, ({String uid, String password})> credentials = const {},
    String? initialUid,
  }) : _userService = userService ?? InMemoryUserService.seeded(),
       _currentUid = initialUid {
    credentials.forEach((email, entry) {
      _credentials[email.trim().toLowerCase()] = entry;
    });
  }

  /// Creates an [InMemoryAuthService] preloaded with [DemoSeedData.demoUsers]
  /// credentials (`tripmate123` password).
  factory InMemoryAuthService.seeded({
    UserService? userService,
    String? initialUid,
    String defaultPassword = 'tripmate123',
  }) {
    final resolvedUsers = userService ?? InMemoryUserService.seeded();
    final credentials = <String, _Credential>{};
    for (final raw in DemoSeedData.demoUsers) {
      final user = AppUser.fromJson(raw);
      if (user.email.isNotEmpty && user.id.isNotEmpty) {
        credentials[user.email.toLowerCase()] = (
          uid: user.id,
          password: defaultPassword,
        );
      }
    }
    return InMemoryAuthService(
      userService: resolvedUsers,
      credentials: credentials,
      initialUid: initialUid,
    );
  }

  static final _emailPattern = RegExp(r'^[^\s@]+@[^\s@.]+(?:\.[^\s@.]+)+$');

  final UserService _userService;
  final Map<String, _Credential> _credentials = {};
  final StreamController<String?> _authChanges =
      StreamController<String?>.broadcast();
  String? _currentUid;
  int _nextUid = 1;

  UserService get userService => _userService;

  /// Hook overridden by test fakes to fail on purpose.
  void beforeAuthAction() {}

  /// Sets or replaces an account credential in memory.
  void seedCredential({
    required String email,
    required String uid,
    required String password,
  }) {
    _credentials[email.trim().toLowerCase()] = (uid: uid, password: password);
  }

  /// Emits [uid] on [authUidChanges] and updates [currentUid].
  void setCurrentUid(String? uid) {
    _currentUid = uid;
    if (!_authChanges.isClosed) {
      _authChanges.add(uid);
    }
  }

  Future<void> dispose() => _authChanges.close();

  @override
  String? get currentUid => _currentUid;

  @override
  Stream<String?> get authUidChanges {
    late final StreamController<String?> controller;
    StreamSubscription<String?>? subscription;

    controller = StreamController<String?>(
      onListen: () {
        controller.add(_currentUid);
        subscription = _authChanges.stream.listen(
          controller.add,
          onError: controller.addError,
          onDone: () {
            if (!controller.isClosed) controller.close();
          },
        );
      },
      onCancel: () async {
        await subscription?.cancel();
        subscription = null;
      },
    );

    return controller.stream;
  }

  @override
  Future<AppUser> signUp({
    required String username,
    required String email,
    required String password,
    String? displayName,
  }) async {
    beforeAuthAction();
    final trimmedEmail = email.trim();
    final emailLower = trimmedEmail.toLowerCase();
    if (!_emailPattern.hasMatch(trimmedEmail)) {
      throw const AuthFailureException(
        'Please enter a valid email address.',
        code: 'invalid-email',
      );
    }
    if (password.length < 6) {
      throw const AuthFailureException(
        'Password is too weak. Use at least 6 characters.',
        code: 'weak-password',
      );
    }
    if (_credentials.containsKey(emailLower)) {
      throw const AuthFailureException(
        'An account with this email already exists.',
        code: 'email-already-in-use',
      );
    }

    final cleanUsername = _cleanUsername(username);
    if (normalizeUsernameLookup(cleanUsername).isEmpty) {
      throw const AuthFailureException(
        'Enter a valid username.',
        code: 'invalid-username',
      );
    }
    final existingUser = await _userService.findByUsername(cleanUsername);
    if (existingUser != null) {
      throw const AuthFailureException(
        'That username is already taken.',
        code: 'username-already-in-use',
      );
    }

    final uid = 'user-${_nextUid++}';
    final cleanDisplayName = (displayName ?? '').trim().isNotEmpty
        ? displayName!.trim()
        : cleanUsername;
    final user = AppUser(
      id: uid,
      username: cleanUsername,
      displayName: cleanDisplayName,
      email: trimmedEmail,
      defaultCurrencyCode: 'EUR',
      createdAt: DateTime.now().toUtc(),
    );
    await _userService.upsertUser(user);
    _credentials[emailLower] = (uid: uid, password: password);
    setCurrentUid(uid);
    return user;
  }

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    beforeAuthAction();
    final trimmedEmail = email.trim();
    final emailLower = trimmedEmail.toLowerCase();
    if (!_emailPattern.hasMatch(trimmedEmail)) {
      throw const AuthFailureException(
        'Please enter a valid email address.',
        code: 'invalid-email',
      );
    }
    final record = _credentials[emailLower];
    if (record == null) {
      throw const AuthFailureException(
        'No account found with that email address.',
        code: 'user-not-found',
      );
    }
    if (record.password != password) {
      throw const AuthFailureException(
        'Incorrect email or password. Please try again.',
        code: 'wrong-password',
      );
    }

    var user = await _userService.getUser(record.uid);
    if (user == null) {
      final at = trimmedEmail.indexOf('@');
      final prefix = (at > 0 ? trimmedEmail.substring(0, at) : trimmedEmail)
          .trim();
      final fallbackName = prefix.isEmpty ? 'user' : prefix;
      user = AppUser(
        id: record.uid,
        username: fallbackName,
        displayName: fallbackName,
        email: trimmedEmail,
        defaultCurrencyCode: 'EUR',
        createdAt: DateTime.now().toUtc(),
      );
      await _userService.upsertUser(user);
    }
    setCurrentUid(record.uid);
    return user;
  }

  @override
  Future<void> signOut() async {
    beforeAuthAction();
    setCurrentUid(null);
  }

  /// In-memory accounts are verified unless a test turns this off.
  bool emailVerified = true;

  /// How many verification emails were requested.
  int verificationEmailsSent = 0;

  @override
  bool get isEmailVerified => emailVerified;

  @override
  Future<void> sendEmailVerification() async {
    verificationEmailsSent++;
  }

  @override
  Future<bool> reloadEmailVerified() async => emailVerified;

  static String _cleanUsername(String raw) {
    final trimmed = raw.trim();
    return trimmed.startsWith('@') ? trimmed.substring(1).trim() : trimmed;
  }
}
