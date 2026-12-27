import 'package:material_ui/material_ui.dart';
import 'package:tripmate/app/step22_routes.dart';
import 'package:tripmate/data/auth_provider.dart';
import 'package:tripmate/data/connection_store.dart';
import 'package:tripmate/data/expense_store.dart';
import 'package:tripmate/data/group_store.dart';
import 'package:tripmate/data/places_store.dart';
import 'package:tripmate/data/settings_provider.dart';
import 'package:tripmate/data/trip_store.dart';
import 'package:tripmate/data/user_store.dart';
import 'package:tripmate/main.dart';
import 'package:tripmate/services/auth_service.dart';
import 'package:tripmate/services/connection_service.dart';
import 'package:tripmate/services/expense_service.dart';
import 'package:tripmate/services/group_service.dart';
import 'package:tripmate/services/in_memory_auth_service.dart';
import 'package:tripmate/services/places_service.dart';
import 'package:tripmate/services/preferences_service.dart';
import 'package:tripmate/services/trip_draft_service.dart';
import 'package:tripmate/services/trip_service.dart';
import 'package:tripmate/services/user_service.dart';

import 'fake_auth_service.dart';
import 'fake_connection_service.dart';
import 'fake_expense_service.dart';
import 'fake_group_service.dart';
import 'fake_places_service.dart';
import 'fake_preferences_service.dart';
import 'fake_trip_draft_service.dart';
import 'fake_trip_service.dart';
import 'fake_user_service.dart';

/// Builds [TripMateApp] with in-memory fakes so widget tests run without
/// initializing Firebase or touching device storage.
Widget buildTestApp({
  Key? key,
  AuthProvider? authProvider,
  AuthService? authService,
  SettingsProvider? settingsProvider,
  PreferencesService? preferencesService,
  UserStore? userStore,
  UserService? userService,
  TripStore? tripStore,
  TripService? tripService,
  TripDraftService? tripDraftService,
  GroupStore? groupStore,
  GroupService? groupService,
  PlacesStore? placesStore,
  PlacesService? placesService,
  ExpenseStore? expenseStore,
  ExpenseService? expenseService,
  ConnectionStore? connectionStore,
  ConnectionService? connectionService,
  String initialRoute = AppRoute.welcome,
  GlobalKey<NavigatorState>? navigatorKey,
}) {
  final resolvedUserService =
      userService ??
      (authService is InMemoryAuthService
          ? authService.userService
          : FakeUserService.seeded());
  final resolvedAuthService =
      authService ?? FakeAuthService.seeded(userService: resolvedUserService);

  return TripMateApp(
    key: key,
    authProvider: authProvider,
    authService: resolvedAuthService,
    settingsProvider: settingsProvider,
    preferencesService: preferencesService ?? FakePreferencesService(),
    userStore: userStore,
    userService: resolvedUserService,
    tripStore: tripStore,
    tripService: tripService ?? FakeTripService.seeded(),
    tripDraftService: tripDraftService ?? FakeTripDraftService(),
    groupStore: groupStore,
    groupService: groupService ?? FakeGroupService.seeded(),
    placesStore: placesStore,
    placesService: placesService ?? FakePlacesService.seeded(),
    expenseStore: expenseStore,
    expenseService: expenseService ?? FakeExpenseService.seeded(),
    connectionStore: connectionStore,
    connectionService: connectionService ?? FakeConnectionService(),
    initialRoute: initialRoute,
    navigatorKey: navigatorKey,
  );
}
