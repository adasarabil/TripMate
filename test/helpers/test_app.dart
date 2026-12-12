import 'package:material_ui/material_ui.dart';
import 'package:tripmate/app/demo_session.dart';
import 'package:tripmate/app/step22_routes.dart';
import 'package:tripmate/data/expense_store.dart';
import 'package:tripmate/data/group_store.dart';
import 'package:tripmate/data/places_store.dart';
import 'package:tripmate/data/settings_provider.dart';
import 'package:tripmate/data/trip_store.dart';
import 'package:tripmate/main.dart';
import 'package:tripmate/services/preferences_service.dart';

import 'fake_preferences_service.dart';

/// Builds [TripMateApp] with in-memory fakes so widget tests run without
/// initializing Firebase or touching device storage.
Widget buildTestApp({
  DemoSession? demoSession,
  SettingsProvider? settingsProvider,
  PreferencesService? preferencesService,
  TripStore? tripStore,
  GroupStore? groupStore,
  PlacesStore? placesStore,
  ExpenseStore? expenseStore,
  String initialRoute = AppRoute.welcome,
  GlobalKey<NavigatorState>? navigatorKey,
}) {
  return TripMateApp(
    demoSession: demoSession,
    settingsProvider: settingsProvider,
    preferencesService: preferencesService ?? FakePreferencesService(),
    tripStore: tripStore,
    groupStore: groupStore,
    placesStore: placesStore,
    expenseStore: expenseStore,
    initialRoute: initialRoute,
    navigatorKey: navigatorKey,
  );
}
