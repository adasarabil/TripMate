import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/demo_seed_data.dart';
import '../models/group.dart';
import '../models/group_activity.dart';
import '../models/model_parsers.dart';
import 'group_service.dart';
import 'service_exception.dart';

/// [GroupService] that keeps groups in memory.
///
/// Used by `GroupStore` when no Firestore service is passed in, and as the
/// base of the fake in tests. Behaves like the Firestore service: invite
/// codes resolve through their own lookup table, leaving only hides a group,
/// and membership changes are mirrored into the `memberIds` of the group's
/// trips ([tripMemberIds]).
class InMemoryGroupService implements GroupService {
  InMemoryGroupService({
    Iterable<Group> groups = const [],
    Map<String, Iterable<String>> tripMemberIds = const {},
    Iterable<GroupActivity> activity = const [],
  }) {
    for (final group in groups) {
      _groups[group.id] = group;
      _inviteCodes[group.inviteCode] = group.id;
    }
    tripMemberIds.forEach((tripId, members) {
      this.tripMemberIds[tripId] = {...members};
    });
    for (final entry in activity) {
      _activity.putIfAbsent(entry.groupId, () => []).add(entry);
    }
  }

  /// Starts with the sample groups and trips from [DemoSeedData].
  InMemoryGroupService.seeded()
    : this(
        groups: DemoSeedData.groups.map(Group.fromMap),
        tripMemberIds: seededTripMemberIds(),
        activity: seededActivity(),
      );

  /// `memberIds` of the sample trips, keyed by trip ID.
  static Map<String, Iterable<String>> seededTripMemberIds() => {
    for (final trip in DemoSeedData.trips)
      parseString(trip['id']): parseStringList(trip['memberIds']),
  };

  /// Feed of the sample groups: the owner created each group and the other
  /// members joined an hour apart.
  static List<GroupActivity> seededActivity() {
    final entries = <GroupActivity>[];
    for (final raw in DemoSeedData.groups) {
      final group = Group.fromMap(raw);
      final start = group.createdAt ?? DateTime.utc(2026, 11, 1);
      entries.add(
        GroupActivity(
          id: '${group.id}-created',
          groupId: group.id,
          type: GroupActivityType.created,
          actorId: group.ownerId,
          detail: group.name,
          createdAt: start,
        ),
      );
      var hour = 1;
      for (final memberId in group.memberIds) {
        if (memberId == group.ownerId) continue;
        entries.add(
          GroupActivity(
            id: '${group.id}-joined-$memberId',
            groupId: group.id,
            type: GroupActivityType.joined,
            actorId: memberId,
            createdAt: start.add(Duration(hours: hour++)),
          ),
        );
      }
    }
    return entries;
  }

  final Map<String, Group> _groups = {};
  final Map<String, List<GroupActivity>> _activity = {};
  int _nextActivityNumber = 1;
  final Map<String, String> _inviteCodes = {};
  final _changes = StreamController<void>.broadcast();
  int _nextGroupNumber = 1;

  /// `memberIds` of each trip document, keyed by trip ID.
  final Map<String, Set<String>> tripMemberIds = {};

  /// Current groups by ID, for assertions.
  Map<String, Group> get groups => Map.unmodifiable(_groups);

  /// Current invite code lookup table, for assertions.
  Map<String, String> get inviteCodes => Map.unmodifiable(_inviteCodes);

  @override
  Stream<List<Group>> watchGroupsForUser(String userId) {
    late final StreamController<List<Group>> controller;
    StreamSubscription<void>? changes;

    void emit() {
      try {
        beforeRead();
        controller.add(_groupsFor(userId));
      } catch (error) {
        controller.addError(error);
      }
    }

    controller = StreamController<List<Group>>(
      onListen: () {
        emit();
        changes = _changes.stream.listen((_) => emit());
      },
      onCancel: () => changes?.cancel(),
    );
    return controller.stream;
  }

  @override
  Future<Group?> getGroup(String groupId) async {
    beforeRead();
    return _groups[groupId];
  }

  @override
  Future<String?> resolveGroupIdByInviteCode(String normalizedCode) async {
    beforeRead();
    return _inviteCodes[normalizedCode];
  }

  @override
  Future<String> createGroup({
    required String name,
    required String ownerId,
    String? emoji,
    int? colorIndex,
  }) async {
    beforeWrite();
    final id = 'group-${_nextGroupNumber++}';
    final group = Group(
      id: id,
      name: name,
      inviteCode: _newInviteCode(),
      ownerId: ownerId,
      memberIds: List.unmodifiable([ownerId]),
      createdAt: DateTime.now(),
      emoji: emoji,
      colorIndex: colorIndex,
    );
    _groups[id] = group;
    _inviteCodes[group.inviteCode] = id;
    _changed();
    return id;
  }

  @override
  Future<void> updateGroupDetails(
    String groupId, {
    required String name,
    String? emoji,
    int? colorIndex,
  }) async {
    beforeWrite();
    final group = _require(groupId);
    _groups[groupId] = group.copyWith(
      name: name,
      emoji: emoji,
      clearEmoji: emoji == null,
      colorIndex: colorIndex,
      clearColorIndex: colorIndex == null,
    );
    _changed();
  }

