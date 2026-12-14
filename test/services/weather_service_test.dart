import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tripmate/services/service_exception.dart';
import 'package:tripmate/services/weather_service.dart';

/// Answers like Open-Meteo, with one day per date asked for.
MockClient _openMeteo(List<Uri> requests, {int code = 61}) =>
    MockClient((request) async {
      requests.add(request.url);
      final query = request.url.queryParameters;
      final from = DateTime.parse(query['start_date']!);
      final to = DateTime.parse(query['end_date']!);
      final days = [
        for (var d = from; !d.isAfter(to); d = d.add(const Duration(days: 1)))
          d.toIso8601String().substring(0, 10),
      ];
      final forecast = request.url.host == 'api.open-meteo.com';
      return http.Response(
        jsonEncode({
          'daily': {
            'time': days,
            'weather_code': [for (final _ in days) code],
            'temperature_2m_max': [for (final _ in days) 31.4],
            'temperature_2m_min': [for (final _ in days) 22.6],
            if (forecast)
              'precipitation_probability_max': [for (final _ in days) 40]
            else
              'precipitation_sum': [for (final _ in days) 2.5],
          },
        }),
        200,
      );
    });

void main() {
  final today = DateTime(2027, 7, 1);

  test('days within 16 days use the forecast', () async {
    final requests = <Uri>[];
    final service = OpenMeteoWeatherService(client: _openMeteo(requests));
    final weather = await service.forDays(
      latitude: 41.9028,
      longitude: 12.4964,
      from: DateTime(2027, 7, 12),
      to: DateTime(2027, 7, 14),
      today: today,
    );
    expect(weather.source, WeatherSource.forecast);
    expect(weather.days.map((d) => d.day), [
      DateTime(2027, 7, 12),
      DateTime(2027, 7, 13),
      DateTime(2027, 7, 14),
    ]);
    final first = weather.days.first;
    expect(first.code, 61);
    expect(first.maxC, 31.4);
    expect(first.minC, 22.6);
    expect(first.rainChance, 40);
    expect(requests.single.host, 'api.open-meteo.com');
    expect(requests.single.queryParameters['latitude'], '41.90');
  });

  test('a stop partly past the forecast gets the days that exist', () async {
    final requests = <Uri>[];
    final service = OpenMeteoWeatherService(client: _openMeteo(requests));
    final weather = await service.forDays(
      latitude: 41.9,
      longitude: 12.5,
      from: DateTime(2027, 7, 14),
      to: DateTime(2027, 7, 20),
      today: today,
    );
    expect(weather.source, WeatherSource.forecast);
    // 1 July + 15 days is the last forecast day.
    expect(requests.single.queryParameters['end_date'], '2027-07-16');
    expect(weather.days, hasLength(3));
  });

  test('later trips show the same dates last year on the trip days', () async {
    final requests = <Uri>[];
    final service = OpenMeteoWeatherService(client: _openMeteo(requests));
    final weather = await service.forDays(
      latitude: 41.9,
      longitude: 12.5,
      from: DateTime(2027, 7, 12),
      to: DateTime(2027, 7, 13),
      today: DateTime(2027, 3, 1),
    );
    expect(weather.source, WeatherSource.lastYear);
    expect(requests.single.host, 'archive-api.open-meteo.com');
    expect(requests.single.queryParameters['start_date'], '2026-07-12');
    expect(requests.single.queryParameters['end_date'], '2026-07-13');
    expect(weather.days.map((d) => d.day), [
      DateTime(2027, 7, 12),
      DateTime(2027, 7, 13),
    ]);
    expect(weather.days.first.rainMm, 2.5);
    expect(weather.days.first.rainChance, isNull);
  });

  test('past trips show the recorded weather', () async {
    final requests = <Uri>[];
    final service = OpenMeteoWeatherService(client: _openMeteo(requests));
    final weather = await service.forDays(
      latitude: 41.9,
      longitude: 12.5,
      from: DateTime(2026, 1, 10),
      to: DateTime(2026, 1, 11),
      today: today,
    );
    expect(weather.source, WeatherSource.recorded);
    expect(requests.single.host, 'archive-api.open-meteo.com');
    expect(requests.single.queryParameters['start_date'], '2026-01-10');
  });

  test('long stops are cut to 14 days and answers are cached', () async {
    final requests = <Uri>[];
    final service = OpenMeteoWeatherService(client: _openMeteo(requests));
    Future<StopWeather> load() => service.forDays(
      latitude: 41.9,
      longitude: 12.5,
      from: DateTime(2027, 1, 1),
      to: DateTime(2027, 2, 15),
      today: DateTime(2027, 7, 1),
    );
    final weather = await load();
    expect(weather.days, hasLength(OpenMeteoWeatherService.maxDays));
    await load();
    expect(requests, hasLength(1));
  });

  test('29 February maps to 28 February the year before', () async {
    final requests = <Uri>[];
    final service = OpenMeteoWeatherService(client: _openMeteo(requests));
    await service.forDays(
      latitude: 41.9,
      longitude: 12.5,
      from: DateTime(2028, 2, 29),
      to: DateTime(2028, 2, 29),
      today: DateTime(2027, 12, 1),
    );
    expect(requests.single.queryParameters['start_date'], '2027-02-28');
  });

  test('a failed or broken answer becomes a readable error', () async {
    for (final response in [
      http.Response('down', 500),
      http.Response('{"daily":{}}', 200),
      http.Response('nope', 200),
    ]) {
      final service = OpenMeteoWeatherService(
        client: MockClient((_) async => response),
      );
      await expectLater(
        service.forDays(
          latitude: 1,
          longitude: 1,
          from: today,
          to: today,
          today: today,
        ),
        throwsA(
          isA<DataServiceException>().having(
            (e) => e.message,
            'message',
            'Could not load the weather. Check your connection.',
          ),
        ),
      );
    }
  });

  test('weather codes have readable labels', () {
    expect(weatherLabel(0), 'Clear sky');
    expect(weatherLabel(63), 'Rain');
    expect(weatherLabel(96), 'Thunderstorm with hail');
    expect(weatherLabel(42), 'Unknown');
  });
}
