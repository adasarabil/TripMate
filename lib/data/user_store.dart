import 'package:flutter/foundation.dart';

import '../models/app_user.dart';
import '../services/service_exception.dart';
import '../services/user_service.dart';

/// Cache of user profiles, so screens can show names for member IDs.
///
/// Profiles are fetched on demand with [ensureLoaded]; IDs that are already
/// cached or have no profile are not fetched again.
class UserStore extends ChangeNotifier {
  UserStore(this._service);

  final UserService _service;

  final Map<String, AppUser> _usersById = {};
  final Set<String> _missingIds = {};
  int _pendingLoads = 0;
  String? _errorMessage;

  bool get isLoading => _pendingLoads > 0;
  String? get errorMessage => _errorMessage;

  AppUser? byId(String uid) => _usersById[uid];

  /// First name of [uid], or [fallback] when the profile is unknown (for
  /// example a member whose account was deleted).
  String firstNameOf(String uid, {String fallback = 'Former member'}) =>
      _usersById[uid]?.firstName ?? fallback;

  /// Fetches the profiles of [uids] that are not cached yet.
  Future<void> ensureLoaded(Iterable<String> uids) async {
    final missing = {
      for (final uid in uids)
        if (uid.trim().isNotEmpty &&
            !_usersById.containsKey(uid) &&
            !_missingIds.contains(uid))
          uid,
    };
    if (missing.isEmpty) return;

    _pendingLoads++;
    _errorMessage = null;
    notifyListeners();
    try {
      final users = await _service.getUsersByIds(missing.toList());
      for (final user in users) {
        _usersById[user.id] = user;
      }
      _missingIds.addAll(missing.difference(_usersById.keys.toSet()));
    } catch (error) {
      _errorMessage = mapFirestoreException(
        error,
        fallback: 'Could not load user profiles.',
      ).message;
    } finally {
      _pendingLoads--;
      notifyListeners();
    }
  }

  /// Looks up a user by username and caches the result.
  Future<AppUser?> findByUsername(String username) async {
    final user = await _service.findByUsername(username);
    if (user != null) putUser(user);
    return user;
  }

  /// Adds or replaces one profile, for example the signed-in user.
  void putUser(AppUser user) {
    _usersById[user.id] = user;
    _missingIds.remove(user.id);
    notifyListeners();
  }

  /// Forgets all cached profiles, for example after logging out.
  void clear() {
    _usersById.clear();
    _missingIds.clear();
    _errorMessage = null;
    notifyListeners();
  }
}
