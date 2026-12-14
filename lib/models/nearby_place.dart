import 'package:flutter/foundation.dart';

import 'geo_distance.dart';
import 'model_parsers.dart';
import 'place_type.dart';

/// A suggested place near a city's hotel, stored in the `nearby_places`
/// collection and queried by [cityKey].
///
/// Catalog places are shared by every trip, so [tripId] and [stopId] may be
/// null.
///
/// [latitude] and [longitude] are optional. When a place has them, its
/// real distance from the hotel can be measured with [distanceFrom];
/// otherwise the stored [distanceMeters] is used.
@immutable
class NearbyPlace {
  const NearbyPlace({
    required this.id,
    required this.cityKey,
    this.tripId,
    this.stopId,
    required this.name,
    required this.type,
    required this.distanceMeters,
    required this.description,
    this.latitude,
    this.longitude,
  }) : assert((latitude == null) == (longitude == null));

  final String id;

  /// Normalized city name, see [normalizeCityKey].
  final String cityKey;
  final String? tripId;
  final String? stopId;
  final String name;
  final PlaceType type;

  /// Distance from the hotel in meters, never negative.
  final int distanceMeters;
  final String description;
  final double? latitude;
  final double? longitude;

  bool get hasLocation => latitude != null && longitude != null;

  /// Meters from the point ([fromLatitude], [fromLongitude]) to this place,
  /// rounded to whole meters. Falls back to [distanceMeters] when the place
  /// has no coordinates.
  int distanceFrom(double fromLatitude, double fromLongitude) {
    if (!hasLocation) return distanceMeters;
    return haversineMeters(
      fromLatitude,
      fromLongitude,
      latitude!,
      longitude!,
    ).round();
  }

  static const Map<String, String> _asciiLetters = {
    'İ': 'i',
    'I\u0307': 'i',
    'ı': 'i',
    'ç': 'c',
    'Ç': 'c',
    'ğ': 'g',
    'Ğ': 'g',
    'ö': 'o',
    'Ö': 'o',
    'ş': 's',
    'Ş': 's',
    'ü': 'u',
    'Ü': 'u',
  };

  static final RegExp _spaces = RegExp(r'\s+');

  /// Turns a city name into a lookup key: Turkish letters become ASCII,
  /// the text is trimmed and lower-cased, and repeated spaces collapse to
  /// one. For example `'Çeşme'` becomes `'cesme'`.
  static String normalizeCityKey(String cityName) {
    var text = cityName;
    for (final entry in _asciiLetters.entries) {
      text = text.replaceAll(entry.key, entry.value);
    }
    return text
        .toLowerCase()
        .replaceAll('\u0307', '')
        .trim()
        .replaceAll(_spaces, ' ');
  }

  /// Builds a place from a Firestore document or JSON map. Missing or
  /// wrong-typed fields fall back to safe values instead of throwing.
  factory NearbyPlace.fromMap(Map<String, dynamic> map, {String? id}) {
    final distance = parseInt(map['distanceMeters']);
    final latitude = parseCoordinate(map['latitude'], 90);
    final longitude = parseCoordinate(map['longitude'], 180);
    final located = latitude != null && longitude != null;
    return NearbyPlace(
      id: parseOptionalString(id) ?? parseString(map['id']),
      cityKey: normalizeCityKey(parseString(map['cityKey'])),
      tripId: parseOptionalString(map['tripId']),
      stopId: parseOptionalString(map['stopId']),
      name: parseString(map['name']),
      type: PlaceType.fromString(map['type']),
      distanceMeters: distance < 0 ? 0 : distance,
      description: parseString(map['description']),
      latitude: located ? latitude : null,
      longitude: located ? longitude : null,
    );
  }

  factory NearbyPlace.fromJson(Map<String, dynamic> json) =>
      NearbyPlace.fromMap(json);

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'cityKey': cityKey,
      'tripId': tripId,
      'stopId': stopId,
      'name': name,
      'type': type.name,
      'distanceMeters': distanceMeters,
      'description': description,
      if (hasLocation) 'latitude': latitude,
      if (hasLocation) 'longitude': longitude,
    };
  }

  Map<String, dynamic> toJson() => toMap();

  NearbyPlace copyWith({
    String? id,
    String? cityKey,
    String? tripId,
    String? stopId,
    String? name,
    PlaceType? type,
    int? distanceMeters,
    String? description,
    double? latitude,
    double? longitude,
    bool clearLocation = false,
    bool clearTripId = false,
    bool clearStopId = false,
  }) {
    return NearbyPlace(
      id: id ?? this.id,
      cityKey: cityKey == null ? this.cityKey : normalizeCityKey(cityKey),
      tripId: clearTripId ? null : (tripId ?? this.tripId),
      stopId: clearStopId ? null : (stopId ?? this.stopId),
      name: name ?? this.name,
      type: type ?? this.type,
      distanceMeters: distanceMeters == null
          ? this.distanceMeters
          : (distanceMeters < 0 ? 0 : distanceMeters),
      description: description ?? this.description,
      latitude: clearLocation ? null : (latitude ?? this.latitude),
      longitude: clearLocation ? null : (longitude ?? this.longitude),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is NearbyPlace &&
            id == other.id &&
            cityKey == other.cityKey &&
            tripId == other.tripId &&
            stopId == other.stopId &&
            name == other.name &&
            type == other.type &&
            distanceMeters == other.distanceMeters &&
            description == other.description &&
            latitude == other.latitude &&
            longitude == other.longitude;
  }

  @override
  int get hashCode => Object.hash(
    id,
    cityKey,
    tripId,
    stopId,
    name,
    type,
    distanceMeters,
    description,
    latitude,
    longitude,
  );
}
