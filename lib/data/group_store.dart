import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/app_user.dart';
import '../models/group.dart' show Group, InviteResult, JoinResult;
import '../services/group_service.dart';
import '../services/in_memory_group_service.dart';
import '../services/in_memory_user_service.dart';
import '../services/service_exception.dart';
import '../services/user_service.dart' show UserService, normalizeUsernameLookup;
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

  /// Creates a group owned by the current user and returns its ID.
  Future<String> createGroup(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(name, 'name', 'must not be empty');
    }
    final id = await _service.createGroup(
      name: trimmed,
      ownerId: _requireUser(),
    );
    await _refresh(id);
    return id;
  }

  /// Hides the group from My Groups without removing the membership.
  Future<void> leaveGroup(String id) async {
    if (!isVisible(id)) return;
    await _service.leaveGroup(id, _requireUser());
    await _refresh(id);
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
    if (group.memberIds.contains(user.id)) return InviteResult.alreadyMember;

    await _service.addMember(groupId, user.id);
    await _refresh(groupId);
    return InviteResult.added;
  }

  /// Removes a member. The owner cannot be removed. Returns whether it did.
  Future<bool> removeMember(String groupId, String userId) async {
    final group = byId(groupId);
    if (group == null ||
        userId == group.ownerId ||
        !group.memberIds.contains(userId)) {
      return false;
    }
    await _service.removeMember(groupId, userId);
    await _refresh(groupId);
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
    super.dispose();
  }
}
