import 'package:flutter/foundation.dart';

import 'model_parsers.dart';

/// A scheduled activity on one day of a trip stop, stored in the
/// `activities` collection.
@immutable
class Activity {
  const Activity({
    required this.id,
    required this.tripId,
    required this.stopId,
    required this.start,
    required this.title,
    this.location,
    this.note,
  });

  final String id;
  final String tripId;
  final String stopId;

  final DateTime start;
  final String title;
  final String? location;
  final String? note;

  /// Builds an activity from a Firestore document or JSON map. Missing or
  /// wrong-typed fields fall back to empty values instead of throwing.
  factory Activity.fromMap(Map<String, dynamic> map, {String? id}) {
    return Activity(
      id: parseOptionalString(id) ?? parseString(map['id']),
      tripId: parseString(map['tripId']),
      stopId: parseString(map['stopId']),
      start: parseDateTime(map['start']),
      title: parseString(map['title']),
      location: parseOptionalString(map['location']),
      note: parseOptionalString(map['note']),
    );
  }

  factory Activity.fromJson(Map<String, dynamic> json) =>
      Activity.fromMap(json);

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'tripId': tripId,
      'stopId': stopId,
      'start': formatDateTimeUtc(start),
      'title': title,
      'location': location,
      'note': note,
    };
  }

  Map<String, dynamic> toJson() => toMap();

  Activity copyWith({
    String? id,
    String? tripId,
    String? stopId,
    DateTime? start,
    String? title,
    String? location,
    String? note,
    bool clearLocation = false,
    bool clearNote = false,
  }) {
    return Activity(
      id: id ?? this.id,
      tripId: tripId ?? this.tripId,
      stopId: stopId ?? this.stopId,
      start: start ?? this.start,
      title: title ?? this.title,
      location: clearLocation ? null : (location ?? this.location),
      note: clearNote ? null : (note ?? this.note),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is Activity &&
            id == other.id &&
            tripId == other.tripId &&
            stopId == other.stopId &&
            start == other.start &&
            title == other.title &&
            location == other.location &&
            note == other.note;
  }

  @override
  int get hashCode =>
      Object.hash(id, tripId, stopId, start, title, location, note);
}
