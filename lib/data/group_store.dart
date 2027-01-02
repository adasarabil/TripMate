import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/app_user.dart';
import '../models/group.dart' show Group, InviteResult, JoinResult;
import '../models/group_activity.dart';
import '../services/group_service.dart';
import '../services/in_memory_group_service.dart';
import '../services/in_memory_user_service.dart';
import '../services/service_exception.dart';
import '../services/user_service.dart'
    show UserService, normalizeUsernameLookup;
import 'user_store.dart';

export '../models/group.dart' show InviteResult, JoinResult;

/// Travel groups of the signed-in user, kept in sync with [GroupService].
///
/// Leaving a group only hides it from [visibleGroups]; the record stays so
/// that [byId] keeps resolving old `Trip.groupId` values and expense
/// payer/share IDs. Joining again with the invite code makes it visible.
///
/// Without a [service] the store uses an in-memory copy of the sample
/// groups and binds itself to [demoUserId], so the app and its tests keep
/// working until the real service and signed-in user are passed in.
class GroupStore extends ChangeNotifier {
  GroupStore({
    GroupService? service,
    UserService? userService,
    UserStore? userStore,
  }) : _service = service ?? InMemoryGroupService.seeded(),
       _userStore = userStore,
       _userService =
           userService ??
           (userStore == null ? InMemoryUserService.seeded() : null) {
    if (service == null) bindUser(demoUserId);
  }

  /// User the in-memory sample data is shown for.
  static const demoUserId = 'ada';

  final GroupService _service;
  final UserService? _userService;
  final UserStore? _userStore;

  StreamSubscription<List<Group>>? _subscription;
  String? _userId;
  List<Group> _groups = const [];
  bool _isLoading = false;
  String? _errorMessage;

  final Map<String, StreamSubscription<List<GroupActivity>>> _activitySubs = {};
  final Map<String, int> _activityWatchers = {};
  final Map<String, List<GroupActivity>> _activity = {};
  final Set<String> _activityLoading = {};
  final Map<String, String> _activityErrors = {};

  /// ID of the user whose groups are listed, or null before [bindUser].
  String? get currentUserId => _userId;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  /// Groups the current user belongs to and has not left.
  List<Group> get visibleGroups => List.unmodifiable(
    _groups.where((group) => !group.hiddenByUserIds.contains(_userId)),
  );

  /// Any group of the current user, including ones they left.
  Group? byId(String id) {
    for (final group in _groups) {
      if (group.id == id) return group;
    }
    return null;
  }

  bool isVisible(String id) => visibleGroups.any((group) => group.id == id);

  /// Whether the current user owns the group with [id].
  bool isOwnerOf(String id) {
    final uid = _userId;
    return uid != null && byId(id)?.ownerId == uid;
  }

  /// Activity feed of [groupId], newest first. Empty until
  /// [watchActivity] has loaded it.
  List<GroupActivity> activityOf(String groupId) =>
      _activity[groupId] ?? const [];

  bool isActivityLoading(String groupId) => _activityLoading.contains(groupId);

  String? activityError(String groupId) => _activityErrors[groupId];

  /// Upper-cases and trims a typed invite code.
  static String normalizeCode(String raw) => raw.trim().toUpperCase();

  /// Lower-cases, trims and drops a leading `@` from a typed username.
  static String normalizeUsername(String raw) => normalizeUsernameLookup(raw);

  /// Starts listening to the groups of [uid]. Calling it again with the
  /// same ID does nothing; null stops listening and clears the list.
  void bindUser(String? uid) {
    if (uid == _userId) return;
    _subscription?.cancel();
    _subscription = null;
    _stopAllActivity();
    _userId = uid;
    _groups = const [];
    _errorMessage = null;
    _isLoading = uid != null;
    notifyListeners();
    if (uid != null) _listen(uid);
  }

  /// Listens again after a load error.
  void retry() {
    final uid = _userId;
    if (uid == null) return;
    _subscription?.cancel();
    _errorMessage = null;
    _isLoading = true;
    notifyListeners();
    _listen(uid);
  }

  /// Stops listening and forgets all groups, for example after logging out.
  void clear() => bindUser(null);

  void _listen(String uid) {
    _subscription = _service
        .watchGroupsForUser(uid)
        .listen(
          (groups) {
            _groups = List.unmodifiable(groups);
            _isLoading = false;
            _errorMessage = null;
            notifyListeners();
            _userStore?.ensureLoaded({
              for (final group in groups) ...group.memberIds,
            });
          },
          onError: (Object error) {
            _isLoading = false;
            _errorMessage = _messageFor(error, 'Could not load your groups.');
            notifyListeners();
          },
        );
  }

  /// Starts listening to the activity feed of [groupId]. Every call must be
  /// matched by [stopWatchingActivity]; the feed stays live while at least
  /// one screen watches it.
  void watchActivity(String groupId) {
    if (_userId == null) return;
    final watchers = _activityWatchers[groupId] ?? 0;
    _activityWatchers[groupId] = watchers + 1;
    if (watchers == 0) _listenActivity(groupId);
  }

