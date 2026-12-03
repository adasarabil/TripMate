import 'place_type.dart';

/// A suggested place close to a city stop, shown on the Nearby screen.
class NearbyPlace {
  const NearbyPlace({
    required this.id,
    required this.tripId,
    required this.stopId,
    required this.name,
    required this.type,
    required this.distanceMeters,
    required this.description,
  });

  final String id;
  final String tripId;
  final String stopId;
  final String name;
  final PlaceType type;

  final int distanceMeters;
  final String description;

  /// Builds a place from a Firestore document. Missing or wrong-typed
  /// fields fall back to safe defaults instead of throwing.
  factory NearbyPlace.fromMap(String id, Map<String, dynamic>? map) {
    final data = map ?? const <String, dynamic>{};
    final distance = data['distanceMeters'];
    return NearbyPlace(
      id: id,
      tripId: _string(data['tripId']) ?? '',
      stopId: _string(data['stopId']) ?? '',
      name: _string(data['name']) ?? 'Unnamed place',
      type: PlaceType.fromName(data['type']),
      distanceMeters: distance is num && distance >= 0 ? distance.toInt() : 0,
      description: _string(data['description']) ?? '',
    );
  }

  Map<String, dynamic> toMap() => {
    'tripId': tripId,
    'stopId': stopId,
    'name': name,
    'type': type.name,
    'distanceMeters': distanceMeters,
    'description': description,
  };

  static String? _string(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