  @override
  Future<void> transferOwnership(String groupId, String newOwnerId) async {
    beforeWrite();
    final group = _require(groupId);
    if (!group.memberIds.contains(newOwnerId)) {
      throw const DataServiceException(
        'The new owner must be a member of the group.',
        code: 'failed-precondition',
      );
    }
    _groups[groupId] = group.copyWith(ownerId: newOwnerId);
    _changed();
  }

  @override
  Future<Group?> joinGroupWithCode(String normalizedCode, String userId) async {
    beforeWrite();
    final groupId = _inviteCodes[normalizedCode];
    final group = groupId == null ? null : _groups[groupId];
    if (group == null) return null;

    final joined = group.copyWith(
      memberIds: _withId(group.memberIds, userId),
      hiddenByUserIds: _withoutId(group.hiddenByUserIds, userId),
    );
    _groups[group.id] = joined;
    _syncTrips(joined, userId, add: true);
    _changed();
    return joined;
  }

  @override
  Future<void> addMember(String groupId, String userId) async {
    beforeWrite();
    final group = _require(groupId);
    _groups[groupId] = group.copyWith(
      memberIds: _withId(group.memberIds, userId),
      hiddenByUserIds: _withoutId(group.hiddenByUserIds, userId),
    );
    _syncTrips(group, userId, add: true);
    _changed();
  }

  @override
  Future<void> removeMember(String groupId, String userId) async {
    beforeWrite();
    final group = _require(groupId);
    _groups[groupId] = group.copyWith(
      memberIds: _withoutId(group.memberIds, userId),
    );
    _syncTrips(group, userId, add: false);
    _changed();
  }

  @override
  Future<void> leaveGroup(String groupId, String userId) async {
    beforeWrite();
    final group = _require(groupId);
    _groups[groupId] = group.copyWith(
      hiddenByUserIds: _withId(group.hiddenByUserIds, userId),
    );
    _changed();
  }

  @override
  Future<void> deleteGroup(String groupId) async {
    beforeWrite();
    final group = _groups.remove(groupId);
    if (group == null) return;
    _inviteCodes.remove(group.inviteCode);
    _activity.remove(groupId);
    _changed();
  }

  @override
  Stream<List<GroupActivity>> watchActivity(String groupId, {int limit = 50}) {
    late final StreamController<List<GroupActivity>> controller;
    StreamSubscription<void>? changes;

    void emit() {
      try {
        beforeRead();
        controller.add(activityOf(groupId).take(limit).toList());
      } catch (error) {
        controller.addError(error);
      }
    }

    controller = StreamController<List<GroupActivity>>(
      onListen: () {
        emit();
        changes = _changes.stream.listen((_) => emit());
      },
      onCancel: () => changes?.cancel(),
    );
    return controller.stream;
  }

  @override
  Future<void> addActivity(GroupActivity activity) async {
    beforeActivityWrite();
    final entry = activity.id.isEmpty
        ? activity.copyWith(id: 'activity-${_nextActivityNumber++}')
        : activity;
    _activity.putIfAbsent(entry.groupId, () => []).add(entry);
    _changed();
  }

  /// Activity of [groupId], newest first, for the feed and assertions.
  List<GroupActivity> activityOf(String groupId) {
    final entries = _activity[groupId] ?? const <GroupActivity>[];
    // Later additions win ties, so entries written in the same instant keep
    // their order.
    final order = [for (var i = entries.length - 1; i >= 0; i--) i]
      ..sort((a, b) {
        final byTime = entries[b].createdAt.compareTo(entries[a].createdAt);
        return byTime != 0 ? byTime : b.compareTo(a);
      });
    return List.unmodifiable([for (final i in order) entries[i]]);
  }

  /// Called before every read; tests override it to fail on purpose.
  @protected
  void beforeRead() {}

  /// Called before every write; tests override it to count or fail.
  @protected
  void beforeWrite() {}

  /// Called before an activity entry is added; tests override it to fail
  /// only the feed.
  @protected
  void beforeActivityWrite() {}

  /// Closes the change stream; call from `tearDown` when watching groups.
  Future<void> dispose() => _changes.close();

  List<Group> _groupsFor(String userId) => [
    for (final group in _groups.values)
      if (group.memberIds.contains(userId)) group,
  ];

  Group _require(String groupId) {
    final group = _groups[groupId];
    if (group == null) {
      throw const DataServiceException(
        'This group no longer exists.',
        code: 'not-found',
      );
    }
    return group;
  }

  String _newInviteCode() {
    var number = _inviteCodes.length + 1;
    while (true) {
      final code = 'TRP-T${number.toString().padLeft(3, '0')}';
      if (!_inviteCodes.containsKey(code)) return code;
      number++;
    }
  }

  void _syncTrips(Group group, String userId, {required bool add}) {
    for (final tripId in group.tripIds) {
      final members = tripMemberIds.putIfAbsent(tripId, () => <String>{});
      add ? members.add(userId) : members.remove(userId);
    }
  }

  static List<String> _withId(List<String> ids, String id) =>
      List.unmodifiable(ids.contains(id) ? ids : [...ids, id]);

  static List<String> _withoutId(List<String> ids, String id) =>
      List.unmodifiable(ids.where((each) => each != id));

  void _changed() {
    if (!_changes.isClosed) _changes.add(null);
  }
}