  /// Stops one [watchActivity] call. Does not notify listeners, so it is
  /// safe to call from a widget's `dispose`.
  void stopWatchingActivity(String groupId) {
    final watchers = _activityWatchers[groupId];
    if (watchers == null) return;
    if (watchers > 1) {
      _activityWatchers[groupId] = watchers - 1;
      return;
    }
    _activityWatchers.remove(groupId);
    _activitySubs.remove(groupId)?.cancel();
    _activity.remove(groupId);
    _activityLoading.remove(groupId);
    _activityErrors.remove(groupId);
  }

  /// Listens to the feed again after a load error.
  void retryActivity(String groupId) {
    if (!_activityWatchers.containsKey(groupId)) return;
    _listenActivity(groupId);
  }

  void _listenActivity(String groupId) {
    _activitySubs.remove(groupId)?.cancel();
    _activityLoading.add(groupId);
    _activityErrors.remove(groupId);
    _activitySubs[groupId] = _service
        .watchActivity(groupId)
        .listen(
          (entries) {
            _activity[groupId] = List.unmodifiable(entries);
            _activityLoading.remove(groupId);
            _activityErrors.remove(groupId);
            notifyListeners();
            _userStore?.ensureLoaded({
              for (final entry in entries) ...[
                entry.actorId,
                ?entry.targetUserId,
              ],
            });
          },
          onError: (Object error) {
            _activityLoading.remove(groupId);
            _activityErrors[groupId] = _messageFor(
              error,
              'Could not load the group activity.',
            );
            notifyListeners();
          },
        );
  }

  void _stopAllActivity() {
    for (final subscription in _activitySubs.values) {
      subscription.cancel();
    }
    _activitySubs.clear();
    _activityWatchers.clear();
    _activity.clear();
    _activityLoading.clear();
    _activityErrors.clear();
  }

  /// Adds an entry by the current user to the group's feed. The action it
  /// describes has already succeeded, so a failed write is ignored rather
  /// than shown as an error.
  Future<void> _log(
    String groupId,
    GroupActivityType type, {
    String? targetUserId,
    String? detail,
  }) async {
    final uid = _userId;
    if (uid == null) return;
    try {
      await _service.addActivity(
        GroupActivity(
          id: '',
          groupId: groupId,
          type: type,
          actorId: uid,
          targetUserId: targetUserId,
          detail: detail,
          createdAt: DateTime.now(),
        ),
      );
    } catch (_) {
      // Missing feed entries are acceptable; the group itself is correct.
    }
  }

  /// Creates a group owned by the current user and returns its ID.
  Future<String> createGroup(
    String name, {
    String? emoji,
    int? colorIndex,
  }) async {
    final trimmed = _requireName(name);
    _checkColorIndex(colorIndex);
    final id = await _service.createGroup(
      name: trimmed,
      ownerId: _requireUser(),
      emoji: _cleanEmoji(emoji),
      colorIndex: colorIndex,
    );
    await _refresh(id);
    unawaited(_log(id, GroupActivityType.created, detail: trimmed));
    return id;
  }

  /// Renames the group and sets its emoji and color. Only the owner can.
  /// Returns whether anything changed.
  Future<bool> updateGroupDetails(
    String groupId, {
    required String name,
    String? emoji,
    int? colorIndex,
  }) async {
    final trimmed = _requireName(name);
    _checkColorIndex(colorIndex);
    final uid = _requireUser();
    final group = byId(groupId);
    if (group == null || group.ownerId != uid) return false;

    final cleanEmoji = _cleanEmoji(emoji);
    if (group.name == trimmed &&
        group.emoji == cleanEmoji &&
        group.colorIndex == colorIndex) {
      return false;
    }
    await _service.updateGroupDetails(
      groupId,
      name: trimmed,
      emoji: cleanEmoji,
      colorIndex: colorIndex,
    );
    await _refresh(groupId);
    if (group.name != trimmed) {
      unawaited(_log(groupId, GroupActivityType.renamed, detail: trimmed));
    }
    return true;
  }

  /// Makes [newOwnerId] the owner. Only the owner can, and only for a member
  /// who has not left the group. Returns whether it did.
  Future<bool> transferOwnership(String groupId, String newOwnerId) async {
    final uid = _requireUser();
    final group = byId(groupId);
    if (group == null ||
        group.ownerId != uid ||
        newOwnerId == uid ||
        !group.isVisibleTo(newOwnerId)) {
      return false;
    }
    await _service.transferOwnership(groupId, newOwnerId);
    await _refresh(groupId);
    unawaited(
      _log(groupId, GroupActivityType.ownerChanged, targetUserId: newOwnerId),
    );
    return true;
  }

