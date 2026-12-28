import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app/step22_routes.dart';
import 'data/auth_provider.dart';
import 'data/connection_store.dart';
import 'data/expense_store.dart';
import 'data/group_store.dart';
import 'data/places_store.dart';
import 'data/settings_provider.dart';
import 'data/trip_store.dart';
import 'data/user_store.dart';
import 'firebase_options.dart';
import 'models/app_user.dart';
import 'services/auth_service.dart';
import 'services/connection_service.dart';
import 'services/expense_service.dart';
import 'services/group_service.dart';
import 'services/in_memory_auth_service.dart';
import 'services/in_memory_expense_service.dart';
import 'services/in_memory_group_service.dart';
import 'services/in_memory_places_service.dart';
import 'services/in_memory_trip_service.dart';
import 'services/in_memory_user_service.dart';
import 'services/local_cache_service.dart';
import 'services/places_service.dart';
import 'services/preferences_service.dart';
import 'services/seed_service.dart';
import 'services/trip_draft_service.dart';
import 'services/trip_service.dart';
import 'services/user_service.dart';
import 'ui/app_theme.dart';
import 'ui/offline_banner.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // Keep a local copy of the data so screens still open without a
  // connection; writes made offline are queued and sent later. This must be
  // set before the first Firestore call.
  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: true,
    cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
  );

  final preferencesService = SharedPrefsPreferencesService();
  final settingsProvider = SettingsProvider(preferencesService);
  await settingsProvider.load();

  final userService = FirestoreUserService();
  final userStore = UserStore(userService);
  final authService = FirebaseAuthService(userService: userService);
  final authProvider = AuthProvider(
    authService: authService,
    userService: userService,
    settingsProvider: settingsProvider,
    userStore: userStore,
    localCache: DeviceCacheService(),
  );

  final groupStore = GroupStore(
    service: FirestoreGroupService(),
    userService: userService,
    userStore: userStore,
  );
  final tripStore = TripStore(service: FirestoreTripService());
  final placesStore = PlacesStore(
    service: FirestorePlacesService(seedService: FirestoreSeedService()),
    userStore: userStore,
  );
  final expenseStore = ExpenseStore(
    service: FirestoreExpenseService(),
    userStore: userStore,
  );
  final connectionStore = ConnectionStore(
    service: FirestoreConnectionService(),
  );

  runApp(
    TripMateApp(
      preferencesService: preferencesService,
      settingsProvider: settingsProvider,
      userService: userService,
      userStore: userStore,
      authService: authService,
      authProvider: authProvider,
      tripStore: tripStore,
      groupStore: groupStore,
      placesStore: placesStore,
      expenseStore: expenseStore,
      connectionStore: connectionStore,
    ),
  );
}

class TripMateApp extends StatelessWidget {
  const TripMateApp({
    super.key,
    this.authProvider,
    this.authService,
    this.settingsProvider,
    this.preferencesService,
    this.userStore,
    this.userService,
    this.tripStore,
    this.tripService,
    this.tripDraftService,
    this.groupStore,
    this.groupService,
    this.placesStore,
    this.placesService,
    this.expenseStore,
    this.expenseService,
    this.connectionStore,
    this.connectionService,
    this.initialRoute = AppRoute.welcome,
    this.navigatorKey,
  });

