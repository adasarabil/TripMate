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
import 'package:tripmate/services/geocoding_service.dart';
import 'package:tripmate/services/service_exception.dart';
import 'package:tripmate/ui/app_theme.dart';

import '../helpers/fake_auth_service.dart';
import '../helpers/fake_places_service.dart';
import '../helpers/fake_preferences_service.dart';
import '../helpers/fake_user_service.dart';

const _trip = 'interrail-summer';

/// Finds nothing unless [point] is set, so no test reaches the real map
/// search.
class _FakeGeocoder implements GeocodingService {
  _FakeGeocoder([this.point]);

  final GeoPoint? point;
  final queries = <String>[];

  @override
  Future<GeoPoint?> locate(String query) async {
    queries.add(query);
    return point;
  }
}

Finder _filled(String label) => find.widgetWithText(FilledButton, label);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<PlacesStore> _open(
  WidgetTester tester,
  String route,
  Object arguments, {
  GeocodingService? geocoder,
}) async {
  tester.view.physicalSize = const Size(430, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final userService = FakeUserService.seeded();
  final authService = FakeAuthService.seeded(
    userService: userService,
    initialUid: 'ada',
  );
  final userStore = UserStore(userService);
  final settings = SettingsProvider(FakePreferencesService());
  final auth = AuthProvider(
    authService: authService,
    userService: userService,
    settingsProvider: settings,
    userStore: userStore,
  );
  final places = PlacesStore(
    service: FakePlacesService.seeded(),
    userStore: userStore,
  );
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: userStore),
        ChangeNotifierProvider.value(value: auth),
        ChangeNotifierProvider(create: (_) => TripStore()),
        ChangeNotifierProvider(create: (_) => GroupStore()),
        ChangeNotifierProvider.value(value: places),
        ChangeNotifierProvider(create: (_) => ExpenseStore()),
        Provider<GeocodingService>.value(value: geocoder ?? _FakeGeocoder()),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        navigatorKey: navigator,
        initialRoute: AppRoute.home,
        onGenerateRoute: AppRoute.generate,
      ),
    ),
  );
  await tester.pumpAndSettle();
  navigator.currentState!.pushNamed<void>(route, arguments: arguments);
  await tester.pumpAndSettle();
  return places;
}