  /// Deletes the group with its invite code and feed. Only the owner can.
  /// The caller makes sure the group has no trips left. Returns whether it
  /// did.
  Future<bool> deleteGroup(String groupId) async {
    final uid = _requireUser();
    final group = byId(groupId);
    if (group == null || group.ownerId != uid) return false;
    await _service.deleteGroup(groupId);
    _activitySubs.remove(groupId)?.cancel();
    _activity.remove(groupId);
    _activityLoading.remove(groupId);
    _activityErrors.remove(groupId);
    _groups = List.unmodifiable(_groups.where((g) => g.id != groupId));
    notifyListeners();
    return true;
  }

  /// Hides the group from My Groups without removing the membership.
  /// The owner cannot leave: nobody could edit, hand over or delete the
  /// group afterwards, so they have to hand it over or delete it first.
  Future<void> leaveGroup(String id) async {
    if (!isVisible(id)) return;
    final uid = _requireUser();
    if (isOwnerOf(id)) {
      throw const DataServiceException(
        'Make another member the owner or delete the group before leaving.',
        code: 'failed-precondition',
      );
    }
    await _service.leaveGroup(id, uid);
    await _refresh(id);
    unawaited(_log(id, GroupActivityType.left));
  }

  /// Joins the group with [rawCode]. Returns the result and the group ID.
  Future<(JoinResult, String?)> joinWithCode(String rawCode) async {
    final uid = _requireUser();
    final code = normalizeCode(rawCode);
    final groupId = await _service.resolveGroupIdByInviteCode(code);
    if (groupId == null) return (JoinResult.notFound, null);
    if (isVisible(groupId)) return (JoinResult.alreadyMember, groupId);

    final group = await _service.joinGroupWithCode(code, uid);
    if (group == null) return (JoinResult.notFound, null);
    _put(group);
    unawaited(_log(group.id, GroupActivityType.joined));
    return (JoinResult.joined, group.id);
  }

  /// Adds the user with [rawUsername] to the group and its trips.
  Future<InviteResult> inviteByUsername(
    String groupId,
    String rawUsername,
  ) async {
    final group = byId(groupId);
    if (group == null) return InviteResult.unknownGroup;
    final username = normalizeUsername(rawUsername);
    if (username.isEmpty) return InviteResult.empty;

    final user = await _findUser(username);
    if (user == null) return InviteResult.unknownUser;
    // Someone who left is still in memberIds; inviting them brings the
    // group back for them.
    if (group.isVisibleTo(user.id)) return InviteResult.alreadyMember;

    await _service.addMember(groupId, user.id);
    await _refresh(groupId);
    unawaited(
      _log(groupId, GroupActivityType.memberAdded, targetUserId: user.id),
    );
    return InviteResult.added;
  }

  /// Removes a member. Only the owner can, and the owner cannot be
  /// removed. Returns whether it did.
  Future<bool> removeMember(String groupId, String userId) async {
    final group = byId(groupId);
    if (group == null ||
        !isOwnerOf(groupId) ||
        userId == group.ownerId ||
        !group.memberIds.contains(userId)) {
      return false;
    }
    await _service.removeMember(groupId, userId);
    await _refresh(groupId);
    unawaited(
      _log(groupId, GroupActivityType.memberRemoved, targetUserId: userId),
    );
    return true;
  }

  Future<AppUser?> _findUser(String username) async {
    final users = _userStore;
    if (users != null) return users.findByUsername(username);
    return _userService?.findByUsername(username);
  }

  /// Puts the latest copy of a written group in the list right away, so the
  /// screen does not wait for the next snapshot.
  Future<void> _refresh(String groupId) async {
    final group = await _service.getGroup(groupId);
    if (group != null) _put(group);
  }

  void _put(Group group) {
    if (_userId == null || !group.memberIds.contains(_userId)) {
      _groups = List.unmodifiable(_groups.where((g) => g.id != group.id));
    } else {
      final index = _groups.indexWhere((g) => g.id == group.id);
      _groups = List.unmodifiable(
        index == -1
            ? [..._groups, group]
            : [
                for (final g in _groups)
                  if (g.id == group.id) group else g,
              ],
      );
    }
    notifyListeners();
  }

  static String _requireName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(name, 'name', 'must not be empty');
    }
    if (!Group.nameFits(trimmed)) {
      throw ArgumentError.value(
        name,
        'name',
        'must be at most ${Group.maxNameLength} characters',
      );
    }
    return trimmed;
  }

  static void _checkColorIndex(int? colorIndex) {
    if (colorIndex != null &&
        (colorIndex < 0 || colorIndex >= Group.colorCount)) {
      throw RangeError.range(colorIndex, 0, Group.colorCount - 1, 'colorIndex');
    }
  }

  static String? _cleanEmoji(String? emoji) {
    final trimmed = emoji?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  String _requireUser() {
    final uid = _userId;
    if (uid == null) {
      throw const DataServiceException(
        'Please sign in to continue.',
        code: 'unauthenticated',
      );
    }
    return uid;
  }

  static String _messageFor(Object error, String fallback) =>
      mapFirestoreException(error, fallback: fallback).message;

  @override
  void dispose() {
    _subscription?.cancel();
    _stopAllActivity();
    super.dispose();
  }
}
