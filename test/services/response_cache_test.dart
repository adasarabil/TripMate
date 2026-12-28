import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripmate/services/exchange_rate_service.dart';
import 'package:tripmate/services/response_cache.dart';
import 'package:tripmate/services/service_exception.dart';
import 'package:tripmate/services/weather_service.dart';

final _savedAt = DateTime(2027, 7, 1, 14, 5);
final _cache = ResponseCache(now: () => _savedAt);
final _offline = MockClient((_) async => throw http.ClientException('offline'));

/// Answers with the forecast of 12 July 2027.
final _forecast = MockClient(
  (_) async => http.Response(
    jsonEncode({
      'daily': {
        'time': ['2027-07-12'],
        'weather_code': [61],
        'temperature_2m_max': [31.4],
        'temperature_2m_min': [22.6],
        'precipitation_probability_max': [40],
      },
    }),
    200,
  ),
);

MockClient _rate(double value) => MockClient(
  (_) async => http.Response(
    jsonEncode({
      'rates': {'EUR': value},
    }),
    200,
  ),
);

/// A new service, as after closing and reopening the app: only what is
/// saved on the device is left.
Future<StopWeather> _weather(http.Client client, {int day = 12}) =>
    OpenMeteoWeatherService(client: client, saved: _cache).forDays(
      latitude: 41.9,
      longitude: 12.5,
      from: DateTime(2027, 7, day),
      to: DateTime(2027, 7, day),
      today: DateTime(2027, 7, 2),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the last weather is shown with its time when offline', () async {
    expect((await _weather(_forecast)).savedAt, isNull);

    final saved = await _weather(_offline);
    expect(saved.savedAt, _savedAt);
    expect(saved.source, WeatherSource.forecast);
    expect(saved.days.single.day, DateTime(2027, 7, 12));
    expect(saved.days.single.maxC, 31.4);
    expect(saved.days.single.rainChance, 40);
  });

  test('days that were never loaded still give an error offline', () async {
    await _weather(_forecast);
    await expectLater(
      _weather(_offline, day: 13),
      throwsA(isA<DataServiceException>()),
    );
  });

  test('the last exchange rate is used offline and refreshed online', () async {
    Future<ExchangeRate> rate(http.Client client) =>
        FrankfurterExchangeRateService(
          client: client,
          saved: _cache,
        ).rate('CHF', 'EUR');

    await rate(_rate(1.07));
    await rate(_rate(1.08));
    expect(await rate(_offline), (value: 1.08, savedAt: _savedAt));
    expect(await rate(_rate(1.09)), (value: 1.09, savedAt: null));
  });

  test('broken saved answers are ignored', () async {
    await _weather(_forecast);
    final prefs = await SharedPreferences.getInstance();
    final key = prefs.getKeys().single;
    for (final broken in [
      'not json',
      '[]',
      '{"savedAt":"2027-07-01T12:00:00Z"}',
      '{"savedAt":"soon","data":{"source":"forecast","days":[]}}',
      '{"savedAt":"2027-07-01T12:00:00Z","data":{"source":"?","days":[1]}}',
      '{"savedAt":"2027-07-01T12:00:00Z",'
          '"data":{"source":"forecast","days":[{"day":"2027-07-12"}]}}',
    ]) {
      await prefs.setString(key, broken);
      await expectLater(
        _weather(_offline),
        throwsA(isA<DataServiceException>()),
        reason: broken,
      );
    }
  });

  test('clear removes saved answers and keeps the settings', () async {
    SharedPreferences.setMockInitialValues({'pref_theme': 'dark'});
    await _cache.save('rate_CHF>EUR', {'rate': 1.07});
    expect(await _cache.load('rate_CHF>EUR'), isNotNull);

    await _cache.clear();

    expect(await _cache.load('rate_CHF>EUR'), isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('pref_theme'), 'dark');
  });
}
