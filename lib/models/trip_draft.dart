import 'package:flutter/foundation.dart';

import 'model_parsers.dart';

/// An unfinished New Trip form, kept on the device so the user can continue
/// it later. Every field is optional because the form can stop anywhere.
@immutable
class TripDraft {
  const TripDraft({
    this.title = '',
    this.groupId,
    this.start,
    this.end,
    this.currencyCode,
    this.coverAsset,
  });

  final String title;
  final String? groupId;
  final DateTime? start;
  final DateTime? end;

  /// Null while the form still uses the user's default currency.
  final String? currencyCode;
  final String? coverAsset;

  /// True when there is nothing worth restoring.
  bool get isEmpty => this == const TripDraft();

  /// Reads a saved draft. Missing or broken fields are left empty.
  factory TripDraft.fromMap(Map<String, dynamic> map) => TripDraft(
    title: parseString(map['title']),
    groupId: parseOptionalString(map['groupId']),
    start: _parseDay(map['start']),
    end: _parseDay(map['end']),
    currencyCode: parseOptionalString(map['currencyCode']),
    coverAsset: parseOptionalString(map['coverAsset']),
  );

  /// Accepts only a real `'YYYY-MM-DD'` day, so `'2027-02-31'` is not
  /// silently moved to March.
  static DateTime? _parseDay(dynamic value) {
    final day = parseOptionalDateTime(value);
    return day != null && formatDateOnly(day) == value ? day : null;
  }

  Map<String, dynamic> toMap() => {
    'title': title,
    'groupId': ?groupId,
    if (start != null) 'start': formatDateOnly(start!),
    if (end != null) 'end': formatDateOnly(end!),
    'currencyCode': ?currencyCode,
    'coverAsset': ?coverAsset,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TripDraft &&
          other.title == title &&
          other.groupId == groupId &&
          other.start == start &&
          other.end == end &&
          other.currencyCode == currencyCode &&
          other.coverAsset == coverAsset;

  @override
  int get hashCode =>
      Object.hash(title, groupId, start, end, currencyCode, coverAsset);
}
