import 'package:flutter/foundation.dart';

import 'city_stop.dart';
import 'model_parsers.dart';

enum TransportMode {
  bus('Bus'),
  train('Train'),
  flight('Flight');

  const TransportMode(this.label);

  final String label;

  /// Parses a stored value such as `'train'`. Unknown or missing values fall
  /// back to [TransportMode.bus].
  static TransportMode fromString(dynamic value) {
    final text = parseString(value).toLowerCase();
    for (final mode in TransportMode.values) {
      if (mode.name == text) return mode;
    }
    return TransportMode.bus;
  }
}

/// One saved way to travel a directed leg between two stops of a trip.
@immutable
class TransportOption {
  const TransportOption({
    required this.id,
    required this.tripId,
    required this.fromStopId,
    required this.toStopId,
    required this.mode,
    required this.company,
    required this.priceMinor,
    required this.durationMinutes,
    required this.departure,
  });

  final String id;
  final String tripId;
  final String fromStopId;
  final String toStopId;
  final TransportMode mode;
  final String company;

  /// Price in minor units (cents, kuruş) of the trip currency.
  final int priceMinor;
  final int durationMinutes;
  final DateTime departure;

  bool isFor(String tripId, String fromStopId, String toStopId) =>
      this.tripId == tripId &&
      this.fromStopId == fromStopId &&
      this.toStopId == toStopId;

  /// Builds an option from a Firestore document or JSON map. Missing or
  /// broken fields fall back to safe defaults; negative prices and durations
  /// become 0.
  factory TransportOption.fromMap(Map<String, dynamic> map, {String? id}) {
    final price = parseInt(map['priceMinor']);
    final duration = parseInt(map['durationMinutes']);
    return TransportOption(
      id: parseOptionalString(id) ?? parseString(map['id']),
      tripId: parseString(map['tripId']),
      fromStopId: parseString(map['fromStopId']),
      toStopId: parseString(map['toStopId']),
      mode: TransportMode.fromString(map['mode']),
      company: parseString(map['company']),
      priceMinor: price < 0 ? 0 : price,
      durationMinutes: duration < 0 ? 0 : duration,
      departure: parseDateTime(map['departure']),
    );
  }

  factory TransportOption.fromJson(Map<String, dynamic> json) =>
      TransportOption.fromMap(json);

  Map<String, dynamic> toMap() => {
    'id': id,
    'tripId': tripId,
    'fromStopId': fromStopId,
    'toStopId': toStopId,
    'mode': mode.name,
    'company': company,
    'priceMinor': priceMinor,
    'durationMinutes': durationMinutes,
    'departure': formatDateTimeUtc(departure),
  };

  Map<String, dynamic> toJson() => toMap();

  TransportOption copyWith({
    String? id,
    String? tripId,
    String? fromStopId,
    String? toStopId,
    TransportMode? mode,
    String? company,
    int? priceMinor,
    int? durationMinutes,
    DateTime? departure,
  }) {
    return TransportOption(
      id: id ?? this.id,
      tripId: tripId ?? this.tripId,
      fromStopId: fromStopId ?? this.fromStopId,
      toStopId: toStopId ?? this.toStopId,
      mode: mode ?? this.mode,
      company: company ?? this.company,
      priceMinor: priceMinor ?? this.priceMinor,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      departure: departure ?? this.departure,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TransportOption &&
          other.id == id &&
          other.tripId == tripId &&
          other.fromStopId == fromStopId &&
          other.toStopId == toStopId &&
          other.mode == mode &&
          other.company == company &&
          other.priceMinor == priceMinor &&
          other.durationMinutes == durationMinutes &&
          other.departure == departure;

  @override
  int get hashCode => Object.hash(
    id,
    tripId,
    fromStopId,
    toStopId,
    mode,
    company,
    priceMinor,
    durationMinutes,
    departure,
  );
}

/// A pair of neighbouring stops in the current route order.
class RouteLeg {
  const RouteLeg({
    required this.index,
    required this.from,
    required this.to,
    required this.cheapest,
  });

  /// Zero-based position of the leg in the route.
  final int index;
  final CityStop from;
  final CityStop to;
  final TransportOption? cheapest;
}

class RouteCostSummary {
  const RouteCostSummary({
    required this.totalMinor,
    required this.legCount,
    required this.missingLegCount,
  });

  /// Sum of the cheapest option of every leg that has at least one option.
  final int totalMinor;
  final int legCount;
  final int missingLegCount;

  bool get isComplete => missingLegCount == 0;
}
