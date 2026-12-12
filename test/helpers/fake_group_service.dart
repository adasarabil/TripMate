import 'dart:async';

import 'package:tripmate/data/demo_seed_data.dart';
import 'package:tripmate/models/group.dart';
import 'package:tripmate/models/model_parsers.dart';
import 'package:tripmate/services/group_service.dart';
import 'package:tripmate/services/service_exception.dart';

/// In-memory [GroupService] for store and widget tests.
///
/// Behaves like the Firestore service: invite codes resolve through their
/// own lookup table, leaving only hides a group, and membership changes are
/// mirrored into the `memberIds` of the group's trips ([tripMemberIds]).
class FakeGroupService implements GroupService {
  FakeGroupService({
    Iterable<Group> groups = const [],
    Map<String, Iterable<String>> tripMemberIds = const {},
  }) {
    for (final group in groups) {
      _groups[group.id] = group;
      _inviteCodes[group.inviteCode] = group.id;
    }
    tripMemberIds.forEach((tripId, members) {
      this.tripMemberIds[tripId] = {...members};
    });
  }

  /// The sample groups and trips used across the app's demo data.
  factory FakeGroupService.seeded() => FakeGroupService(
    groups: DemoSeedData.groups.map(Group.fromMap),
    tripMemberIds: {
      for (final trip in DemoSeedData.trips)
        parseString(trip['id']): parseStringList(trip['memberIds']),
    },
  );

  final Map<String, Group> _groups = {};
  final Map<String, String> _inviteCodes = {};
  final _changes = StreamController<void>.broadcast();
  int _nextGroupNumber = 1;

  /// `memberIds` of each trip document, keyed by trip ID.
  final Map<String, Set<String>> tripMemberIds = {};

  /// When set, every call throws it (streams emit it as an error).
  Object? error;

  /// Number of write calls that reached the fake.
  int writeCount = 0;

  /// Current groups by ID, for assertions.
  Map<String, Group> get groups => Map.unmodifiable(_groups);

  /// Current invite code lookup table, for assertions.
  Map<String, String> get inviteCodes => Map.unmodifiable(_inviteCodes);

  @override
  Stream<List<Group>> watchGroupsForUser(String userId) {
    late final StreamController<List<Group>> controller;
    StreamSubscription<void>? changes;

    void emit() {
      final failure = error;
      if (failure != null) {
        controller.addError(failure);
      } else {
        controller.add(_groupsFor(userId));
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
    _throwIfFailing();
    return _groups[groupId];
  }

  @override
  Future<String?> resolveGroupIdByInviteCode(String normalizedCode) async {
    _throwIfFailing();
    return _inviteCodes[normalizedCode];
  }

  @override
  Future<String> createGroup({
    required String name,
    required String ownerId,
  }) async {
    _startWrite();
    final id = 'group-${_nextGroupNumber++}';
    final group = Group(
      id: id,
      name: name,
      inviteCode: _newInviteCode(),
      ownerId: ownerId,
      memberIds: List.unmodifiable([ownerId]),
      createdAt: DateTime.now(),
    );
    _groups[id] = group;
    _inviteCodes[group.inviteCode] = id;
    _changed();
    return id;
  }

  @override
  Future<Group?> joinGroupWithCode(String normalizedCode, String userId) async {
    _startWrite();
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
    _startWrite();
    final group = _require(groupId);
    _groups[groupId] = group.copyWith(
      memberIds: _withId(group.memberIds, userId),
    );
    _syncTrips(group, userId, add: true);
    _changed();
  }

  @override
  Future<void> removeMember(String groupId, String userId) async {
    _startWrite();
    final group = _require(groupId);
    _groups[groupId] = group.copyWith(
      memberIds: _withoutId(group.memberIds, userId),
    );
    _syncTrips(group, userId, add: false);
    _changed();
  }

  @override
  Future<void> leaveGroup(String groupId, String userId) async {
    _startWrite();
    final group = _require(groupId);
    _groups[groupId] = group.copyWith(
      hiddenByUserIds: _withId(group.hiddenByUserIds, userId),
    );
    _changed();
  }

  @override
  Future<void> deleteGroup(String groupId) async {
    _startWrite();
    final group = _groups.remove(groupId);
    if (group == null) return;
    _inviteCodes.remove(group.inviteCode);
    _changed();
  }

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

  void _startWrite() {
    writeCount++;
    _throwIfFailing();
  }

  void _throwIfFailing() {
    if (error != null) throw error!;
  }

  void _changed() {
    if (!_changes.isClosed) _changes.add(null);
  }
}
