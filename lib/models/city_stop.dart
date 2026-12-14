import 'package:flutter/foundation.dart';

import 'model_parsers.dart';

/// One city of a trip's route, stored inside the trip's `stops` list.
///
/// [arrival] and [departure] are calendar days, so they are saved as
/// `'YYYY-MM-DD'` and never shift with the device time zone.
///
/// [latitude] and [longitude] place the stop on the trip map. They are
/// optional: a stop without them is looked up by name when the map opens.
@immutable
class CityStop {
  const CityStop({
    required this.id,
    required this.name,
    required this.arrival,
    required this.departure,
    required this.hotelName,
    required this.hotelAddress,
    this.latitude,
    this.longitude,
  }) : assert((latitude == null) == (longitude == null));

  final String id;
  final String name;
  final DateTime arrival;
  final DateTime departure;
  final String hotelName;
  final String hotelAddress;
  final double? latitude;
  final double? longitude;

  bool get hasLocation => latitude != null && longitude != null;

  /// Builds a stop from a Firestore or JSON map. If only one of the two days
  /// is valid it is used for both, and a departure before the arrival is
  /// moved to the arrival day.
  factory CityStop.fromMap(Map<String, dynamic> map, {String? id}) {
    final arrival = parseDateOnly(
      map['arrival'],
      fallback: parseDateOnly(map['departure']),
    );
    final departure = parseDateOnly(map['departure'], fallback: arrival);
    final latitude = _parseCoordinate(map['latitude'], 90);
    final longitude = _parseCoordinate(map['longitude'], 180);
    final located = latitude != null && longitude != null;
    return CityStop(
      id: parseOptionalString(id) ?? parseString(map['id']),
      name: parseString(map['name'], fallback: 'Unnamed city'),
      arrival: arrival,
      departure: departure.isBefore(arrival) ? arrival : departure,
      hotelName: parseString(map['hotelName']),
      hotelAddress: parseString(map['hotelAddress']),
      latitude: located ? latitude : null,
      longitude: located ? longitude : null,
    );
  }

  /// A finite number within ±[limit], otherwise null.
  static double? _parseCoordinate(dynamic value, double limit) {
    final number = switch (value) {
      num n => n.toDouble(),
      String text => double.tryParse(text.trim()),
      _ => null,
    };
    if (number == null || !number.isFinite || number.abs() > limit) {
      return null;
    }
    return number;
  }

  factory CityStop.fromJson(Map<String, dynamic> json) =>
      CityStop.fromMap(json);

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'arrival': formatDateOnly(arrival),
    'departure': formatDateOnly(departure),
    'hotelName': hotelName,
    'hotelAddress': hotelAddress,
    if (hasLocation) 'latitude': latitude,
    if (hasLocation) 'longitude': longitude,
  };

  Map<String, dynamic> toJson() => toMap();

  CityStop copyWith({
    String? id,
    String? name,
    DateTime? arrival,
    DateTime? departure,
    String? hotelName,
    String? hotelAddress,
    double? latitude,
    double? longitude,
    bool clearLocation = false,
  }) {
    return CityStop(
      id: id ?? this.id,
      name: name ?? this.name,
      arrival: arrival ?? this.arrival,
      departure: departure ?? this.departure,
      hotelName: hotelName ?? this.hotelName,
      hotelAddress: hotelAddress ?? this.hotelAddress,
      latitude: clearLocation ? null : latitude ?? this.latitude,
      longitude: clearLocation ? null : longitude ?? this.longitude,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CityStop &&
          other.id == id &&
          other.name == name &&
          other.arrival == arrival &&
          other.departure == departure &&
          other.hotelName == hotelName &&
          other.hotelAddress == hotelAddress &&
          other.latitude == latitude &&
          other.longitude == longitude;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    arrival,
    departure,
    hotelName,
    hotelAddress,
    latitude,
    longitude,
  );
}
