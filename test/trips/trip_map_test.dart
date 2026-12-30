import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:tripmate/data/trip_store.dart';
import 'package:tripmate/features/trips/trip_map_screen.dart';
import 'package:tripmate/main.dart';
import 'package:tripmate/services/geocoding_service.dart';
import 'package:tripmate/services/service_exception.dart';

import '../helpers/fake_trip_service.dart';

/// Finds every query at a fixed point, except names listed in [unknown].
class _FakeGeocoder implements GeocodingService {
  final queries = <String>[];
  final unknown = <String>{};
  DataServiceException? error;

  @override
  Future<GeoPoint?> locate(String query) async {
    queries.add(query);
    if (error case final failure?) throw failure;
    if (unknown.any(query.contains)) return null;
    return (latitude: 44.0 + queries.length / 100, longitude: 12.0);
  }
}

Finder _filled(String label) => find.widgetWithText(FilledButton, label);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<TripStore> _openRoute(
  WidgetTester tester,
  _FakeGeocoder geocoder,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 780);
  addTearDown(tester.view.reset);
  final service = FakeTripService.seeded();
  final store = TripStore(service: service, now: () => DateTime(2027, 7))
    ..bindUser('ada')
    ..bindTripTransport('interrail-summer');
  addTearDown(store.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<GeocodingService>.value(value: geocoder),
        Provider<MapTileSource>.value(value: MapTileSource.none),
      ],
      child: TripMateApp(tripStore: store),
    ),
  );
  await _tap(tester, _filled('Log In'));
  await tester.enterText(
    find.byKey(const Key('auth-email')),
    'ada@example.com',
  );
  await tester.enterText(find.byKey(const Key('auth-password')), 'tripmate123');
  await _tap(tester, _filled('Log In'));
  await _tap(tester, find.text('Interrail Summer'));
  return store;
}

void main() {
  testWidgets('the map shows numbered stops, the route and logged places', (
    tester,
  ) async {
    final geocoder = _FakeGeocoder();
    await _openRoute(tester, geocoder);
    await _tap(tester, find.byTooltip('Show route on map'));

    expect(find.text('Interrail Summer · Map'), findsOneWidget);
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.byType(TileLayer), findsNothing);
    expect(find.byKey(const ValueKey('map-stop-rome')), findsOneWidget);
    expect(find.byKey(const ValueKey('map-stop-venice')), findsOneWidget);
    expect(find.byType(PolylineLayer), findsOneWidget);
    // The sample stops already have coordinates; only places are looked up.
    expect(geocoder.queries, isNotEmpty);
    expect(geocoder.queries.every((q) => q.contains(', ')), isTrue);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('map-place-'),
      ),
      findsWidgets,
    );
    expect(find.textContaining('Finding places'), findsNothing);
  });

  testWidgets('a stop without coordinates is looked up and saved', (
    tester,
  ) async {
    final geocoder = _FakeGeocoder();
    final store = await _openRoute(tester, geocoder);
    final milan = await store.saveStop(
      'interrail-summer',
      name: 'Milan',
      arrival: DateTime(2027, 7, 19),
      departure: DateTime(2027, 7, 19),
      hotelName: 'Milano Inn',
      hotelAddress: 'Via Roma 1, Milan',
    );
    await tester.pumpAndSettle();

    await _tap(tester, find.byTooltip('Show route on map'));
    expect(geocoder.queries.first, 'Via Roma 1, Milan');
    final pin = find.byKey(ValueKey('map-stop-$milan'));
    expect(pin, findsOneWidget);
    expect(find.descendant(of: pin, matching: find.text('4')), findsOneWidget);
    expect(store.stopById('interrail-summer', milan!)!.hasLocation, isTrue);
  });

  testWidgets('stops that cannot be found are listed under the map', (
    tester,
  ) async {
    final geocoder = _FakeGeocoder()..unknown.add('Atlantis');
    final store = await _openRoute(tester, geocoder);
    await store.saveStop(
      'interrail-summer',
      name: 'Atlantis',
      arrival: DateTime(2027, 7, 19),
      departure: DateTime(2027, 7, 19),
      hotelName: '',
      hotelAddress: '',
    );
    await tester.pumpAndSettle();

    await _tap(tester, find.byTooltip('Show route on map'));
    expect(find.text('Not found on the map: Atlantis.'), findsOneWidget);
    expect(find.byKey(const ValueKey('map-stop-venice')), findsOneWidget);
  });

  testWidgets('a lookup failure is shown once and the map still opens', (
    tester,
  ) async {
    final geocoder = _FakeGeocoder()
      ..error = const DataServiceException('offline');
    await _openRoute(tester, geocoder);
    await _tap(tester, find.byTooltip('Show route on map'));
    expect(
      find.text('Some places could not be found. Check your connection.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('map-stop-florence')), findsOneWidget);
    expect(geocoder.queries, hasLength(1));
  });

  testWidgets('a city is not called missing when the lookup is offline', (
    tester,
  ) async {
    final geocoder = _FakeGeocoder()
      ..error = const DataServiceException('offline');
    final store = await _openRoute(tester, geocoder);
    await store.saveStop(
      'interrail-summer',
      name: 'Milan',
      arrival: DateTime(2027, 7, 19),
      departure: DateTime(2027, 7, 19),
      hotelName: '',
      hotelAddress: '',
    );
    await tester.pumpAndSettle();

    await _tap(tester, find.byTooltip('Show route on map'));
    expect(find.textContaining('Not found on the map'), findsNothing);
    expect(
      find.text('Some places could not be found. Check your connection.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('map-stop-venice')), findsOneWidget);
  });

  testWidgets('try again finds the cities once the connection is back', (
    tester,
  ) async {
    final geocoder = _FakeGeocoder()
      ..error = const DataServiceException('offline');
    final store = await _openRoute(tester, geocoder);
    final milan = await store.saveStop(
      'interrail-summer',
      name: 'Milan',
      arrival: DateTime(2027, 7, 19),
      departure: DateTime(2027, 7, 19),
      hotelName: '',
      hotelAddress: '',
    );
    await tester.pumpAndSettle();

    await _tap(tester, find.byTooltip('Show route on map'));
    expect(find.byKey(ValueKey('map-stop-$milan')), findsNothing);

    geocoder.error = null;
    await _tap(tester, find.byKey(const Key('map-retry')));
    expect(find.byKey(ValueKey('map-stop-$milan')), findsOneWidget);
    expect(
      find.text('Some places could not be found. Check your connection.'),
      findsNothing,
    );
    expect(find.byKey(const Key('map-retry')), findsNothing);
  });

  testWidgets('the calendar button never crashes without a share sheet', (
    tester,
  ) async {
    await _openRoute(tester, _FakeGeocoder());
    final button = find.byTooltip('Add trip to calendar');
    await tester.ensureVisible(button);
    // Sharing writes a real temporary file, so let real time pass.
    await tester.runAsync(() async {
      await tester.tap(button);
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
