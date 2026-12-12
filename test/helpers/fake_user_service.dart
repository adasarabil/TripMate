import 'dart:async';

import 'package:tripmate/data/demo_seed_data.dart';
import 'package:tripmate/models/app_user.dart';
import 'package:tripmate/models/user_preferences.dart';
import 'package:tripmate/services/service_exception.dart';
import 'package:tripmate/services/user_service.dart';

/// In-memory [UserService] for unit, store, and widget tests.
class FakeUserService implements UserService {
  FakeUserService({Iterable<AppUser> initialUsers = const []}) {
    for (final user in initialUsers) {
      if (user.id.trim().isNotEmpty) {
        _users[user.id.trim()] = user;
      }
    }
  }

  /// Creates a [FakeUserService] preloaded with [DemoSeedData.demoUsers].
  factory FakeUserService.seeded() => FakeUserService(
    initialUsers: [
      for (final raw in DemoSeedData.demoUsers) AppUser.fromJson(raw),
    ],
  );

  final Map<String, AppUser> _users = {};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  /// Optional error thrown by read operations (`getUser`, `watchUser`,
  /// `getUsersByIds`, `findByUsername`).
  Object? readError;

  /// Optional error thrown by write operations (`upsertUser`,
  /// `updateDefaultCurrency`).
  Object? writeError;

  /// Optional fallback error thrown by any read or write operation when a more
  /// specific error is not set.
  Object? error;

  /// Read-only view of the currently stored users.
  Map<String, AppUser> get users => Map.unmodifiable(_users);

  /// Inserts or replaces a user in memory and notifies watchers.
  void seedUser(AppUser user) {
    final normalizedId = user.id.trim();
    if (normalizedId.isEmpty) return;
    _users[normalizedId] = user.copyWith(id: normalizedId);
    _notifyChange();
  }

  /// Removes a user from memory and notifies watchers.
  void removeUser(String uid) {
    if (_users.remove(uid.trim()) != null) {
      _notifyChange();
    }
  }

  /// Closes internal change streams.
  Future<void> dispose() => _changes.close();

  Object? get _activeReadError => readError ?? error;
  Object? get _activeWriteError => writeError ?? error;

  void _notifyChange() {
    if (!_changes.isClosed) {
      _changes.add(null);
    }
  }

  @override
  Future<AppUser?> getUser(String uid) async {
    final normalizedUid = uid.trim();
    if (normalizedUid.isEmpty) return null;
    final failure = _activeReadError;
    if (failure != null) throw failure;
    return _users[normalizedUid];
  }

  @override
  Stream<AppUser?> watchUser(String uid) {
    final normalizedUid = uid.trim();
    if (normalizedUid.isEmpty) return Stream<AppUser?>.value(null);

    late final StreamController<AppUser?> controller;
    StreamSubscription<void>? subscription;

    void emitCurrent() {
      if (controller.isClosed) return;
      final failure = _activeReadError;
      if (failure != null) {
        controller.addError(failure);
      } else {
        controller.add(_users[normalizedUid]);
      }
    }

    controller = StreamController<AppUser?>(
      onListen: () {
        emitCurrent();
        subscription = _changes.stream.listen(
          (_) => emitCurrent(),
          onDone: () {
            if (!controller.isClosed) {
              controller.close();
            }
          },
        );
      },
      onCancel: () async {
        await subscription?.cancel();
        subscription = null;
      },
    );

    return controller.stream;
  }

  @override
  Future<List<AppUser>> getUsersByIds(List<String> uids) async {
    final uniqueIds = <String>[];
    final seen = <String>{};
    for (final rawId in uids) {
      final trimmed = rawId.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) {
        uniqueIds.add(trimmed);
      }
    }
    if (uniqueIds.isEmpty) return const [];

    final failure = _activeReadError;
    if (failure != null) throw failure;

    return [
      for (final id in uniqueIds)
        if (_users.containsKey(id)) _users[id]!,
    ];
  }

  @override
  Future<AppUser?> findByUsername(String username) async {
    final normalized = normalizeUsernameLookup(username);
    if (normalized.isEmpty) return null;
    final failure = _activeReadError;
    if (failure != null) throw failure;

    for (final user in _users.values) {
      if (user.usernameLower == normalized) return user;
    }
    return null;
  }

  @override
  Future<void> upsertUser(AppUser user) async {
    final normalizedId = user.id.trim();
    if (normalizedId.isEmpty) {
      throw const DataServiceException(
        'User ID cannot be empty.',
        code: 'invalid-argument',
      );
    }
    final failure = _activeWriteError;
    if (failure != null) throw failure;

    final existing = _users[normalizedId];
    final nextUser = user.copyWith(
      id: normalizedId,
      createdAt: user.createdAt ?? existing?.createdAt,
    );
    _users[normalizedId] = nextUser;
    _notifyChange();
  }

  @override
  Future<void> updateDefaultCurrency(String uid, String code) async {
    final normalizedUid = uid.trim();
    if (normalizedUid.isEmpty) {
      throw const DataServiceException(
        'User ID cannot be empty.',
        code: 'invalid-argument',
      );
    }
    final failure = _activeWriteError;
    if (failure != null) throw failure;

    final existing = _users[normalizedUid];
    if (existing == null) {
      throw const DataServiceException(
        'The requested record could not be found.',
        code: 'not-found',
      );
    }
    final normalizedCode = UserPreferences.parseCurrencyCode(code);
    _users[normalizedUid] = existing.copyWith(
      defaultCurrencyCode: normalizedCode,
    );
    _notifyChange();
  }
}
