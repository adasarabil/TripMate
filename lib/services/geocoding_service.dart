import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'service_exception.dart';

typedef GeoPoint = ({double latitude, double longitude});

/// Turns a place name or address into map coordinates.
abstract interface class GeocodingService {
  /// The best match for [query], or null when nothing matches.
  Future<GeoPoint?> locate(String query);
}

/// [GeocodingService] backed by OpenStreetMap's free Nominatim search.
///
/// Nominatim's usage policy allows at most one request per second and asks
/// for an identifying User-Agent, so requests are queued one second apart
/// and every answer, found or not, is kept for the rest of the session.
class NominatimGeocodingService implements GeocodingService {
  NominatimGeocodingService({this._client});

  final http.Client? _client;
  final _cache = <String, GeoPoint?>{};
  Future<void> _queue = Future.value();

  static const _gap = Duration(seconds: 1);
  static const _timeout = Duration(seconds: 8);
  static const _userAgent = 'TripMate/1.0 (Flutter group travel planner)';

  @override
  Future<GeoPoint?> locate(String query) {
    final key = query.trim().toLowerCase();
    if (key.isEmpty) return Future.value();
    if (_cache.containsKey(key)) return Future.value(_cache[key]);

    final result = _queue.then((_) => _fetch(key));
    // The next request waits for this one plus the one-second gap, whether
    // it worked or not.
    _queue = result.then(
      (_) => Future<void>.delayed(_gap),
      onError: (_) => Future<void>.delayed(_gap),
    );
    return result;
  }

  Future<GeoPoint?> _fetch(String key) async {
    if (_cache.containsKey(key)) return _cache[key];
    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': key,
      'format': 'jsonv2',
      'limit': '1',
    });
    try {
      final client = _client ?? http.Client();
      final response = await client
          .get(uri, headers: {'User-Agent': _userAgent})
          .timeout(_timeout);
      if (_client == null) client.close();
      if (response.statusCode != 200) throw const FormatException();
      final body = jsonDecode(response.body);
      if (body is! List) throw const FormatException();
      GeoPoint? point;
      if (body.isNotEmpty && body.first is Map) {
        final first = body.first as Map;
        final lat = double.tryParse('${first['lat']}');
        final lon = double.tryParse('${first['lon']}');
        if (lat != null && lon != null) point = (latitude: lat, longitude: lon);
      }
      return _cache[key] = point;
    } catch (error) {
      throw DataServiceException(
        'Could not reach the map search. Check your connection.',
        cause: error,
      );
    }
  }
}

/// Shared by every screen that looks up places, so answers are cached for
/// the session and requests stay one per second across screens.
final defaultGeocodingService = NominatimGeocodingService();
