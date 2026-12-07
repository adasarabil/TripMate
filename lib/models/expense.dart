import 'package:flutter/foundation.dart';

import 'model_parsers.dart';

/// How an expense is shared between members.
enum SplitType {
  equal,
  custom;

  /// Parses a stored value such as `'custom'`. Unknown or missing values
  /// fall back to [SplitType.equal].
  static SplitType fromString(dynamic value) {
    final text = parseString(value).toLowerCase();
    for (final type in SplitType.values) {
      if (type.name == text) return type;
    }
    return SplitType.equal;
  }
}

/// One shared expense of a trip. Money is always kept in minor units
/// (cents) so splits never lose a cent to rounding.
@immutable
class Expense {
  Expense({
    required this.id,
    required this.tripId,
    required this.description,
    required this.amountMinor,
    required this.paidByUserId,
    required Map<String, int> sharesMinorById,
    required this.splitType,
    this.createdAt,
  }) : sharesMinorById = Map.unmodifiable(sharesMinorById);

  final String id;
  final String tripId;
  final String description;
  final int amountMinor;
  final String paidByUserId;

  /// Member ID → that member's share. Shares always add up to [amountMinor].
  final Map<String, int> sharesMinorById;
  final SplitType splitType;
  final DateTime? createdAt;

  /// Builds an expense from a Firestore document or JSON map. Missing or
  /// broken fields fall back to safe defaults instead of throwing; negative
  /// amounts become 0 and negative shares are dropped.
  factory Expense.fromMap(Map<String, dynamic> map, {String? id}) {
    final amount = parseInt(map['amountMinor']);
    return Expense(
      id: parseOptionalString(id) ?? parseString(map['id']),
      tripId: parseString(map['tripId']),
      description: parseString(map['description']),
      amountMinor: amount < 0 ? 0 : amount,
      paidByUserId: parseString(map['paidByUserId']),
      sharesMinorById: {
        for (final entry in parseStringIntMap(map['sharesMinorById']).entries)
          if (entry.value >= 0) entry.key: entry.value,
      },
      splitType: SplitType.fromString(map['splitType']),
      createdAt: parseOptionalDateTime(map['createdAt']),
    );
  }

  factory Expense.fromJson(Map<String, dynamic> json) => Expense.fromMap(json);

  Map<String, dynamic> toMap() => {
    'id': id,
    'tripId': tripId,
    'description': description,
    'amountMinor': amountMinor,
    'paidByUserId': paidByUserId,
    'sharesMinorById': Map<String, int>.of(sharesMinorById),
    'splitType': splitType.name,
    'createdAt': createdAt == null ? null : formatDateTimeUtc(createdAt!),
  };

  Map<String, dynamic> toJson() => toMap();

  Expense copyWith({
    String? id,
    String? tripId,
    String? description,
    int? amountMinor,
    String? paidByUserId,
    Map<String, int>? sharesMinorById,
    SplitType? splitType,
    DateTime? createdAt,
  }) {
    return Expense(
      id: id ?? this.id,
      tripId: tripId ?? this.tripId,
      description: description ?? this.description,
      amountMinor: amountMinor ?? this.amountMinor,
      paidByUserId: paidByUserId ?? this.paidByUserId,
      sharesMinorById: sharesMinorById ?? this.sharesMinorById,
      splitType: splitType ?? this.splitType,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Expense &&
      other.id == id &&
      other.tripId == tripId &&
      other.description == description &&
      other.amountMinor == amountMinor &&
      other.paidByUserId == paidByUserId &&
      mapEquals(other.sharesMinorById, sharesMinorById) &&
      other.splitType == splitType &&
      other.createdAt == createdAt;

  @override
  int get hashCode => Object.hash(
    id,
    tripId,
    description,
    amountMinor,
    paidByUserId,
    Object.hashAllUnordered(
      sharesMinorById.entries.map(
        (entry) => Object.hash(entry.key, entry.value),
      ),
    ),
    splitType,
    createdAt,
  );
}

/// "[fromUserId] pays [toUserId] [amountMinor]" to settle up.
@immutable
class Settlement {
  const Settlement({
    required this.fromUserId,
    required this.toUserId,
    required this.amountMinor,
  });

  final String fromUserId;
  final String toUserId;
  final int amountMinor;

  /// Stable key used to remember that this transfer was marked as paid.
  String get key => '$fromUserId>$toUserId:$amountMinor';

  factory Settlement.fromMap(Map<String, dynamic> map) {
    final amount = parseInt(map['amountMinor']);
    return Settlement(
      fromUserId: parseString(map['fromUserId']),
      toUserId: parseString(map['toUserId']),
      amountMinor: amount < 0 ? 0 : amount,
    );
  }

  factory Settlement.fromJson(Map<String, dynamic> json) =>
      Settlement.fromMap(json);

  Map<String, dynamic> toMap() => {
    'fromUserId': fromUserId,
    'toUserId': toUserId,
    'amountMinor': amountMinor,
  };

  Map<String, dynamic> toJson() => toMap();

  @override
  bool operator ==(Object other) =>
      other is Settlement &&
      other.fromUserId == fromUserId &&
      other.toUserId == toUserId &&
      other.amountMinor == amountMinor;

  @override
  int get hashCode => Object.hash(fromUserId, toUserId, amountMinor);
}
