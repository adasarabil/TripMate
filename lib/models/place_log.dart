import 'place_type.dart';

/// A place a trip member visited and rated during a city stop.
class PlaceLog {
  const PlaceLog({
    required this.id,
    required this.tripId,
    required this.stopId,
    required this.name,
    required this.type,
    required this.rating,
    required this.authorId,
    this.placeId,
    this.note,
    this.location,
    this.imageUrl,
  });

  final String id;
  final String tripId;
  final String stopId;
  final String name;
  final PlaceType type;

  /// 1 to 5 stars.
  final int rating;
  final String authorId;

  final String? placeId;
  final String? note;
  final String? location;
  final String? imageUrl;

  /// Builds a log from a Firestore document. Missing or wrong-typed
  /// fields fall back to safe defaults instead of throwing.
  factory PlaceLog.fromMap(String id, Map<String, dynamic>? map) {
    final data = map ?? const <String, dynamic>{};
    final rating = data['rating'];
    return PlaceLog(
      id: id,
      tripId: _string(data['tripId']) ?? '',
      stopId: _string(data['stopId']) ?? '',
      name: _string(data['name']) ?? 'Unnamed place',
      type: PlaceType.fromName(data['type']),
      rating: rating is num ? rating.toInt().clamp(1, 5) : 1,
      authorId: _string(data['authorId']) ?? '',
      placeId: _string(data['placeId']),
      note: _string(data['note']),
      location: _string(data['location']),
      imageUrl: _string(data['imageUrl']),
    );
  }

  Map<String, dynamic> toMap() => {
    'tripId': tripId,
    'stopId': stopId,
    'name': name,
    'type': type.name,
    'rating': rating,
    'authorId': authorId,
    if (placeId != null) 'placeId': placeId,
    if (note != null) 'note': note,
    if (location != null) 'location': location,
    if (imageUrl != null) 'imageUrl': imageUrl,
  };

  PlaceLog copyWith({
    String? name,
    PlaceType? type,
    int? rating,
    String? note,
    String? location,
    String? imageUrl,
  }) {
    return PlaceLog(
      id: id,
      tripId: tripId,
      stopId: stopId,
      name: name ?? this.name,
      type: type ?? this.type,
      rating: rating ?? this.rating,
      authorId: authorId,
      placeId: placeId,
      note: note ?? this.note,
      location: location ?? this.location,
      imageUrl: imageUrl ?? this.imageUrl,
    );
  }

  static String? _string(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