  final AuthProvider? authProvider;
  final AuthService? authService;
  final SettingsProvider? settingsProvider;
  final PreferencesService? preferencesService;
  final UserStore? userStore;
  final UserService? userService;
  final TripStore? tripStore;
  final TripService? tripService;
  final TripDraftService? tripDraftService;
  final GroupStore? groupStore;
  final GroupService? groupService;
  final PlacesStore? placesStore;
  final PlacesService? placesService;
  final ExpenseStore? expenseStore;
  final ExpenseService? expenseService;
  final ConnectionStore? connectionStore;
  final ConnectionService? connectionService;
  final String initialRoute;
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<UserService>(
          create: (_) {
            if (userService != null) return userService!;
            final providedAuth = authService;
            if (providedAuth is InMemoryAuthService) {
              return providedAuth.userService;
            }
            return InMemoryUserService.seeded();
          },
        ),
        if (authService != null)
          Provider<AuthService>.value(value: authService!)
        else
          Provider<AuthService>(
            create: (context) => InMemoryAuthService.seeded(
              userService: context.read<UserService>(),
            ),
          ),
        if (settingsProvider != null)
          ChangeNotifierProvider<SettingsProvider>.value(
            value: settingsProvider!,
          )
        else
          ChangeNotifierProvider<SettingsProvider>(
            create: (_) => SettingsProvider(
              preferencesService ?? SharedPrefsPreferencesService(),
            )..load(),
          ),
        if (userStore != null)
          ChangeNotifierProvider<UserStore>.value(value: userStore!)
        else
          ChangeNotifierProvider<UserStore>(
            create: (context) => UserStore(context.read<UserService>()),
          ),
        if (authProvider != null)
          ChangeNotifierProvider<AuthProvider>.value(value: authProvider!)
        else
          ChangeNotifierProvider<AuthProvider>(
            create: (context) => AuthProvider(
              authService: context.read<AuthService>(),
              userService: context.read<UserService>(),
              settingsProvider: context.read<SettingsProvider>(),
              userStore: context.read<UserStore>(),
            ),
          ),
        if (tripStore != null)
          ChangeNotifierProvider<TripStore>.value(value: tripStore!)
        else
          ChangeNotifierProvider<TripStore>(
            create: (_) => TripStore(
              service: tripService ?? InMemoryTripService.seeded(),
              now: tripService == null ? () => DateTime(2027, 7) : null,
            ),
          ),
        Provider<TripDraftService>(
          create: (_) => tripDraftService ?? SharedPrefsTripDraftService(),
        ),
        if (groupStore != null)
          ChangeNotifierProvider<GroupStore>.value(value: groupStore!)
        else
          ChangeNotifierProvider<GroupStore>(
            create: (context) => GroupStore(
              service: groupService ?? InMemoryGroupService.seeded(),
              userService: context.read<UserService>(),
              userStore: context.read<UserStore>(),
            ),
          ),
        if (placesStore != null)
          ChangeNotifierProvider<PlacesStore>.value(value: placesStore!)
        else
          ChangeNotifierProvider<PlacesStore>(
            create: (context) => PlacesStore(
              service: placesService ?? InMemoryPlacesService.seeded(),
              userStore: context.read<UserStore>(),
            ),
          ),
        if (expenseStore != null)
          ChangeNotifierProvider<ExpenseStore>.value(value: expenseStore!)
        else
          ChangeNotifierProvider<ExpenseStore>(
            create: (context) => ExpenseStore(
              service: expenseService ?? InMemoryExpenseService.seeded(),
              userStore: context.read<UserStore>(),
            ),
          ),
        if (connectionStore != null)
          ChangeNotifierProvider<ConnectionStore>.value(value: connectionStore!)
        else
          ChangeNotifierProvider<ConnectionStore>(
            create: (_) => ConnectionStore(
              service: connectionService ?? InMemoryConnectionService(),
            ),
          ),
      ],
      builder: (context, _) {
        final themeMode = context.select(
          (SettingsProvider settings) => settings.themeMode,
        );
        final languageCode = context.select(
          (SettingsProvider settings) => settings.languageCode,
        );
        return _SessionBinder(
          child: _TripLogsBinder(
            child: _ReconnectBinder(
              child: MaterialApp(
                title: 'TripMate',
                debugShowCheckedModeBanner: false,
                theme: AppTheme.light,
                darkTheme: AppTheme.dark,
                themeMode: themeMode,
                locale: Locale(languageCode),
                navigatorKey: navigatorKey,
                initialRoute: initialRoute,
                onGenerateRoute: AppRoute.generate,
                builder: (context, child) =>
                    OfflineBanner(child: child ?? const SizedBox.shrink()),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Keeps [GroupStore], [TripStore], [UserStore], and [ConnectionStore] synchronized with the
/// signed-in user in [AuthProvider] without mutating stores during `build`.
class _SessionBinder extends StatefulWidget {
  const _SessionBinder({required this.child});

  final Widget child;

  @override
  State<_SessionBinder> createState() => _SessionBinderState();
}

class _SessionBinderState extends State<_SessionBinder> {
  String? _boundUid;
  String? _seededUserKey;

  void _syncSession(String? uid, AppUser? user) {
    final userKey = user == null
        ? null
        : '${user.id}:${user.defaultCurrencyCode}';
    if (uid == _boundUid && userKey == _seededUserKey) {
      return;
    }

    if (uid == null) {
      if (_boundUid == null) {
        _seededUserKey = null;
        return;
      }
      _boundUid = null;
      _seededUserKey = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.read<ConnectionStore>().clear();
        context.read<ExpenseStore>().clear();
        context.read<PlacesStore>().clear();
        context.read<TripStore>().clear();
        context.read<GroupStore>().clear();
        context.read<UserStore>().clear();
      });
      return;
    }

    _boundUid = uid;
    _seededUserKey = userKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (user != null) {
        context.read<UserStore>().putUser(user);
      }
      context.read<GroupStore>().bindUser(uid);
      context.read<TripStore>().bindUser(uid);
      context.read<ConnectionStore>().bindUser(uid);
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = context.select(
      (AuthProvider auth) => (
        uid: auth.isAuthenticated ? auth.currentUid : null,
        user: auth.isAuthenticated ? auth.currentUser : null,
      ),
    );
    _syncSession(session.uid, session.user);
    return widget.child;
  }
}

/// Loads what failed while offline again once the connection is back. Live
/// Firestore lists refresh by themselves; the nearby catalog is read once.
class _ReconnectBinder extends StatefulWidget {
  const _ReconnectBinder({required this.child});

  final Widget child;

  @override
  State<_ReconnectBinder> createState() => _ReconnectBinderState();
}

class _ReconnectBinderState extends State<_ReconnectBinder> {
  var _wasOffline = false;

  @override
  Widget build(BuildContext context) {
    final offline = context.select((ConnectionStore s) => s.isOffline);
    if (_wasOffline && !offline) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.read<PlacesStore>().retryFailedNearby();
      });
    }
    _wasOffline = offline;
    return widget.child;
  }
}

/// Keeps [PlacesStore.bindTripLogs] synced with the trip IDs currently loaded
/// in [TripStore] without triggering store mutations during `build`.
class _TripLogsBinder extends StatefulWidget {
  const _TripLogsBinder({required this.child});

  final Widget child;

  @override
  State<_TripLogsBinder> createState() => _TripLogsBinderState();
}

class _TripLogsBinderState extends State<_TripLogsBinder> {
  List<String>? _boundTripIds;

  void _scheduleBind(List<String> tripIds) {
    if (_boundTripIds != null && listEquals(_boundTripIds, tripIds)) {
      return;
    }
    _boundTripIds = List.unmodifiable(tripIds);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<PlacesStore>().bindTripLogs(tripIds);
    });
  }

  @override
  Widget build(BuildContext context) {
    final tripState = context.select(
      (TripStore store) => (
        isLoading: store.isLoading,
        idsKey: store.trips.map((trip) => trip.id).join('\u0000'),
      ),
    );
    if (!tripState.isLoading || tripState.idsKey.isNotEmpty) {
      final tripIds = tripState.idsKey.isEmpty
          ? const <String>[]
          : tripState.idsKey.split('\u0000');
      _scheduleBind(tripIds);
    }
    return widget.child;
  }
}
