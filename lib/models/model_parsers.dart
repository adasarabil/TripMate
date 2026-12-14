import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;

final RegExp _dateOnlyPattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// Safely converts [value] to a trimmed [String], returning [fallback] when
/// [value] is null, blank, or not a [String].
String parseString(dynamic value, {String fallback = ''}) {
  if (value is! String) return fallback;
  final trimmed = value.trim();
  return trimmed.isEmpty ? fallback : trimmed;
}

/// Safely converts [value] to a trimmed non-empty [String], or returns null.
String? parseOptionalString(dynamic value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

int? _tryParseInt(dynamic value) {
  if (value is int) return value;
  if (value is double) return value.isFinite ? value.round() : null;
  if (value is String) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    final asInt = int.tryParse(trimmed);
    if (asInt != null) return asInt;
    final asDouble = double.tryParse(trimmed);
    if (asDouble != null && asDouble.isFinite) return asDouble.round();
  }
  return null;
}

/// Safely parses an [int] from an [int], finite [double], or numeric [String].
int parseInt(dynamic value, {int fallback = 0}) =>
    _tryParseInt(value) ?? fallback;

/// Safely parses a [bool] from a [bool], numeric 0/1, or `'true'`/`'false'`.
bool parseBool(dynamic value, {bool fallback = false}) {
  if (value is bool) return value;
  if (value is num) {
    if (value == 1) return true;
    if (value == 0) return false;
    return fallback;
  }
  if (value is String) {
    final lower = value.trim().toLowerCase();
    if (lower == 'true' || lower == '1') return true;
    if (lower == 'false' || lower == '0') return false;
  }
  return fallback;
}

/// Formats a calendar date as `'YYYY-MM-DD'` without timezone shifting.
String formatDateOnly(DateTime date) {
  final year = date.year.toString().padLeft(4, '0');
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}

/// Parses a `'YYYY-MM-DD'` string directly into a local calendar [DateTime],
/// or converts a [DateTime], Firestore [Timestamp], ISO-8601 string, or epoch
/// milliseconds into a local date-only [DateTime].
DateTime parseDateOnly(dynamic value, {DateTime? fallback}) {
  final defaultDate = fallback ?? DateTime(2000, 1, 1);
  if (value == null) return defaultDate;
  if (value is String) {
    final trimmed = value.trim();
    final match = _dateOnlyPattern.firstMatch(trimmed);
    if (match != null) {
      final year = int.parse(match.group(1)!);
      final month = int.parse(match.group(2)!);
      final day = int.parse(match.group(3)!);
      if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        final candidate = DateTime(year, month, day);
        if (candidate.year == year &&
            candidate.month == month &&
            candidate.day == day) {
          return candidate;
        }
      }
      return defaultDate;
    }
  }
  final parsed = parseOptionalDateTime(value);
  if (parsed == null) return defaultDate;
  return DateTime(parsed.year, parsed.month, parsed.day);
}

/// Formats a timestamp as a UTC ISO-8601 string.
String formatDateTimeUtc(DateTime value) => value.toUtc().toIso8601String();

/// Safely parses a [DateTime], Firestore [Timestamp], ISO-8601 string, or
/// epoch milliseconds into a local [DateTime], or returns null if invalid.
DateTime? parseOptionalDateTime(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value.toLocal();
  if (value is Timestamp) return value.toDate().toLocal();
  if (value is int) {
    try {
      return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true).toLocal();
    } catch (_) {
      return null;
    }
  }
  if (value is String) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    return DateTime.tryParse(trimmed)?.toLocal();
  }
  return null;
}

/// Safely parses a timestamp into a local [DateTime], falling back to
/// [fallback] or the Unix epoch in local time.
DateTime parseDateTime(dynamic value, {DateTime? fallback}) {
  final parsed = parseOptionalDateTime(value);
  if (parsed != null) return parsed;
  return (fallback ?? DateTime.fromMillisecondsSinceEpoch(0)).toLocal();
}

/// Safely converts an [Iterable] into an unmodifiable list of non-empty
/// strings, skipping non-string and blank elements.
List<String> parseStringList(dynamic value) {
  if (value is! Iterable) return const [];
  final items = <String>[];
  for (final element in value) {
    if (element is String) {
      final trimmed = element.trim();
      if (trimmed.isNotEmpty) {
        items.add(trimmed);
      }
    }
  }
  return items.isEmpty ? const [] : List<String>.unmodifiable(items);
}

/// Safely converts a [Map] into an unmodifiable `Map<String, int>`, skipping
/// invalid keys and non-numeric values.
Map<String, int> parseStringIntMap(dynamic value) {
  if (value is! Map) return const {};
  final entries = <String, int>{};
  value.forEach((key, rawValue) {
    if (key is! String) return;
    final trimmedKey = key.trim();
    if (trimmedKey.isEmpty) return;
    final parsedValue = _tryParseInt(rawValue);
    if (parsedValue != null) {
      entries[trimmedKey] = parsedValue;
    }
  });
  return entries.isEmpty ? const {} : Map<String, int>.unmodifiable(entries);
}

/// Safely converts a dynamic [Map] into a `Map<String, dynamic>`, skipping
/// non-string keys.
Map<String, dynamic> parseMap(dynamic value) {
  if (value is! Map) return const {};
  final result = <String, dynamic>{};
  value.forEach((key, entryValue) {
    if (key is String) {
      result[key] = entryValue;
    }
  });
  return result;
}

/// A finite coordinate within ±[limit] degrees, otherwise null. Accepts
/// numbers and numeric strings.
double? parseCoordinate(dynamic value, double limit) {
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
