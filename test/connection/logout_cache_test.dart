import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tripmate/app/step22_routes.dart';
import 'package:tripmate/data/auth_provider.dart';
import 'package:tripmate/services/local_cache_service.dart';

import '../helpers/fake_auth_service.dart';
import '../helpers/fake_connection_service.dart';
import '../helpers/fake_user_service.dart';
import '../helpers/test_app.dart';

class _FakeCache implements LocalCacheService {
  var clears = 0;
  Completer<void>? pending;
  Object? error;

  @override
  Future<void> clear() async {
    clears++;
    if (error case final error?) throw error;
    await pending?.future;
  }
}

void main() {
  late _FakeCache cache;
  late FakeConnectionService connection;
  late FakeAuthService authService;
  late FakeUserService users;

  setUp(() {
    cache = _FakeCache();
    connection = FakeConnectionService();
    users = FakeUserService.seeded();
    authService = FakeAuthService.seeded(userService: users, initialUid: 'ada');
  });

  AuthProvider newAuth() => AuthProvider(
    authService: authService,
    userService: users,
    localCache: cache,
  );

  /// Opens the app as Ada and starts logging out, [taps] times in a row.
  Future<AuthProvider> startLogOut(WidgetTester tester, {int taps = 1}) async {
    final auth = newAuth();
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      buildTestApp(
        authProvider: auth,
        authService: authService,
        userService: users,
        connectionService: connection,
        initialRoute: AppRoute.home,
      ),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(Scaffold).last);
    for (var i = 0; i < taps; i++) {
      unawaited(AppRoute.logOut(context));
    }
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    return auth;
  }

  testWidgets('logging out clears the cached records', (tester) async {
    final auth = await startLogOut(tester);

    expect(find.text('Changes not sent yet'), findsNothing);
    expect(cache.clears, 1);
    expect(auth.isAuthenticated, isFalse);
    expect(find.text('Welcome back'), findsOneWidget);
  });

  testWidgets('unsent changes are kept when the user stays logged in', (
    tester,
  ) async {
    connection.holdPendingWrites();
    final auth = await startLogOut(tester);
    expect(find.text('Changes not sent yet'), findsOneWidget);

    await tester.tap(find.text('Stay logged in'));
    await tester.pumpAndSettle();

    expect(cache.clears, 0);
    expect(auth.isAuthenticated, isTrue);
  });

  testWidgets('unsent changes can be given up', (tester) async {
    connection.holdPendingWrites();
    final auth = await startLogOut(tester);

    await tester.tap(find.text('Log out anyway'));
    await tester.pumpAndSettle();

    expect(cache.clears, 1);
    expect(auth.isAuthenticated, isFalse);
  });

  testWidgets('tapping log out again while it runs does nothing', (
    tester,
  ) async {
    connection.holdPendingWrites();
    await startLogOut(tester, taps: 2);
    expect(find.text('Changes not sent yet'), findsOneWidget);

    await tester.tap(find.text('Stay logged in'));
    await tester.pumpAndSettle();
    expect(find.text('Changes not sent yet'), findsNothing);

    // Staying logged in does not block logging out later.
    connection.finishPendingWrites();
    unawaited(AppRoute.logOut(tester.element(find.byType(Scaffold).last)));
    await tester.pumpAndSettle();
    expect(cache.clears, 1);
    expect(find.text('Welcome back'), findsOneWidget);
  });

  testWidgets('the session only ends once the cache is empty', (tester) async {
    cache.pending = Completer<void>();
    final auth = newAuth();
    addTearDown(auth.dispose);
    await tester.pump();

    final signingOut = auth.signOut();
    await tester.pump();
    expect(auth.isAuthenticated, isTrue);

    cache.pending!.complete();
    await signingOut;
    expect(auth.isAuthenticated, isFalse);
  });

  testWidgets('a failing cache does not block logging out', (tester) async {
    cache.error = StateError('storage');
    final auth = newAuth();
    addTearDown(auth.dispose);
    await tester.pump();

    await auth.signOut();
    expect(auth.isAuthenticated, isFalse);
  });
}
