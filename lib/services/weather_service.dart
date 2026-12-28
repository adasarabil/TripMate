import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/model_parsers.dart';
import 'response_cache.dart';
import 'service_exception.dart';

/// Where the days of a [StopWeather] come from.
enum WeatherSource {
  /// The forecast for the stop's own days (up to 16 days ahead).
  forecast,

  /// What was measured on the same dates a year earlier, shown for trips
  /// further away than the forecast reaches.
  lastYear,

  /// What was measured on the stop's own days, for a trip in the past.
  recorded,
}

/// The weather of one calendar day at a place.
class DailyWeather {
  const DailyWeather({
    required this.day,
    required this.code,
    required this.maxC,
    required this.minC,
    this.rainChance,
    this.rainMm,
  });

  /// The day of the trip this weather is for, even when [WeatherSource] is
  /// [WeatherSource.lastYear].
  final DateTime day;

  /// WMO weather code, see [weatherLabel].
  final int code;
  final double maxC;
  final double minC;

  /// Chance of rain in percent (forecast only).
  final int? rainChance;

  /// Rain in millimetres (measured days only).
  final double? rainMm;

  Map<String, dynamic> toMap() => {
    'day': formatDateOnly(day),
    'code': code,
    'maxC': maxC,
    'minC': minC,
    'rainChance': ?rainChance,
    'rainMm': ?rainMm,
  };

  /// The day saved in [map], or null when a required value is missing.
  static DailyWeather? tryFromMap(Map<String, dynamic> map) {
    final day = DateTime.tryParse(parseString(map['day']));
    final code = map['code'];
    final maxC = map['maxC'];
    final minC = map['minC'];
    if (day == null || code is! num || maxC is! num || minC is! num) {
      return null;
    }
    final rainChance = map['rainChance'];
    final rainMm = map['rainMm'];
    return DailyWeather(
      day: day,
      code: code.round(),
      maxC: maxC.toDouble(),
      minC: minC.toDouble(),
      rainChance: rainChance is num ? rainChance.round() : null,
      rainMm: rainMm is num ? rainMm.toDouble() : null,
    );
  }
}

/// The weather for the days of one city stop.
class StopWeather {
  const StopWeather({required this.source, required this.days, this.savedAt});

  final WeatherSource source;
  final List<DailyWeather> days;

  /// When this answer was received, set only when it could not be refreshed
  /// and may be out of date.
  final DateTime? savedAt;

  Map<String, dynamic> toMap() => {
    'source': source.name,
    'days': [for (final day in days) day.toMap()],
  };

  /// The weather in a [saved] answer, or null when it is broken or empty.
  static StopWeather? tryFromSaved(SavedResponse saved) {
    final source = WeatherSource.values.asNameMap()[saved.data['source']];
    final rawDays = saved.data['days'];
    if (source == null || rawDays is! List) return null;
    final days = [
      for (final raw in rawDays) ?DailyWeather.tryFromMap(parseMap(raw)),
    ];
    if (days.isEmpty) return null;
    return StopWeather(source: source, days: days, savedAt: saved.savedAt);
  }
}

/// Looks up daily weather for a place and a range of days.
abstract interface class WeatherService {
  /// Weather at [latitude], [longitude] for the days [from] to [to]
  /// (inclusive), as seen on [today].
  Future<StopWeather> forDays({
    required double latitude,
    required double longitude,
    required DateTime from,
    required DateTime to,
    required DateTime today,
  });
}

/// [WeatherService] backed by Open-Meteo, which is free and needs no API
/// key. Answers are kept in memory for the rest of the session, and the last
/// one of each stop is saved on the device for when a request fails.
class OpenMeteoWeatherService implements WeatherService {
  OpenMeteoWeatherService({
    this._client,
    this._saved = const ResponseCache(),
  });

  final http.Client? _client;
  final ResponseCache _saved;
  final _cache = <String, StopWeather>{};

  /// The forecast reaches 16 days ahead, today included.
  static const forecastDays = 16;

  /// The forecast endpoint also serves this many past days.
  static const _pastDays = 90;

  /// Measured data in the archive is a few days behind.
  static const _archiveDelayDays = 5;

  /// At most this many days are shown for one stop.
  static const maxDays = 14;

  static const _timeout = Duration(seconds: 10);

