import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app/demo_session.dart';
import 'app/step22_routes.dart';
import 'data/expense_store.dart';
import 'data/group_store.dart';
import 'data/places_store.dart';
import 'data/settings_provider.dart';
import 'data/trip_store.dart';
import 'data/user_store.dart';
import 'firebase_options.dart';
import 'services/expense_service.dart';
import 'services/group_service.dart';
import 'services/places_service.dart';
import 'services/preferences_service.dart';
import 'services/trip_service.dart';
import 'services/user_service.dart';
import 'ui/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  final preferencesService = SharedPrefsPreferencesService();
  final settingsProvider = SettingsProvider(preferencesService);
  await settingsProvider.load();

  final userStore = UserStore(FirestoreUserService());
  final demoSession = DemoSession()
    ..setDefaultCurrencyCode(settingsProvider.defaultCurrencyCode);
  final activeUserId = demoSession.currentUserId;

  final groupStore = GroupStore(
    service: FirestoreGroupService(),
    userStore: userStore,
  )..bindUser(activeUserId);
  final tripStore = TripStore(service: FirestoreTripService())
    ..bindUser(activeUserId);
  final placesStore = PlacesStore(
    service: FirestorePlacesService(),
    userStore: userStore,
  );
  final expenseStore = ExpenseStore(
    service: FirestoreExpenseService(),
    userStore: userStore,
  );

  runApp(
    TripMateApp(
      demoSession: demoSession,
      settingsProvider: settingsProvider,
      userStore: userStore,
      tripStore: tripStore,
      groupStore: groupStore,
      placesStore: placesStore,
      expenseStore: expenseStore,
    ),
  );
}

class TripMateApp extends StatelessWidget {
  const TripMateApp({
    super.key,
    this.demoSession,
    this.settingsProvider,
    this.preferencesService,
    this.userStore,
    this.userService,
    this.tripStore,
    this.tripService,
    this.groupStore,
    this.groupService,
    this.placesStore,
    this.placesService,
    this.expenseStore,
    this.expenseService,
    this.initialRoute = AppRoute.welcome,
    this.navigatorKey,
  });

  final DemoSession? demoSession;
  final SettingsProvider? settingsProvider;
  final PreferencesService? preferencesService;
  final UserStore? userStore;
  final UserService? userService;
  final TripStore? tripStore;
  final TripService? tripService;
  final GroupStore? groupStore;
  final GroupService? groupService;
  final PlacesStore? placesStore;
  final PlacesService? placesService;
  final ExpenseStore? expenseStore;
  final ExpenseService? expenseService;
  final String initialRoute;
  final GlobalKey<NavigatorState>? navigatorKey;

  bool get _hasProvidedUserStore => userStore != null || userService != null;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        if (demoSession != null)
          ChangeNotifierProvider<DemoSession>.value(value: demoSession!)
        else
          ChangeNotifierProvider<DemoSession>(create: (_) => DemoSession()),
        if (settingsProvider != null)
          ChangeNotifierProvider<SettingsProvider>.value(
            value: settingsProvider!,
          )
        else
          ChangeNotifierProvider<SettingsProvider>(
            create: (_) => SettingsProvider(
              preferencesService ?? SharedPrefsPreferencesService(),
            ),
          ),
        if (userStore != null)
          ChangeNotifierProvider<UserStore>.value(value: userStore!)
        else
          ChangeNotifierProvider<UserStore>(
            create: (_) => UserStore(userService ?? FirestoreUserService()),
          ),
        if (tripStore != null)
          ChangeNotifierProvider<TripStore>.value(value: tripStore!)
        else
          ChangeNotifierProvider<TripStore>(
            create: (_) {
              final store = TripStore(service: tripService);
              if (tripService != null) store.bindUser(TripStore.demoUserId);
              return store;
            },
          ),
        if (groupStore != null)
          ChangeNotifierProvider<GroupStore>.value(value: groupStore!)
        else
          ChangeNotifierProvider<GroupStore>(
            create: (context) {
              final store = GroupStore(
                service: groupService,
                userStore: _hasProvidedUserStore
                    ? context.read<UserStore>()
                    : null,
              );
              if (groupService != null) store.bindUser(GroupStore.demoUserId);
              return store;
            },
          ),
        if (placesStore != null)
          ChangeNotifierProvider<PlacesStore>.value(value: placesStore!)
        else
          ChangeNotifierProvider<PlacesStore>(
            create: (context) => PlacesStore(
              service: placesService,
              userStore: _hasProvidedUserStore
                  ? context.read<UserStore>()
                  : null,
            ),
          ),
        if (expenseStore != null)
          ChangeNotifierProvider<ExpenseStore>.value(value: expenseStore!)
        else
          ChangeNotifierProvider<ExpenseStore>(
            create: (context) => ExpenseStore(
              service: expenseService,
              userStore: _hasProvidedUserStore
                  ? context.read<UserStore>()
                  : null,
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
        return _TripLogsBinder(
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
          ),
        );
      },
    );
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
