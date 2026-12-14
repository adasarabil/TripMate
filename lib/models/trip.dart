import 'package:flutter/foundation.dart';

import 'city_stop.dart';
import 'model_parsers.dart';

/// A group trip stored in the `trips` collection, including its route.
///
/// [start] and [end] are calendar days saved as `'YYYY-MM-DD'`; [createdAt]
/// is a real timestamp saved in UTC.
@immutable
class Trip {
  const Trip({
    required this.id,
    required this.title,
    required this.groupId,
    this.ownerId = '',
    this.memberIds = const [],
    required this.start,
    required this.end,
    required this.currencyCode,
    required this.stops,
    this.coverAsset,
    this.imageUrl,
    this.createdAt,
    this.budgetMinor,
  }) : assert(budgetMinor == null || budgetMinor > 0);

  final String id;
  final String title;
  final String groupId;
  final String ownerId;

  /// Copy of the group's member IDs, used to query a user's own trips.
  final List<String> memberIds;
  final DateTime start;
  final DateTime end;
  final String currencyCode;

  /// City stops in route order.
  final List<CityStop> stops;
  final String? coverAsset;
  final String? imageUrl;
  final DateTime? createdAt;

  /// Optional spending target for the whole trip, in minor units of
  /// [currencyCode]. Null when the group has not set one.
  final int? budgetMinor;

  /// Builds a trip from a Firestore document or JSON map. Entries of `stops`
  /// that are not maps are skipped. If only one of the two days is valid it
  /// is used for both, and an end before the start is moved to the start day.
  factory Trip.fromMap(Map<String, dynamic> map, {String? id}) {
    final start = parseDateOnly(
      map['start'],
      fallback: parseDateOnly(map['end']),
    );
    final end = parseDateOnly(map['end'], fallback: start);
    return Trip(
      id: parseOptionalString(id) ?? parseString(map['id']),
      title: parseString(map['title'], fallback: 'Untitled trip'),
      groupId: parseString(map['groupId']),
      ownerId: parseString(map['ownerId']),
      memberIds: List.unmodifiable(parseStringList(map['memberIds'])),
      start: start,
      end: end.isBefore(start) ? start : end,
      currencyCode: parseString(map['currencyCode'], fallback: 'EUR'),
      stops: _parseStops(map['stops']),
      coverAsset: parseOptionalString(map['coverAsset']),
      imageUrl: parseOptionalString(map['imageUrl']),
      createdAt: parseOptionalDateTime(map['createdAt']),
      budgetMinor: _parseBudget(map['budgetMinor']),
    );
  }

  static int? _parseBudget(dynamic value) {
    final budget = parseInt(value);
    return budget > 0 ? budget : null;
  }

  factory Trip.fromJson(Map<String, dynamic> json) => Trip.fromMap(json);

  static List<CityStop> _parseStops(dynamic value) {
    if (value is! Iterable) return const [];
    return List.unmodifiable([
      for (final stop in value)
        if (stop is Map) CityStop.fromMap(parseMap(stop)),
    ]);
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'title': title,
    'groupId': groupId,
    'ownerId': ownerId,
    'memberIds': List.of(memberIds),
    'start': formatDateOnly(start),
    'end': formatDateOnly(end),
    'currencyCode': currencyCode,
    'coverAsset': coverAsset,
    'imageUrl': imageUrl,
    'createdAt': createdAt == null ? null : formatDateTimeUtc(createdAt!),
    'stops': [for (final stop in stops) stop.toMap()],
    'budgetMinor': ?budgetMinor,
  };

  Map<String, dynamic> toJson() => toMap();

  Trip copyWith({
    String? id,
    String? title,
    String? groupId,
    String? ownerId,
    List<String>? memberIds,
    DateTime? start,
    DateTime? end,
    String? currencyCode,
    List<CityStop>? stops,
    String? coverAsset,
    String? imageUrl,
    DateTime? createdAt,
    int? budgetMinor,
    bool clearBudget = false,
  }) {
    return Trip(
      id: id ?? this.id,
      title: title ?? this.title,
      groupId: groupId ?? this.groupId,
      ownerId: ownerId ?? this.ownerId,
      memberIds: memberIds == null
          ? this.memberIds
          : List.unmodifiable(memberIds),
      start: start ?? this.start,
      end: end ?? this.end,
      currencyCode: currencyCode ?? this.currencyCode,
      stops: stops == null ? this.stops : List.unmodifiable(stops),
      coverAsset: coverAsset ?? this.coverAsset,
      imageUrl: imageUrl ?? this.imageUrl,
      createdAt: createdAt ?? this.createdAt,
      budgetMinor: clearBudget ? null : budgetMinor ?? this.budgetMinor,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Trip &&
          other.id == id &&
          other.title == title &&
          other.groupId == groupId &&
          other.ownerId == ownerId &&
          listEquals(other.memberIds, memberIds) &&
          other.start == start &&
          other.end == end &&
          other.currencyCode == currencyCode &&
          listEquals(other.stops, stops) &&
          other.coverAsset == coverAsset &&
          other.imageUrl == imageUrl &&
          other.createdAt == createdAt &&
          other.budgetMinor == budgetMinor;

  @override
  int get hashCode => Object.hash(
    id,
    title,
    groupId,
    ownerId,
    Object.hashAll(memberIds),
    start,
    end,
    currencyCode,
    Object.hashAll(stops),
    coverAsset,
    imageUrl,
    createdAt,
    budgetMinor,
  );
}
