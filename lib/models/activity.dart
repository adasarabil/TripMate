import 'package:cloud_firestore/cloud_firestore.dart';

/// One item in a city stop's daily itinerary.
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

  /// Builds an activity from a Firestore document. Missing or wrong-typed
  /// fields fall back to safe defaults instead of throwing.
  factory Activity.fromMap(String id, Map<String, dynamic>? map) {
    final data = map ?? const <String, dynamic>{};
    return Activity(
      id: id,
      tripId: _string(data['tripId']) ?? '',
      stopId: _string(data['stopId']) ?? '',
      start: _date(data['start']) ?? DateTime.fromMillisecondsSinceEpoch(0),
      title: _string(data['title']) ?? 'Untitled activity',
      location: _string(data['location']),
      note: _string(data['note']),
    );
  }

  Map<String, dynamic> toMap() => {
    'tripId': tripId,
    'stopId': stopId,
    'start': Timestamp.fromDate(start),
    'title': title,
    if (location != null) 'location': location,
    if (note != null) 'note': note,
  };

  Activity copyWith({
    DateTime? start,
    String? title,
    String? location,
    String? note,
  }) {
    return Activity(
      id: id,
      tripId: tripId,
      stopId: stopId,
      start: start ?? this.start,
      title: title ?? this.title,
      location: location ?? this.location,
      note: note ?? this.note,
    );
  }

  static String? _string(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static DateTime? _date(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    return null;
  }
}
