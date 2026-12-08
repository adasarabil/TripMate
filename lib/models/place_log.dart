import 'package:flutter/foundation.dart';

import 'model_parsers.dart';
import 'place_type.dart';

/// A rated place a member logged at a trip stop, stored in the
/// `place_logs` collection.
@immutable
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

  /// Star rating from 1 to 5.
  final int rating;
  final String authorId;

  /// ID of the nearby place this log was created from, if any.
  final String? placeId;
  final String? note;
  final String? location;
  final String? imageUrl;

  /// Builds a log from a Firestore document or JSON map. Missing or
  /// wrong-typed fields fall back to safe values, and the rating is kept
  /// between 1 and 5.
  factory PlaceLog.fromMap(Map<String, dynamic> map, {String? id}) {
    return PlaceLog(
      id: parseOptionalString(id) ?? parseString(map['id']),
      tripId: parseString(map['tripId']),
      stopId: parseString(map['stopId']),
      name: parseString(map['name']),
      type: PlaceType.fromString(map['type']),
      rating: parseInt(map['rating'], fallback: 1).clamp(1, 5),
      authorId: parseString(map['authorId']),
      placeId: parseOptionalString(map['placeId']),
      note: parseOptionalString(map['note']),
      location: parseOptionalString(map['location']),
      imageUrl: parseOptionalString(map['imageUrl']),
    );
  }

  factory PlaceLog.fromJson(Map<String, dynamic> json) =>
      PlaceLog.fromMap(json);

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'tripId': tripId,
      'stopId': stopId,
      'name': name,
      'type': type.name,
      'rating': rating,
      'authorId': authorId,
      'placeId': placeId,
      'note': note,
      'location': location,
      'imageUrl': imageUrl,
    };
  }

  Map<String, dynamic> toJson() => toMap();

  PlaceLog copyWith({
    String? id,
    String? tripId,
    String? stopId,
    String? name,
    PlaceType? type,
    int? rating,
    String? authorId,
    String? placeId,
    String? note,
    String? location,
    String? imageUrl,
    bool clearPlaceId = false,
    bool clearNote = false,
    bool clearLocation = false,
    bool clearImageUrl = false,
  }) {
    return PlaceLog(
      id: id ?? this.id,
      tripId: tripId ?? this.tripId,
      stopId: stopId ?? this.stopId,
      name: name ?? this.name,
      type: type ?? this.type,
      rating: rating == null ? this.rating : rating.clamp(1, 5),
      authorId: authorId ?? this.authorId,
      placeId: clearPlaceId ? null : (placeId ?? this.placeId),
      note: clearNote ? null : (note ?? this.note),
      location: clearLocation ? null : (location ?? this.location),
      imageUrl: clearImageUrl ? null : (imageUrl ?? this.imageUrl),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is PlaceLog &&
            id == other.id &&
            tripId == other.tripId &&
            stopId == other.stopId &&
            name == other.name &&
            type == other.type &&
            rating == other.rating &&
            authorId == other.authorId &&
            placeId == other.placeId &&
            note == other.note &&
            location == other.location &&
            imageUrl == other.imageUrl;
  }

  @override
  int get hashCode => Object.hash(
    id,
    tripId,
    stopId,
    name,
    type,
    rating,
    authorId,
    placeId,
    note,
    location,
    imageUrl,
  );
}
