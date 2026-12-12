import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app/demo_session.dart';
import 'app/step22_routes.dart';
import 'data/expense_store.dart';
import 'data/group_store.dart';
import 'data/places_store.dart';
import 'data/settings_provider.dart';
import 'data/trip_store.dart';
import 'firebase_options.dart';
import 'services/preferences_service.dart';
import 'ui/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const TripMateApp());
}

class TripMateApp extends StatelessWidget {
  const TripMateApp({
    super.key,
    this.demoSession,
    this.settingsProvider,
    this.preferencesService,
    this.tripStore,
    this.groupStore,
    this.placesStore,
    this.expenseStore,
    this.initialRoute = AppRoute.welcome,
    this.navigatorKey,
  });

  final DemoSession? demoSession;
  final SettingsProvider? settingsProvider;
  final PreferencesService? preferencesService;
  final TripStore? tripStore;
  final GroupStore? groupStore;
  final PlacesStore? placesStore;
  final ExpenseStore? expenseStore;
  final String initialRoute;
  final GlobalKey<NavigatorState>? navigatorKey;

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
        if (tripStore != null)
          ChangeNotifierProvider<TripStore>.value(value: tripStore!)
        else
          ChangeNotifierProvider<TripStore>(create: (_) => TripStore()),
        if (groupStore != null)
          ChangeNotifierProvider<GroupStore>.value(value: groupStore!)
        else
          ChangeNotifierProvider<GroupStore>(create: (_) => GroupStore()),
        if (placesStore != null)
          ChangeNotifierProvider<PlacesStore>.value(value: placesStore!)
        else
          ChangeNotifierProvider<PlacesStore>(create: (_) => PlacesStore()),
        if (expenseStore != null)
          ChangeNotifierProvider<ExpenseStore>.value(value: expenseStore!)
        else
          ChangeNotifierProvider<ExpenseStore>(create: (_) => ExpenseStore()),
      ],
      builder: (context, _) {
        final themeMode = context.select(
          (DemoSession session) => session.themeMode,
        );
        final languageCode = context.select(
          (DemoSession session) => session.languageCode,
        );
        return MaterialApp(
          title: 'TripMate',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: themeMode,
          locale: Locale(languageCode),
          navigatorKey: navigatorKey,
          initialRoute: initialRoute,
          onGenerateRoute: AppRoute.generate,
        );
      },
    );
  }
}
