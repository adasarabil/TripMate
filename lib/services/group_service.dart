import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/group.dart';
import '../models/model_parsers.dart';

/// Reads and writes travel groups and their invite codes.
///
/// Data lives in two collections:
/// - `groups/{groupId}`: the [Group] document, including `tripIds`.
/// - `invite_codes/{code}`: `{groupId, ownerId}`, so a user who is not a
///   member yet can resolve a code with a single document read.
///
/// Invite codes passed in must already be normalized with
/// [Group.normalizeInviteCode]. Membership changes also update the
/// `memberIds` of every trip listed in the group's `tripIds`, so trip access
/// follows group membership.
abstract interface class GroupService {
  /// Groups whose `memberIds` contain [userId], updated live.
  ///
  /// Groups the user has left (listed in `hiddenByUserIds`) are included;
  /// the caller decides whether to show them.
  Stream<List<Group>> watchGroupsForUser(String userId);

  /// One group, or null if it does not exist.
  Future<Group?> getGroup(String groupId);

  /// The group ID behind [normalizedCode], or null for an unknown code.
  Future<String?> resolveGroupIdByInviteCode(String normalizedCode);

  /// Creates a group owned by [ownerId] with a new unique invite code and
  /// returns its ID. The group and its invite code are written together.
  Future<String> createGroup({required String name, required String ownerId});

  /// Adds [userId] to the group behind [normalizedCode] and makes it visible
  /// to them again if they had left. Returns the updated group, or null for
  /// an unknown code.
  Future<Group?> joinGroupWithCode(String normalizedCode, String userId);

  /// Adds [userId] to the group's members.
  Future<void> addMember(String groupId, String userId);

  /// Removes [userId] from the group's members.
  Future<void> removeMember(String groupId, String userId);

  /// Hides the group for [userId] by adding them to `hiddenByUserIds`.
  /// They stay in `memberIds`, so old trips and expenses still resolve.
  Future<void> leaveGroup(String groupId, String userId);

  /// Deletes the group and its invite code.
  Future<void> deleteGroup(String groupId);
}

/// [GroupService] backed by Cloud Firestore.
///
/// A user who is not a member yet cannot read a group, so joining first adds
/// the user to the group and only then reads it to update its trips.
class FirestoreGroupService implements GroupService {
  FirestoreGroupService({this._firestore});

  final FirebaseFirestore? _firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  static final _random = Random.secure();
  static const _codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static const _maxCodeAttempts = 10;

  CollectionReference<Map<String, dynamic>> get _groups =>
      _db.collection('groups');

  CollectionReference<Map<String, dynamic>> get _inviteCodes =>
      _db.collection('invite_codes');

  CollectionReference<Map<String, dynamic>> get _trips =>
      _db.collection('trips');

  @override
  Stream<List<Group>> watchGroupsForUser(String userId) => _groups
      .where('memberIds', arrayContains: userId)
      .snapshots()
      .map(
        (snapshot) => [
          for (final doc in snapshot.docs)
            Group.fromMap(doc.data(), id: doc.id),
        ],
      );

  @override
  Future<Group?> getGroup(String groupId) async {
    final doc = await _groups.doc(groupId).get();
    final data = doc.data();
    return data == null ? null : Group.fromMap(data, id: doc.id);
  }

  @override
  Future<String?> resolveGroupIdByInviteCode(String normalizedCode) async {
    if (normalizedCode.isEmpty) return null;
    final doc = await _inviteCodes.doc(normalizedCode).get();
    return parseOptionalString(doc.data()?['groupId']);
  }

  @override
  Future<String> createGroup({
    required String name,
    required String ownerId,
  }) async {
    final code = await _newUniqueInviteCode();
    final ref = _groups.doc();
    final group = Group(
      id: ref.id,
      name: name,
      inviteCode: code,
      ownerId: ownerId,
      memberIds: [ownerId],
      createdAt: DateTime.now(),
    );

    final batch = _db.batch()
      ..set(ref, group.toMap())
      ..set(_inviteCodes.doc(code), {'groupId': ref.id, 'ownerId': ownerId});
    await batch.commit();
    return ref.id;
  }

  @override
  Future<Group?> joinGroupWithCode(String normalizedCode, String userId) async {
    final groupId = await resolveGroupIdByInviteCode(normalizedCode);
    if (groupId == null) return null;

    final ref = _groups.doc(groupId);
    try {
      await ref.update({
        'memberIds': FieldValue.arrayUnion([userId]),
        'hiddenByUserIds': FieldValue.arrayRemove([userId]),
      });
    } on FirebaseException catch (e) {
      // The code still exists but its group was deleted.
      if (e.code == 'not-found') return null;
      rethrow;
    }

    final group = await getGroup(groupId);
    if (group == null) return null;
    await _syncTripMembers(group.tripIds, userId, add: true);
    return group;
  }

  @override
  Future<void> addMember(String groupId, String userId) =>
      _changeMember(groupId, userId, add: true);

  @override
  Future<void> removeMember(String groupId, String userId) =>
      _changeMember(groupId, userId, add: false);

  @override
  Future<void> leaveGroup(String groupId, String userId) =>
      _groups.doc(groupId).update({
        'hiddenByUserIds': FieldValue.arrayUnion([userId]),
      });

  @override
  Future<void> deleteGroup(String groupId) async {
    final group = await getGroup(groupId);
    if (group == null) return;

    final batch = _db.batch()..delete(_groups.doc(groupId));
    if (group.inviteCode.isNotEmpty) {
      batch.delete(_inviteCodes.doc(group.inviteCode));
    }
    await batch.commit();
  }

  /// Updates the group and all of its trips in one batch.
  Future<void> _changeMember(
    String groupId,
    String userId, {
    required bool add,
  }) async {
    final group = await getGroup(groupId);
    if (group == null) {
      throw StateError('Group $groupId does not exist.');
    }

    final change = _arrayChange(userId, add: add);
    final batch = _db.batch()
      ..update(_groups.doc(groupId), {'memberIds': change});
    for (final tripId in group.tripIds) {
      batch.update(_trips.doc(tripId), {'memberIds': change});
    }
    await batch.commit();
  }

  /// Updates single trip documents by ID; trips are never queried by group.
  Future<void> _syncTripMembers(
    List<String> tripIds,
    String userId, {
    required bool add,
  }) async {
    if (tripIds.isEmpty) return;
    final change = _arrayChange(userId, add: add);
    final batch = _db.batch();
    for (final tripId in tripIds) {
      batch.update(_trips.doc(tripId), {'memberIds': change});
    }
    await batch.commit();
  }

  static FieldValue _arrayChange(String userId, {required bool add}) =>
      add ? FieldValue.arrayUnion([userId]) : FieldValue.arrayRemove([userId]);

  /// A random `TRP-XXXX` code that no `invite_codes` document uses yet.
  Future<String> _newUniqueInviteCode() async {
    for (var attempt = 0; attempt < _maxCodeAttempts; attempt++) {
      final code = 'TRP-${_randomChars(4)}';
      final existing = await _inviteCodes.doc(code).get();
      if (!existing.exists) return code;
    }
    throw StateError('Could not create a unique invite code.');
  }

  static String _randomChars(int length) => String.fromCharCodes([
    for (var i = 0; i < length; i++)
      _codeAlphabet.codeUnitAt(_random.nextInt(_codeAlphabet.length)),
  ]);
}
