import 'package:flutter/foundation.dart';

import 'model_parsers.dart';

/// One thing the group should not forget before or during a trip, such as
/// "Passport" or "Interrail pass". It can be assigned to one member or left
/// for everyone.
@immutable
class ChecklistItem {
  const ChecklistItem({
    required this.id,
    required this.tripId,
    required this.title,
    required this.createdBy,
    this.assigneeId,
    this.done = false,
    this.createdAt,
  });

  factory ChecklistItem.fromMap(Map<String, dynamic> map, {String? id}) {
    return ChecklistItem(
      id: id ?? parseString(map['id']),
      tripId: parseString(map['tripId']),
      title: parseString(map['title']),
      createdBy: parseString(map['createdBy']),
      assigneeId: parseOptionalString(map['assigneeId']),
      done: parseBool(map['done']),
      createdAt: parseOptionalDateTime(map['createdAt']),
    );
  }

  factory ChecklistItem.fromJson(Map<String, dynamic> json) =>
      ChecklistItem.fromMap(json);

  final String id;
  final String tripId;
  final String title;

  /// User who added the item.
  final String createdBy;

  /// Member responsible for the item, or null when it is for everyone.
  final String? assigneeId;
  final bool done;
  final DateTime? createdAt;

  bool get isForEveryone => assigneeId == null;

  Map<String, dynamic> toMap() => {
    'id': id,
    'tripId': tripId,
    'title': title,
    'createdBy': createdBy,
    'assigneeId': assigneeId,
    'done': done,
    'createdAt': createdAt == null ? null : formatDateTimeUtc(createdAt!),
  };

  Map<String, dynamic> toJson() => toMap();

  ChecklistItem copyWith({
    String? id,
    String? tripId,
    String? title,
    String? createdBy,
    String? assigneeId,
    bool clearAssignee = false,
    bool? done,
    DateTime? createdAt,
  }) {
    return ChecklistItem(
      id: id ?? this.id,
      tripId: tripId ?? this.tripId,
      title: title ?? this.title,
      createdBy: createdBy ?? this.createdBy,
      assigneeId: clearAssignee ? null : (assigneeId ?? this.assigneeId),
      done: done ?? this.done,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ChecklistItem &&
      other.id == id &&
      other.tripId == tripId &&
      other.title == title &&
      other.createdBy == createdBy &&
      other.assigneeId == assigneeId &&
      other.done == done &&
      other.createdAt == createdAt;

  @override
  int get hashCode => Object.hash(
    id,
    tripId,
    title,
    createdBy,
    assigneeId,
    done,
    createdAt,
  );
}
