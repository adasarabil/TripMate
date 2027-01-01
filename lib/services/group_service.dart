import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/group.dart';
import '../models/group_activity.dart';
import '../models/model_parsers.dart';
import 'firestore_offline.dart';
import 'service_exception.dart';

/// Reads and writes travel groups and their invite codes.
///
/// Data lives in two collections:
/// - `groups/{groupId}`: the [Group] document, including `tripIds`, with an
///   `activity` subcollection for the group's activity feed.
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
  Future<String> createGroup({
    required String name,
    required String ownerId,
    String? emoji,
    int? colorIndex,
  });

  /// Sets the group's name and look. A null [emoji] or [colorIndex] removes
  /// it, so the avatar falls back to the initial and default color.
  Future<void> updateGroupDetails(
    String groupId, {
    required String name,
    String? emoji,
    int? colorIndex,
  });

  /// Makes [newOwnerId], who must already be a member, the owner.
  Future<void> transferOwnership(String groupId, String newOwnerId);

  /// Adds [userId] to the group behind [normalizedCode] and makes it visible
  /// to them again if they had left. Returns the updated group, or null for
  /// an unknown code.
  Future<Group?> joinGroupWithCode(String normalizedCode, String userId);

  /// Adds [userId] to the group's members. A member who left the group
  /// sees it again.
  Future<void> addMember(String groupId, String userId);

  /// Removes [userId] from the group's members.
  Future<void> removeMember(String groupId, String userId);

  /// Hides the group for [userId] by adding them to `hiddenByUserIds`.
  /// They stay in `memberIds`, so old trips and expenses still resolve.
  Future<void> leaveGroup(String groupId, String userId);

  /// Deletes the group, its invite code and its activity feed.
  Future<void> deleteGroup(String groupId);

  /// The newest [limit] activity entries of the group, newest first,
  /// updated live.
  Stream<List<GroupActivity>> watchActivity(String groupId, {int limit = 50});

  /// Adds [activity] to its group's feed. An empty `id` gets a new one.
  Future<void> addActivity(GroupActivity activity);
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

  CollectionReference<Map<String, dynamic>> _activity(String groupId) =>
      _groups.doc(groupId).collection('activity');

  @override
  Stream<List<Group>> watchGroupsForUser(String userId) => _groups
      .where('memberIds', arrayContains: userId)
      .snapshots()
      .map(
        (snapshot) => [
          for (final doc in snapshot.docs)
            Group.fromMap(doc.data(), id: doc.id),
        ],
      )
      .handleError(
        (Object error) => throw mapFirestoreException(
          error,
          fallback: 'Could not load your groups.',
        ),
      );

  @override
  Future<Group?> getGroup(String groupId) =>
      _guard('Could not load the group.', () async {
        final doc = await _groups.doc(groupId).get();
        final data = doc.data();
        return data == null ? null : Group.fromMap(data, id: doc.id);
      });

  @override
  Future<String?> resolveGroupIdByInviteCode(String normalizedCode) async {
    if (normalizedCode.isEmpty) return null;
    return _guard('Could not check the invite code.', () async {
      final doc = await requireServer(
        () => _inviteCodes
            .doc(normalizedCode)
            .get(const GetOptions(source: Source.server)),
      );
      return parseOptionalString(doc.data()?['groupId']);
    });
  }

  @override
  Future<String> createGroup({
    required String name,
    required String ownerId,
    String? emoji,
    int? colorIndex,
  }) => _guard('Could not create the group.', () async {
    final code = await _newUniqueInviteCode();
    final ref = _groups.doc();
    final group = Group(
      id: ref.id,
      name: name,
      inviteCode: code,
      ownerId: ownerId,
      memberIds: [ownerId],
      createdAt: DateTime.now(),
      emoji: emoji,
      colorIndex: colorIndex,
    );

    final batch = _db.batch()
      ..set(ref, group.toMap())
      ..set(_inviteCodes.doc(code), {'groupId': ref.id, 'ownerId': ownerId});
    await sendOrQueue(batch.commit());
    return ref.id;
  });

  @override
  Future<void> updateGroupDetails(
    String groupId, {
    required String name,
    String? emoji,
    int? colorIndex,
  }) => _guard(
    'Could not update the group.',
    () => sendOrQueue(
      _groups.doc(groupId).update({
        'name': name,
        'emoji': emoji ?? FieldValue.delete(),
        'colorIndex': colorIndex ?? FieldValue.delete(),
      }),
    ),
  );

  @override
  Future<void> transferOwnership(String groupId, String newOwnerId) => _guard(
    'Could not change the owner.',
    () => sendOrQueue(
      _groups.doc(groupId).update({'ownerId': newOwnerId}),
    ),
  );

  @override
  Future<Group?> joinGroupWithCode(String normalizedCode, String userId) =>
      _guard('Could not join the group.', () async {
        final groupId = await resolveGroupIdByInviteCode(normalizedCode);
        if (groupId == null) return null;

        final ref = _groups.doc(groupId);
        try {
          await requireServer(
            () => ref.update({
              'memberIds': FieldValue.arrayUnion([userId]),
              'hiddenByUserIds': FieldValue.arrayRemove([userId]),
            }),
          );
        } on FirebaseException catch (e) {
          // The code still exists but its group was deleted.
          if (e.code == 'not-found') return null;
          rethrow;
        }

        final group = await _getGroupFromServer(groupId);
        if (group == null) return null;
        await _syncTripMembers(group.tripIds, userId, add: true);
        return group;
      });

  @override
  Future<void> addMember(String groupId, String userId) => _guard(
    'Could not add the member.',
    () => _changeMember(groupId, userId, add: true),
  );

  @override
  Future<void> removeMember(String groupId, String userId) => _guard(
    'Could not remove the member.',
    () => _changeMember(groupId, userId, add: false),
  );

  @override
  Future<void> leaveGroup(String groupId, String userId) => _guard(
    'Could not leave the group.',
    () => sendOrQueue(
      _groups.doc(groupId).update({
        'hiddenByUserIds': FieldValue.arrayUnion([userId]),
      }),
    ),
  );

  @override
  Future<void> deleteGroup(String groupId) =>
      _guard('Could not delete the group.', () async {
        final group = await _getGroupFromServer(groupId);
        if (group == null) return;

        // Firestore does not delete subcollections with their parent.
        final activity = await requireServer(
          () => _activity(groupId)
              .get(const GetOptions(source: Source.server)),
        );
        final batch = _db.batch();
        for (final doc in activity.docs) {
          batch.delete(doc.reference);
        }
        batch.delete(_groups.doc(groupId));
        if (group.inviteCode.isNotEmpty) {
          batch.delete(_inviteCodes.doc(group.inviteCode));
        }
        await sendOrQueue(batch.commit());
      });

  @override
  Stream<List<GroupActivity>> watchActivity(String groupId, {int limit = 50}) =>
      _activity(groupId)
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .snapshots()
          .map(
            (snapshot) => [
              for (final doc in snapshot.docs)
                ?GroupActivity.tryFromMap(
                  doc.data(),
                  id: doc.id,
                  groupId: groupId,
                ),
            ],
          )
          .handleError(
            (Object error) => throw mapFirestoreException(
              error,
              fallback: 'Could not load the group activity.',
            ),
          );

  @override
  Future<void> addActivity(GroupActivity activity) =>
      _guard('Could not save the group activity.', () async {
        final collection = _activity(activity.groupId);
        final ref = activity.id.isEmpty
            ? collection.doc()
            : collection.doc(activity.id);
        // A Timestamp keeps the feed in order when sorted by Firestore.
        await sendOrQueue(
          ref.set({
            ...activity.copyWith(id: ref.id).toMap(),
            'createdAt': Timestamp.fromDate(activity.createdAt),
          }),
        );
      });

  /// Runs a Firestore call and turns its errors into a
  /// [DataServiceException] with a message the screen can show.
  static Future<T> _guard<T>(
    String fallback,
    Future<T> Function() action,
  ) async {
    try {
      return await action();
    } catch (error) {
      throw mapFirestoreException(error, fallback: fallback);
    }
  }

  /// The group as it is on the server. Changes that also touch its trips,
  /// members or invite code must not start from an outdated cached copy.
  Future<Group?> _getGroupFromServer(String groupId) async {
    final doc = await requireServer(
      () => _groups
          .doc(groupId)
          .get(const GetOptions(source: Source.server)),
    );
    final data = doc.data();
    return data == null ? null : Group.fromMap(data, id: doc.id);
  }

  /// Updates the group and all of its trips in one batch.
  Future<void> _changeMember(
    String groupId,
    String userId, {
    required bool add,
  }) async {
    final group = await _getGroupFromServer(groupId);
    if (group == null) {
      throw const DataServiceException(
        'This group no longer exists.',
        code: 'not-found',
      );
    }

    final change = _arrayChange(userId, add: add);
    final batch = _db.batch()
      ..update(_groups.doc(groupId), {
        'memberIds': change,
        // Someone invited back after leaving sees the group again.
        if (add) 'hiddenByUserIds': FieldValue.arrayRemove([userId]),
      });
    for (final tripId in group.tripIds) {
      batch.update(_trips.doc(tripId), {'memberIds': change});
    }
    await sendOrQueue(batch.commit());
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
    await sendOrQueue(batch.commit());
  }

  static FieldValue _arrayChange(String userId, {required bool add}) =>
      add ? FieldValue.arrayUnion([userId]) : FieldValue.arrayRemove([userId]);

  /// A random `TRP-XXXX` code that no `invite_codes` document uses yet.
  Future<String> _newUniqueInviteCode() async {
    for (var attempt = 0; attempt < _maxCodeAttempts; attempt++) {
      final code = 'TRP-${_randomChars(4)}';
      final existing = await requireServer(
        () => _inviteCodes
            .doc(code)
            .get(const GetOptions(source: Source.server)),
      );
      if (!existing.exists) return code;
    }
    throw const DataServiceException('Could not create a unique invite code.');
  }

  static String _randomChars(int length) => String.fromCharCodes([
    for (var i = 0; i < length; i++)
      _codeAlphabet.codeUnitAt(_random.nextInt(_codeAlphabet.length)),
  ]);
}
