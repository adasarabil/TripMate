import 'package:flutter/foundation.dart';

import 'model_parsers.dart';

/// What happened in a group.
enum GroupActivityType {
  created,
  joined,
  left,
  memberAdded,
  memberRemoved,
  renamed,
  ownerChanged;

  /// The stored name, or null for an unknown value.
  static GroupActivityType? tryParse(dynamic value) {
    final name = parseString(value);
    for (final type in values) {
      if (type.name == name) return type;
    }
    return null;
  }
}

/// One entry in a group's activity feed, stored in
/// `groups/{groupId}/activity/{id}`.
///
/// [actorId] is the user who did it; [targetUserId] is the member it was
/// done to (added, removed or made owner); [detail] holds extra text such
/// as the group name at creation or after renaming.
@immutable
class GroupActivity {
  const GroupActivity({
    required this.id,
    required this.groupId,
    required this.type,
    required this.actorId,
    required this.createdAt,
    this.targetUserId,
    this.detail,
  });

  final String id;
  final String groupId;
  final GroupActivityType type;
  final String actorId;
  final String? targetUserId;
  final String? detail;
  final DateTime createdAt;

  /// Builds an entry from a Firestore document or JSON map. Returns null when
  /// the type is unknown, so newer entries do not break older app versions.
  static GroupActivity? tryFromMap(
    Map<String, dynamic> map, {
    String? id,
    String? groupId,
  }) {
    final type = GroupActivityType.tryParse(map['type']);
    if (type == null) return null;
    return GroupActivity(
      id: parseOptionalString(id) ?? parseString(map['id']),
      groupId: parseOptionalString(groupId) ?? parseString(map['groupId']),
      type: type,
      actorId: parseString(map['actorId']),
      targetUserId: parseOptionalString(map['targetUserId']),
      detail: parseOptionalString(map['detail']),
      createdAt: parseDateTime(map['createdAt']),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    'id': id,
    'groupId': groupId,
    'type': type.name,
    'actorId': actorId,
    if (targetUserId != null) 'targetUserId': targetUserId,
    if (detail != null) 'detail': detail,
    'createdAt': formatDateTimeUtc(createdAt),
  };

  GroupActivity copyWith({String? id}) => GroupActivity(
    id: id ?? this.id,
    groupId: groupId,
    type: type,
    actorId: actorId,
    targetUserId: targetUserId,
    detail: detail,
    createdAt: createdAt,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GroupActivity &&
          id == other.id &&
          groupId == other.groupId &&
          type == other.type &&
          actorId == other.actorId &&
          targetUserId == other.targetUserId &&
          detail == other.detail &&
          createdAt == other.createdAt;

  @override
  int get hashCode =>
      Object.hash(id, groupId, type, actorId, targetUserId, detail, createdAt);
}
