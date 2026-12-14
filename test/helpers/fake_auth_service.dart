import 'package:tripmate/data/demo_seed_data.dart';
import 'package:tripmate/models/app_user.dart';
import 'package:tripmate/services/auth_service.dart';
import 'package:tripmate/services/in_memory_auth_service.dart';
import 'package:tripmate/services/user_service.dart';

import 'fake_user_service.dart';

/// Controllable in-memory [AuthService] for unit and widget tests.
class FakeAuthService extends InMemoryAuthService {
  FakeAuthService({
    super.userService,
    super.credentials,
    super.initialUid,
  });

  /// Creates a [FakeAuthService] preloaded with [DemoSeedData.demoUsers]
  /// (`tripmate123` password).
  factory FakeAuthService.seeded({
    UserService? userService,
    String? initialUid,
    String defaultPassword = 'tripmate123',
  }) {
    final resolvedUsers = userService ?? FakeUserService.seeded();
    final credentials = <String, ({String uid, String password})>{};
    for (final raw in DemoSeedData.demoUsers) {
      final user = AppUser.fromJson(raw);
      if (user.email.isNotEmpty && user.id.isNotEmpty) {
        credentials[user.email.toLowerCase()] = (
          uid: user.id,
          password: defaultPassword,
        );
      }
    }
    return FakeAuthService(
      userService: resolvedUsers,
      credentials: credentials,
      initialUid: initialUid,
    );
  }

  /// Error thrown on `signIn`, `signUp`, or `signOut` when non-null.
  Object? authError;

  @override
  void beforeAuthAction() {
    final failure = authError;
    if (failure != null) {
      throw mapFirebaseAuthException(failure);
    }
  }

  /// Simulates an external auth-state change (e.g. restored session or
  /// token revocation).
  void emitUid(String? uid) => setCurrentUid(uid);
}