  @override
  Future<StopWeather> forDays({
    required double latitude,
    required double longitude,
    required DateTime from,
    required DateTime to,
    required DateTime today,
  }) async {
    final first = _day(from);
    var last = _day(to);
    if (last.isBefore(first)) last = first;
    if (last.difference(first).inDays >= maxDays) {
      last = first.add(const Duration(days: maxDays - 1));
    }
    final now = _day(today);
    final forecastEnd = now.add(const Duration(days: forecastDays - 1));
    final forecastStart = now.subtract(const Duration(days: _pastDays));

    final WeatherSource source;
    var queryFrom = first;
    var queryTo = last;
    if (!first.isAfter(forecastEnd) && !first.isBefore(forecastStart)) {
      source = WeatherSource.forecast;
      if (queryTo.isAfter(forecastEnd)) queryTo = forecastEnd;
    } else if (first.isAfter(forecastEnd)) {
      source = WeatherSource.lastYear;
      queryFrom = _yearBefore(first);
      queryTo = _yearBefore(last);
      final archiveEnd = now.subtract(const Duration(days: _archiveDelayDays));
      if (queryTo.isAfter(archiveEnd)) queryTo = archiveEnd;
    } else {
      source = WeatherSource.recorded;
    }
    if (queryTo.isBefore(queryFrom)) {
      return StopWeather(source: source, days: const []);
    }

    final lat = latitude.toStringAsFixed(2);
    final lon = longitude.toStringAsFixed(2);
    final key = '$lat,$lon,${_iso(queryFrom)},${_iso(queryTo)},${source.name}';
    final cached = _cache[key];
    if (cached != null) return cached;

    // Unlike [key] this does not depend on today, so an answer saved on an
    // earlier day is still found.
    final savedKey = 'weather_$lat,$lon,${_iso(first)},${_iso(last)}';

    final forecast = source == WeatherSource.forecast;
    final uri = Uri.https(
      forecast ? 'api.open-meteo.com' : 'archive-api.open-meteo.com',
      forecast ? '/v1/forecast' : '/v1/archive',
      {
        'latitude': lat,
        'longitude': lon,
        'daily': [
          'weather_code',
          'temperature_2m_max',
          'temperature_2m_min',
          forecast ? 'precipitation_probability_max' : 'precipitation_sum',
        ].join(','),
        'timezone': 'auto',
        'start_date': _iso(queryFrom),
        'end_date': _iso(queryTo),
      },
    );
    try {
      final client = _client ?? http.Client();
      final response = await client.get(uri).timeout(_timeout);
      if (_client == null) client.close();
      if (response.statusCode != 200) throw const FormatException();
      final days = _parseDays(
        jsonDecode(response.body),
        shiftYears: source == WeatherSource.lastYear,
        tripDays: first,
        queryFrom: queryFrom,
      );
      final weather = _cache[key] = StopWeather(source: source, days: days);
      await _saved.save(savedKey, weather.toMap());
      return weather;
    } catch (error) {
      final saved = await _saved.load(savedKey);
      final weather = saved == null ? null : StopWeather.tryFromSaved(saved);
      if (weather != null) return weather;
      throw DataServiceException(
        'Could not load the weather. Check your connection.',
        cause: error,
      );
    }
  }

  static List<DailyWeather> _parseDays(
    Object? body, {
    required bool shiftYears,
    required DateTime tripDays,
    required DateTime queryFrom,
  }) {
    final daily = body is Map ? body['daily'] : null;
    if (daily is! Map) throw const FormatException();
    final times = daily['time'];
    final codes = daily['weather_code'];
    final highs = daily['temperature_2m_max'];
    final lows = daily['temperature_2m_min'];
    final chances = daily['precipitation_probability_max'];
    final sums = daily['precipitation_sum'];
    if (times is! List || codes is! List || highs is! List || lows is! List) {
      throw const FormatException();
    }
    final days = <DailyWeather>[];
    for (var i = 0; i < times.length; i++) {
      final code = _at(codes, i);
      final high = _at(highs, i);
      final low = _at(lows, i);
      if (code == null || high == null || low == null) continue;
      final measured = DateTime.tryParse('${times[i]}');
      if (measured == null) continue;
      final offset = _day(measured).difference(queryFrom).inDays;
      final day = shiftYears
          ? tripDays.add(Duration(days: offset))
          : _day(measured);
      final chance = chances is List ? _at(chances, i) : null;
      final sum = sums is List ? _at(sums, i) : null;
      days.add(
        DailyWeather(
          day: day,
          code: code.round(),
          maxC: high.toDouble(),
          minC: low.toDouble(),
          rainChance: chance?.round(),
          rainMm: sum?.toDouble(),
        ),
      );
    }
    return days;
  }

  static num? _at(List<dynamic> values, int i) {
    if (i >= values.length) return null;
    final value = values[i];
    return value is num ? value : null;
  }
}

/// A short description of a WMO weather code, such as "Light rain".
String weatherLabel(int code) => switch (code) {
  0 => 'Clear sky',
  1 => 'Mainly clear',
  2 => 'Partly cloudy',
  3 => 'Overcast',
  45 || 48 => 'Fog',
  51 || 53 || 55 => 'Drizzle',
  56 || 57 => 'Freezing drizzle',
  61 => 'Light rain',
  63 => 'Rain',
  65 => 'Heavy rain',
  66 || 67 => 'Freezing rain',
  71 || 73 || 75 || 77 => 'Snow',
  80 || 81 || 82 => 'Rain showers',
  85 || 86 => 'Snow showers',
  95 => 'Thunderstorm',
  96 || 99 => 'Thunderstorm with hail',
  _ => 'Unknown',
};

DateTime _day(DateTime value) => DateTime(value.year, value.month, value.day);

/// The same calendar day a year earlier; 29 February becomes 28 February.
DateTime _yearBefore(DateTime day) {
  final candidate = DateTime(day.year - 1, day.month, day.day);
  return candidate.month == day.month
      ? candidate
      : DateTime(day.year - 1, day.month, 28);
}

String _iso(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

/// Shared by every weather screen so answers are cached for the session.
final defaultWeatherService = OpenMeteoWeatherService();
