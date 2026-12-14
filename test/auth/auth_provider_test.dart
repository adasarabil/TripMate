import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:tripmate/app/step22_routes.dart';
import 'package:tripmate/data/auth_provider.dart';
import 'package:tripmate/data/expense_store.dart';
import 'package:tripmate/data/group_store.dart';
import 'package:tripmate/data/places_store.dart';
import 'package:tripmate/data/settings_provider.dart';
import 'package:tripmate/data/trip_store.dart';
import 'package:tripmate/data/user_store.dart';
import 'package:tripmate/models/app_user.dart';
import 'package:tripmate/services/auth_service.dart';
import 'package:tripmate/services/service_exception.dart';

import '../helpers/fake_auth_service.dart';
import '../helpers/fake_expense_service.dart';
import '../helpers/fake_group_service.dart';
import '../helpers/fake_places_service.dart';
import '../helpers/fake_preferences_service.dart';
import '../helpers/fake_trip_service.dart';
import '../helpers/fake_user_service.dart';
import '../helpers/test_app.dart';

void main() {
  group('mapFirebaseAuthException', () {
    test('maps every expected Firebase Auth error code to a clear message', () {
      for (final entry in {
        'invalid-credential': 'Incorrect email or password. Please try again.',
        'wrong-password': 'Incorrect email or password. Please try again.',
        'user-not-found': 'No account found with that email address.',
        'email-already-in-use': 'An account with this email already exists.',
        'weak-password': 'Password is too weak. Use at least 6 characters.',
        'invalid-email': 'Please enter a valid email address.',
        'user-disabled': 'This account has been disabled.',
        'too-many-requests':
            'Too many attempts. Please wait a moment and try again.',
        'network-request-failed':
            'Network error. Check your internet connection and try again.',
        'unknown-code': 'Authentication failed. Please try again.',
      }.entries) {
        final mapped = mapFirebaseAuthException(
          FirebaseAuthException(code: entry.key),
        );
        expect(mapped.message, entry.value);
      }
    });
  });

  group('AuthProvider', () {
    late FakeUserService userService;
    late FakeAuthService authService;
    late SettingsProvider settings;
    late UserStore userStore;

    setUp(() {
      userService = FakeUserService.seeded();
      authService = FakeAuthService.seeded(userService: userService);
      settings = SettingsProvider(FakePreferencesService());
      userStore = UserStore(userService);
    });

    tearDown(() async {
      await authService.dispose();
      await userService.dispose();
      settings.dispose();
      userStore.dispose();
    });

    test('signIn authenticates user, caches profile and syncs currency', () async {
      await userService.upsertUser(
        (await userService.getUser('ada'))!.copyWith(
          defaultCurrencyCode: 'TRY',
        ),
      );
      final provider = AuthProvider(
        authService: authService,
        userService: userService,
        settingsProvider: settings,
        userStore: userStore,
      );
      addTearDown(provider.dispose);

      expect(provider.status, AuthStatus.unauthenticated);
      final ok = await provider.signIn(
        email: 'ada@example.com',
        password: 'tripmate123',
      );

      expect(ok, isTrue);
      expect(provider.status, AuthStatus.authenticated);
      expect(provider.currentUid, 'ada');
      expect(provider.currentUser?.firstName, 'Ada');
      expect(userStore.byId('ada'), isNotNull);
      expect(settings.defaultCurrencyCode, 'TRY');
    });

    test('signUp creates user and rejects duplicate username without signing in', () async {
      final provider = AuthProvider(
        authService: authService,
        userService: userService,
        settingsProvider: settings,
        userStore: userStore,
      );
      addTearDown(provider.dispose);

      final duplicate = await provider.signUp(
        username: '@AdaSarabil',
        email: 'brandnew@example.com',
        password: 'password123',
      );
      expect(duplicate, isFalse);
      expect(provider.errorMessage, 'That username is already taken.');
      expect(provider.status, AuthStatus.unauthenticated);
      expect(authService.currentUid, isNull);

      final created = await provider.signUp(
        username: 'denizk',
        email: 'deniz@example.com',
        password: 'password123',
      );
      expect(created, isTrue);
      expect(provider.status, AuthStatus.authenticated);
      expect(provider.currentUser?.username, 'denizk');
      expect(await userService.findByUsername('denizk'), isNotNull);
    });

    test('restores active session on startup and retries profile errors', () async {
      userService.readError = const DataServiceException('Offline.');
      final persistedAuth = FakeAuthService.seeded(
        userService: userService,
        initialUid: 'ada',
      );
      addTearDown(persistedAuth.dispose);

      final provider = AuthProvider(
        authService: persistedAuth,
        userService: userService,
        settingsProvider: settings,
        userStore: userStore,
      );
      addTearDown(provider.dispose);

      await pumpEventQueue();
      expect(provider.status, AuthStatus.authenticated);
      expect(provider.profileErrorMessage, 'Offline.');

      userService.readError = null;
      await provider.retryLoadProfile();
      expect(provider.profileErrorMessage, isNull);
      expect(provider.currentUser?.id, 'ada');
    });

    test('updateDefaultCurrency updates both UserService and SettingsProvider', () async {
      final provider = AuthProvider(
        authService: authService,
        userService: userService,
        settingsProvider: settings,
        userStore: userStore,
      );
      addTearDown(provider.dispose);

      await provider.signIn(
        email: 'ada@example.com',
        password: 'tripmate123',
      );
      await provider.updateDefaultCurrency('gbp');

      expect(provider.currentUser?.defaultCurrencyCode, 'GBP');
      expect(settings.defaultCurrencyCode, 'GBP');
      expect((await userService.getUser('ada'))?.defaultCurrencyCode, 'GBP');
    });
  });

  group('AuthGate, route guards and AppRoute.logOut', () {
    testWidgets('AuthGate shows profile error with Retry and Log Out', (
      tester,
    ) async {
      final userService = FakeUserService.seeded()
        ..readError = const DataServiceException('Profile unreachable.');
      final authService = FakeAuthService.seeded(
        userService: userService,
        initialUid: 'ada',
      );

      await tester.pumpWidget(
        buildTestApp(authService: authService, userService: userService),
      );
      await tester.pumpAndSettle();

      expect(find.text('Profile unreachable.'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Retry'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Log Out'), findsOneWidget);

      userService.readError = null;
      await tester.tap(find.widgetWithText(OutlinedButton, 'Retry'));
      await tester.pumpAndSettle();

      expect(find.text('My Trips'), findsOneWidget);
      expect(find.text('Hi, Ada!'), findsOneWidget);
    });

    testWidgets('protected routes redirect unauthenticated users to Log In', (
      tester,
    ) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(buildTestApp(navigatorKey: navigator));
      await tester.pumpAndSettle();
      expect(find.text('TripMate'), findsOneWidget);

      navigator.currentState!.pushNamed<void>(AppRoute.home);
      await tester.pumpAndSettle();
      expect(find.text('Welcome back'), findsOneWidget);

      navigator.currentState!.pushNamed<void>(AppRoute.settings);
      await tester.pumpAndSettle();
      expect(find.text('Welcome back'), findsOneWidget);
    });

    testWidgets('AppRoute.logOut clears all stores and opens Log In', (
      tester,
    ) async {
      final userService = FakeUserService.seeded();
      final authService = FakeAuthService.seeded(
        userService: userService,
        initialUid: 'ada',
      );
      final userStore = UserStore(userService);
      final tripStore = TripStore(service: FakeTripService.seeded());
      final groupStore = GroupStore(
        service: FakeGroupService.seeded(),
        userStore: userStore,
      );
      final placesStore = PlacesStore(
        service: FakePlacesService.seeded(),
        userStore: userStore,
      );
      final expenseStore = ExpenseStore(
        service: FakeExpenseService.seeded(),
        userStore: userStore,
      );

      await tester.pumpWidget(
        buildTestApp(
          authService: authService,
          userService: userService,
          userStore: userStore,
          tripStore: tripStore,
          groupStore: groupStore,
          placesStore: placesStore,
          expenseStore: expenseStore,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('My Trips'), findsOneWidget);
      expect(tripStore.trips, isNotEmpty);
      expect(groupStore.visibleGroups, isNotEmpty);

      final ctx = tester.element(find.text('My Trips'));
      ctx.read<SettingsProvider>().selectTab(AppMainTab.profile);
      await AppRoute.logOut(ctx);
      await tester.pumpAndSettle();

      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Signed out.'), findsOneWidget);
      expect(tripStore.trips, isEmpty);
      expect(groupStore.visibleGroups, isEmpty);
      expect(userStore.byId('ada'), isNull);
      expect(placesStore.logCountForTrips({'interrail-summer'}), 0);
      expect(expenseStore.expensesFor('interrail-summer'), isEmpty);
    });
  });

  group('User isolation in stores', () {
    test('new user sees empty groups and trips until joining via invite code', () async {
      final userService = FakeUserService.seeded();
      final authService = FakeAuthService.seeded(userService: userService);
      final groupService = FakeGroupService.seeded();
      final tripService = FakeTripService.seeded();

      final signedUp = await authService.signUp(
        username: 'solo_traveler',
        email: 'solo@example.com',
        password: 'password123',
      );
      final newUid = signedUp.id;
      expect(
        const AppUser(
          id: 'check',
          username: 'solo_traveler',
          displayName: 'solo_traveler',
          email: 'solo@example.com',
        ).usernameLower,
        'solo_traveler',
      );

      final groupStore = GroupStore(service: groupService)..bindUser(newUid);
      final tripStore = TripStore(service: tripService)..bindUser(newUid);
      addTearDown(groupStore.dispose);
      addTearDown(tripStore.dispose);
      await pumpEventQueue();

      expect(groupStore.visibleGroups, isEmpty);
      expect(tripStore.trips, isEmpty);

      final (joinResult, groupId) = await groupStore.joinWithCode('TRP-7M2Q');
      expect(joinResult, JoinResult.joined);
      expect(groupId, 'cappadocia-crew');
      expect(groupStore.visibleGroups.map((g) => g.id), ['cappadocia-crew']);
    });
  });
}