void main() {
  testWidgets('Itinerary validates and adds an activity to the chosen day', (
    tester,
  ) async {
    await _open(tester, AppRoute.itinerary, const CityStopArgs(_trip, 'rome'));

    expect(find.text('Hotel Roma'), findsOneWidget);
    expect(find.text('Day 3'), findsOneWidget);
    expect(find.text('Colosseum tour'), findsOneWidget);

    await _tap(tester, find.text('Day 2'));
    expect(find.text('Colosseum tour'), findsNothing);
    expect(find.text('Vatican Museums'), findsOneWidget);

    await _tap(tester, find.byTooltip('Add activity'));
    expect(find.text('Add Activity'), findsOneWidget);
    expect(find.text('Day 2 · 13 Jul'), findsOneWidget);

    await _tap(tester, _filled('Add to Itinerary'));
    expect(find.text('Please enter a title'), findsOneWidget);
    expect(find.text('Please choose a time'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('activity-title')), 'Gelato');
    await _tap(tester, find.byKey(const Key('activity-time')));
    await _tap(tester, find.text('OK'));
    expect(find.text('09:00'), findsOneWidget);
    await _tap(tester, _filled('Add to Itinerary'));

    expect(find.text('Add Activity'), findsNothing);
    final gelato = tester.getTopLeft(find.text('Gelato')).dy;
    final vatican = tester.getTopLeft(find.text('Vatican Museums')).dy;
    expect(gelato, lessThan(vatican));

    await _tap(tester, find.byTooltip('Remove Gelato'));
    await _tap(tester, find.text('Cancel'));
    expect(find.text('Gelato'), findsOneWidget);
    await _tap(tester, find.byTooltip('Remove Gelato'));
    await _tap(tester, _filled('Remove'));
    expect(find.text('Gelato'), findsNothing);
  });

  testWidgets('Places tab filters, logs and removes a place', (tester) async {
    final places = await _open(tester, AppRoute.tripDetail, _trip);

    await _tap(tester, find.text('Places'));
    final count = places.logCountForTrips({_trip});
    expect(count, greaterThan(0));
    expect(find.text('Colosseum'), findsOneWidget);
    expect(find.text('Da Enzo al 29'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is Image && w.image is NetworkImage),
      findsWidgets,
    );

    await _tap(tester, find.text('Food'));
    expect(find.text('Colosseum'), findsNothing);
    expect(find.text('Da Enzo al 29'), findsOneWidget);

    await _tap(tester, find.byTooltip('Add place log'));
    await _tap(tester, _filled('Save Log'));
    expect(find.text('Please enter a place name'), findsOneWidget);
    expect(find.text('Please choose a rating'), findsOneWidget);
    expect(places.logCountForTrips({_trip}), count);

    await tester.enterText(find.byKey(const Key('log-name')), 'Pantheon');
    await _tap(tester, find.text('Activity').last);
    await _tap(tester, find.byTooltip('4 stars'));
    await _tap(tester, _filled('Save Log'));

    expect(find.text('Add Place Log'), findsNothing);
    expect(find.text('Pantheon'), findsOneWidget);
    expect(find.text('Colosseum'), findsOneWidget);
    expect(places.logCountForTrips({_trip}), count + 1);

    await _tap(tester, find.byTooltip('Remove Pantheon'));
    await _tap(tester, _filled('Remove'));
    expect(find.text('Pantheon'), findsNothing);
    expect(find.text('Place log removed.'), findsOneWidget);
    expect(places.logCountForTrips({_trip}), count);
  });

  testWidgets('Editing a place log saves the new rating and note', (
    tester,
  ) async {
    final places = await _open(tester, AppRoute.tripDetail, _trip);
    await _tap(tester, find.text('Places'));

    await _tap(tester, find.byTooltip('Edit Da Enzo al 29'));
    expect(find.text('Edit Place Log'), findsOneWidget);
    final name = tester.widget<TextFormField>(
      find.byKey(const Key('log-name')),
    );
    expect(name.controller!.text, 'Da Enzo al 29');

    await _tap(tester, find.byTooltip('3 stars'));
    await tester.enterText(find.byKey(const Key('log-note')), 'Busy at 8.');
    await _tap(tester, _filled('Save Changes'));

    expect(find.text('Edit Place Log'), findsNothing);
    expect(find.text('Busy at 8.'), findsOneWidget);
    expect(find.text('Place log updated.'), findsOneWidget);
    final log = places.logForPlace(_trip, 'rome-da-enzo');
    expect(log?.rating, 3);
    expect(log?.authorId, 'naz');
  });

  testWidgets('Nearby lists places nearest first', (tester) async {
    await _open(tester, AppRoute.nearby, const CityStopArgs(_trip, 'rome'));

    expect(find.text('Nearby · Rome'), findsOneWidget);
    final names = [
      'Gelateria del Teatro',
      'Trevi Fountain',
      'Colosseum',
      'Da Enzo al 29',
      'Vatican Museums',
    ];
    final tops = [
      for (final name in names) tester.getTopLeft(find.text(name)).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
    expect(find.text('350 m'), findsOneWidget);
    expect(find.text('1.4 km'), findsOneWidget);

    await _tap(tester, find.text('Food'));
    expect(find.text('Trevi Fountain'), findsNothing);
    expect(find.text('Da Enzo al 29'), findsOneWidget);
  });

  testWidgets('Nearby sorts by real distance once the hotel is found', (
    tester,
  ) async {
    // A hotel next to St. Peter's Square, so the Vatican is now nearest.
    final geocoder = _FakeGeocoder((latitude: 41.9022, longitude: 12.4539));
    await _open(
      tester,
      AppRoute.nearby,
      const CityStopArgs(_trip, 'rome'),
      geocoder: geocoder,
    );

    expect(geocoder.queries.first, contains('Hotel Roma'));
    expect(
      find.text('Sorted by straight-line distance from your hotel.'),
      findsOneWidget,
    );
    final names = [
      'Vatican Museums',
      'Gelateria del Teatro',
      'Trevi Fountain',
      'Da Enzo al 29',
      'Colosseum',
    ];
    final tops = [
      for (final name in names) tester.getTopLeft(find.text(name)).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
    expect(find.text('479 m'), findsOneWidget);
    expect(find.text('3.4 km'), findsOneWidget);
  });

  testWidgets('Nearby keeps saved distances when the hotel is not found', (
    tester,
  ) async {
    final geocoder = _FakeGeocoder();
    await _open(
      tester,
      AppRoute.nearby,
      const CityStopArgs(_trip, 'rome'),
      geocoder: geocoder,
    );

    // The hotel with its address, the address alone, then the hotel in
    // the city.
    expect(geocoder.queries, hasLength(3));
    expect(
      find.text('Hotel not found on the map, showing saved distances.'),
      findsOneWidget,
    );
    expect(find.text('350 m'), findsOneWidget);
  });

  testWidgets('Logging a nearby place prefills the form and marks it', (
    tester,
  ) async {
    final places = await _open(
      tester,
      AppRoute.nearby,
      const CityStopArgs(_trip, 'rome'),
    );

    expect(find.byTooltip('Log Da Enzo al 29'), findsNothing);
    await _tap(tester, find.byTooltip('Log Trevi Fountain'));

    expect(find.text('Add Place Log'), findsOneWidget);
    final name = tester.widget<TextFormField>(
      find.byKey(const Key('log-name')),
    );
    expect(name.controller!.text, 'Trevi Fountain');

    await _tap(tester, find.byTooltip('5 stars'));
    await _tap(tester, _filled('Save Log'));

    expect(find.text('Add Place Log'), findsNothing);
    expect(find.byTooltip('Log Trevi Fountain'), findsNothing);
    final log = places.logForPlace(_trip, 'rome-trevi');
    expect(log?.type, PlaceType.activity);
    expect(log?.stopId, 'rome');
  });

  testWidgets('Places tab shows an error and loads again on retry', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final userService = FakeUserService.seeded();
    final authService = FakeAuthService.seeded(
      userService: userService,
      initialUid: 'ada',
    );
    final userStore = UserStore(userService);
    final settings = SettingsProvider(FakePreferencesService());
    final auth = AuthProvider(
      authService: authService,
      userService: userService,
      settingsProvider: settings,
      userStore: userStore,
    );
    final service = FakePlacesService.seeded()
      ..readError = const DataServiceException('Service is down.');
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: userStore),
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider(create: (_) => TripStore()),
          ChangeNotifierProvider(create: (_) => GroupStore()),
          ChangeNotifierProvider(
            create: (_) => PlacesStore(service: service, userStore: userStore),
          ),
          ChangeNotifierProvider(create: (_) => ExpenseStore()),
          Provider<GeocodingService>.value(value: _FakeGeocoder()),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          navigatorKey: navigator,
          initialRoute: AppRoute.home,
          onGenerateRoute: AppRoute.generate,
        ),
      ),
    );
    await tester.pumpAndSettle();
    navigator.currentState!.pushNamed<void>(
      AppRoute.tripDetail,
      arguments: _trip,
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Places'));

    expect(find.text('Service is down.'), findsOneWidget);
    expect(find.text('Colosseum'), findsNothing);

    service.readError = null;
    await _tap(tester, find.text('Retry'));
    expect(find.text('Service is down.'), findsNothing);
    expect(find.text('Colosseum'), findsOneWidget);
  });

  testWidgets('Nearby reloads when a city stop is renamed and given a hotel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final userService = FakeUserService.seeded();
    final authService = FakeAuthService.seeded(
      userService: userService,
      initialUid: 'ada',
    );
    final userStore = UserStore(userService);
    final settings = SettingsProvider(FakePreferencesService());
    final auth = AuthProvider(
      authService: authService,
      userService: userService,
      settingsProvider: settings,
      userStore: userStore,
    );
    final trips = TripStore();
    await tester.pump(); // the sample trips arrive
    final stopId = (await trips.saveStop(
      _trip,
      name: 'Unknown City',
      arrival: DateTime(2027, 7, 12),
      departure: DateTime(2027, 7, 13),
      hotelName: '',
      hotelAddress: '',
    ))!;
    final places = PlacesStore(
      service: FakePlacesService.seeded(),
      userStore: userStore,
    );
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: userStore),
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider.value(value: trips),
          ChangeNotifierProvider(create: (_) => GroupStore()),
          ChangeNotifierProvider.value(value: places),
          ChangeNotifierProvider(create: (_) => ExpenseStore()),
          Provider<GeocodingService>.value(value: _FakeGeocoder()),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          navigatorKey: navigator,
          initialRoute: AppRoute.home,
          onGenerateRoute: AppRoute.generate,
        ),
      ),
    );
    await tester.pumpAndSettle();
    navigator.currentState!.pushNamed<void>(
      AppRoute.nearby,
      arguments: CityStopArgs(_trip, stopId),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Add a hotel to Unknown City to see places around it.'),
      findsOneWidget,
    );

    await _tap(tester, find.text('Edit city stop'));
    await tester.enterText(find.byKey(const Key('stop-city')), 'Rome');
    await tester.enterText(
      find.byKey(const Key('stop-hotel-name')),
      'Hotel Roma',
    );
    await _tap(tester, _filled('Save Stop'));

    expect(find.text('Nearby · Rome'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Gelateria del Teatro'), findsOneWidget);
  });

  testWidgets(
    'Write failure shows SnackBar and keeps the place log form open',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final userService = FakeUserService.seeded();
      final authService = FakeAuthService.seeded(
        userService: userService,
        initialUid: 'ada',
      );
      final userStore = UserStore(userService);
      final settings = SettingsProvider(FakePreferencesService());
      final auth = AuthProvider(
        authService: authService,
        userService: userService,
        settingsProvider: settings,
        userStore: userStore,
      );
      final service = FakePlacesService.seeded()
        ..writeError = const DataServiceException('Could not save right now.');
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: settings),
            ChangeNotifierProvider.value(value: userStore),
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider(create: (_) => TripStore()),
            ChangeNotifierProvider(create: (_) => GroupStore()),
            ChangeNotifierProvider(
              create: (_) => PlacesStore(service: service, userStore: userStore),
            ),
            ChangeNotifierProvider(create: (_) => ExpenseStore()),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            navigatorKey: navigator,
            initialRoute: AppRoute.home,
            onGenerateRoute: AppRoute.generate,
          ),
        ),
      );
      await tester.pumpAndSettle();
      navigator.currentState!.pushNamed<void>(
        AppRoute.tripDetail,
        arguments: _trip,
      );
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Places'));
      await _tap(tester, find.byTooltip('Add place log'));

      await tester.enterText(find.byKey(const Key('log-name')), 'Pantheon');
      await _tap(tester, find.byTooltip('4 stars'));
      await _tap(tester, _filled('Save Log'));

      expect(find.text('Add Place Log'), findsOneWidget);
      expect(find.text('Could not save right now.'), findsOneWidget);

      service.writeError = null;
      await _tap(tester, _filled('Save Log'));
      expect(find.text('Add Place Log'), findsNothing);
      expect(find.text('Pantheon'), findsOneWidget);
      expect(find.text('Place log saved.'), findsOneWidget);
    },
  );

  testWidgets('A missing stop shows a safe fallback', (tester) async {
    await _open(
      tester,
      AppRoute.itinerary,
      const CityStopArgs(_trip, 'removed-stop'),
    );
    expect(
      find.text('This city stop is no longer part of the trip.'),
      findsOneWidget,
    );
  });
}
