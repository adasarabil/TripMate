import '../models/group.dart';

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
