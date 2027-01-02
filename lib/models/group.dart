import 'package:flutter/foundation.dart';

import 'model_parsers.dart';

/// Result of inviting a user by username from Group Detail.
enum InviteResult { added, empty, unknownUser, alreadyMember, unknownGroup }

/// Result of entering an invite code on Join Group.
enum JoinResult { joined, notFound, alreadyMember }

/// A travel group stored in the `groups` collection.
///
/// Leaving a group adds the user to [hiddenByUserIds] instead of removing
/// them from [memberIds], so old trips and expenses still resolve the group.
@immutable
class Group {
  const Group({
    required this.id,
    required this.name,
    required this.inviteCode,
    required this.ownerId,
    required this.memberIds,
    this.hiddenByUserIds = const [],
    this.tripIds = const [],
    this.createdAt,
    this.emoji,
    this.colorIndex,
  });

  /// Number of colors a group can pick from; [colorIndex] is below this.
  static const colorCount = 8;

  /// Longest group name the security rules accept. The rules count UTF-16
  /// code units, like [String.length], so an emoji counts as 2 or more.
  static const maxNameLength = 100;

  /// Whether [name], once trimmed, is short enough for the rules.
  static bool nameFits(String name) => name.trim().length <= maxNameLength;

  final String id;
  final String name;
  final String inviteCode;
  final String ownerId;
  final List<String> memberIds;
  final List<String> hiddenByUserIds;
  final List<String> tripIds;
  final DateTime? createdAt;

  /// Emoji shown on the group's avatar, or null to show its initial.
  final String? emoji;

  /// Avatar color from the app's group palette, or null for the default.
  final int? colorIndex;

  /// Whether [userId] is a member who has not left the group.
  bool isVisibleTo(String userId) =>
      memberIds.contains(userId) && !hiddenByUserIds.contains(userId);

  /// Upper-cases and trims a typed or stored invite code.
  static String normalizeInviteCode(dynamic value) =>
      parseString(value).toUpperCase();

  /// Builds a group from a Firestore document or JSON map. Missing or
  /// wrong-typed fields fall back to empty values instead of throwing.
  factory Group.fromMap(Map<String, dynamic> map, {String? id}) {
    return Group(
      id: parseOptionalString(id) ?? parseString(map['id']),
      name: parseString(map['name'], fallback: 'Untitled group'),
      inviteCode: normalizeInviteCode(map['inviteCode']),
      ownerId: parseString(map['ownerId']),
      memberIds: List.unmodifiable(parseStringList(map['memberIds'])),
      hiddenByUserIds: List.unmodifiable(
        parseStringList(map['hiddenByUserIds']),
      ),
      tripIds: List.unmodifiable(parseStringList(map['tripIds'])),
      createdAt: parseOptionalDateTime(map['createdAt']),
      emoji: parseOptionalString(map['emoji']),
      colorIndex: _parseColorIndex(map['colorIndex']),
    );
  }

  static int? _parseColorIndex(dynamic value) {
    final index = switch (value) {
      int() => value,
      double() when value == value.roundToDouble() => value.toInt(),
      String() => int.tryParse(value.trim()),
      _ => null,
    };
    return index != null && index >= 0 && index < colorCount ? index : null;
  }

  factory Group.fromJson(Map<String, dynamic> json) => Group.fromMap(json);

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'inviteCode': inviteCode,
      'ownerId': ownerId,
      'memberIds': memberIds,
      'hiddenByUserIds': hiddenByUserIds,
      'tripIds': tripIds,
      'createdAt': createdAt != null ? formatDateTimeUtc(createdAt!) : null,
      // Left out when unset, so groups without a look stay valid for
      // readers that do not know these fields.
      if (emoji != null) 'emoji': emoji,
      if (colorIndex != null) 'colorIndex': colorIndex,
    };
  }

  Map<String, dynamic> toJson() => toMap();

  Group copyWith({
    String? id,
    String? name,
    String? inviteCode,
    String? ownerId,
    List<String>? memberIds,
    List<String>? hiddenByUserIds,
    List<String>? tripIds,
    DateTime? createdAt,
    bool clearCreatedAt = false,
    String? emoji,
    bool clearEmoji = false,
    int? colorIndex,
    bool clearColorIndex = false,
  }) {
    return Group(
      id: id ?? this.id,
      name: name ?? this.name,
      inviteCode: inviteCode ?? this.inviteCode,
      ownerId: ownerId ?? this.ownerId,
      memberIds: memberIds == null
          ? this.memberIds
          : List.unmodifiable(memberIds),
      hiddenByUserIds: hiddenByUserIds == null
          ? this.hiddenByUserIds
          : List.unmodifiable(hiddenByUserIds),
      tripIds: tripIds == null ? this.tripIds : List.unmodifiable(tripIds),
      createdAt: clearCreatedAt ? null : (createdAt ?? this.createdAt),
      emoji: clearEmoji ? null : (emoji ?? this.emoji),
      colorIndex: clearColorIndex ? null : (colorIndex ?? this.colorIndex),
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is Group &&
            id == other.id &&
            name == other.name &&
            inviteCode == other.inviteCode &&
            ownerId == other.ownerId &&
            listEquals(memberIds, other.memberIds) &&
            listEquals(hiddenByUserIds, other.hiddenByUserIds) &&
            listEquals(tripIds, other.tripIds) &&
            createdAt == other.createdAt &&
            emoji == other.emoji &&
            colorIndex == other.colorIndex;
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    inviteCode,
    ownerId,
    Object.hashAll(memberIds),
    Object.hashAll(hiddenByUserIds),
    Object.hashAll(tripIds),
    createdAt,
    emoji,
    colorIndex,
  );
}
