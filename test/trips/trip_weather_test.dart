import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:tripmate/data/trip_store.dart';
import 'package:tripmate/services/geocoding_service.dart';
import 'package:tripmate/services/service_exception.dart';
import 'package:tripmate/services/weather_service.dart';

import '../helpers/fake_connection_service.dart';
import '../helpers/fake_trip_service.dart';
import '../helpers/test_app.dart';

class _FakeWeather implements WeatherService {
  final requests = <String>[];
  var failures = 0;

  /// Set to answer like weather that was saved earlier.
  DateTime? savedAt;

  @override
  Future<StopWeather> forDays({
    required double latitude,
    required double longitude,
    required DateTime from,
    required DateTime to,
    required DateTime today,
  }) async {
    requests.add('$latitude,$longitude');
    if (failures > 0) {
      failures--;
      throw const DataServiceException('Weather is offline.');
    }
    return StopWeather(
      savedAt: savedAt,
      source: WeatherSource.lastYear,
      days: [
        for (var d = from; !d.isAfter(to); d = d.add(const Duration(days: 1)))
          DailyWeather(day: d, code: 0, maxC: 30.6, minC: 21.2, rainMm: 0),
      ],
    );
  }
}

class _FakeGeocoder implements GeocodingService {
  final queries = <String>[];

  @override
  Future<GeoPoint?> locate(String query) async {
    queries.add(query);
    return query.contains('Atlantis')
        ? null
        : (latitude: 45.46, longitude: 9.19);
  }
}

Finder _filled(String label) => find.widgetWithText(FilledButton, label);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<TripStore> _openWeather(
  WidgetTester tester,
  _FakeWeather weather,
  _FakeGeocoder geocoder, {
  Future<void> Function(TripStore store)? before,
  FakeConnectionService? connection,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 900);
  addTearDown(tester.view.reset);
  final service = FakeTripService.seeded();
  final store = TripStore(service: service, now: () => DateTime(2027, 7));
  addTearDown(store.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<WeatherService>.value(value: weather),
        Provider<GeocodingService>.value(value: geocoder),
      ],
      child: buildTestApp(
        tripStore: store,
        tripService: service,
        connectionService: connection,
      ),
    ),
  );
  await _tap(tester, _filled('Log In'));
  await tester.enterText(
    find.byKey(const Key('auth-email')),
    'ada@example.com',
  );
  await tester.enterText(find.byKey(const Key('auth-password')), 'tripmate123');
  await _tap(tester, _filled('Log In'));
  if (before != null) {
    await before(store);
    await tester.pumpAndSettle();
  }
  await _tap(tester, find.text('Interrail Summer'));
  await _tap(tester, find.byTooltip('Weather for each city'));
  return store;
}

void main() {
  testWidgets('each stop shows its days from its saved location', (
    tester,
  ) async {
    final weather = _FakeWeather();
    final geocoder = _FakeGeocoder();
    await _openWeather(tester, weather, geocoder);

    expect(find.text('Interrail Summer · Weather'), findsOneWidget);
    expect(find.text('1 · Rome'), findsOneWidget);
    expect(find.text('Mon 12 Jul'), findsOneWidget);
    expect(find.text('31° / 21°'), findsWidgets);
    expect(find.byKey(const Key('weather-source-rome')), findsOneWidget);
    expect(find.textContaining('same dates last year'), findsNWidgets(3));
    // The sample stops have coordinates, so nothing is looked up.
    expect(geocoder.queries, isEmpty);
    expect(weather.requests.first, '41.9028,12.4964');
    await tester.scrollUntilVisible(
      find.text('Weather data by Open-Meteo.com'),
      300,
    );
    expect(find.text('Weather data by Open-Meteo.com'), findsOneWidget);
  });

  testWidgets('a stop without a location is found and saved first', (
    tester,
  ) async {
    final geocoder = _FakeGeocoder();
    late String milan;
    final store = await _openWeather(
      tester,
      _FakeWeather(),
      geocoder,
      before: (store) async {
        milan = (await store.saveStop(
          'interrail-summer',
          name: 'Milan',
          arrival: DateTime(2027, 7, 19),
          departure: DateTime(2027, 7, 19),
          hotelName: '',
          hotelAddress: 'Via Roma 1, Milan',
        ))!;
      },
    );
    expect(geocoder.queries, ['Via Roma 1, Milan']);
    await tester.scrollUntilVisible(find.text('4 · Milan'), 300);
    expect(find.text('4 · Milan'), findsOneWidget);
    expect(store.stopById('interrail-summer', milan)!.latitude, 45.46);
  });

  testWidgets('errors are shown per stop and can be retried', (tester) async {
    final weather = _FakeWeather()..failures = 1;
    await _openWeather(
      tester,
      weather,
      _FakeGeocoder(),
      before: (store) => store.saveStop(
        'interrail-summer',
        name: 'Atlantis',
        arrival: DateTime(2027, 7, 19),
        departure: DateTime(2027, 7, 19),
        hotelName: '',
        hotelAddress: '',
      ),
    );
    expect(find.text('Weather is offline.'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('This city was not found on the map.'),
      300,
    );
    expect(find.text('This city was not found on the map.'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Weather is offline.'), -300);

    await _tap(tester, find.widgetWithText(TextButton, 'Retry').first);
    expect(find.text('Weather is offline.'), findsNothing);
    expect(find.byKey(const Key('weather-source-rome')), findsOneWidget);
  });

  testWidgets('saved weather shows its time and refreshes when back online', (
    tester,
  ) async {
    final weather = _FakeWeather()..savedAt = DateTime(2027, 6, 30, 14, 5);
    final connection = FakeConnectionService();
    await _openWeather(
      tester,
      weather,
      _FakeGeocoder(),
      connection: connection,
    );
    expect(find.byKey(const Key('weather-saved-rome')), findsOneWidget);
    expect(find.textContaining('14:05. May be out of date'), findsWidgets);

    connection.setOnline(false);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.textContaining("You're offline"), findsOneWidget);

    weather.savedAt = null;
    connection.setOnline(true);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('weather-saved-rome')), findsNothing);
    expect(find.byKey(const Key('weather-source-rome')), findsOneWidget);
  });
}
