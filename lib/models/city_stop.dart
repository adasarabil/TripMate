import 'package:flutter/foundation.dart';

import 'model_parsers.dart';

/// One city of a trip's route, stored inside the trip's `stops` list.
///
/// [arrival] and [departure] are calendar days, so they are saved as
/// `'YYYY-MM-DD'` and never shift with the device time zone.
@immutable
class CityStop {
  const CityStop({
    required this.id,
    required this.name,
    required this.arrival,
    required this.departure,
    required this.hotelName,
    required this.hotelAddress,
  });

  final String id;
  final String name;
  final DateTime arrival;
  final DateTime departure;
  final String hotelName;
  final String hotelAddress;

  /// Builds a stop from a Firestore or JSON map. If only one of the two days
  /// is valid it is used for both, and a departure before the arrival is
  /// moved to the arrival day.
  factory CityStop.fromMap(Map<String, dynamic> map, {String? id}) {
    final arrival = parseDateOnly(
      map['arrival'],
      fallback: parseDateOnly(map['departure']),
    );
    final departure = parseDateOnly(map['departure'], fallback: arrival);
    return CityStop(
      id: parseOptionalString(id) ?? parseString(map['id']),
      name: parseString(map['name'], fallback: 'Unnamed city'),
      arrival: arrival,
      departure: departure.isBefore(arrival) ? arrival : departure,
      hotelName: parseString(map['hotelName']),
      hotelAddress: parseString(map['hotelAddress']),
    );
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
  };

  Map<String, dynamic> toJson() => toMap();

  CityStop copyWith({
    String? id,
    String? name,
    DateTime? arrival,
    DateTime? departure,
    String? hotelName,
    String? hotelAddress,
  }) {
    return CityStop(
      id: id ?? this.id,
      name: name ?? this.name,
      arrival: arrival ?? this.arrival,
      departure: departure ?? this.departure,
      hotelName: hotelName ?? this.hotelName,
      hotelAddress: hotelAddress ?? this.hotelAddress,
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
          other.hotelAddress == hotelAddress;

  @override
  int get hashCode =>
      Object.hash(id, name, arrival, departure, hotelName, hotelAddress);
}
