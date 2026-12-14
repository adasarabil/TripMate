import 'dart:async';

import '../data/demo_seed_data.dart';
import '../models/app_user.dart';
import '../models/user_preferences.dart';
import 'service_exception.dart';
import 'user_service.dart';

/// [UserService] backed by an in-memory map of [AppUser] records.
class InMemoryUserService implements UserService {
  InMemoryUserService({Iterable<AppUser> initialUsers = const []}) {
    for (final user in initialUsers) {
      final normalizedId = user.id.trim();
      if (normalizedId.isNotEmpty) {
        _users[normalizedId] = user.copyWith(id: normalizedId);
      }
    }
  }

  /// Creates an [InMemoryUserService] preloaded with [DemoSeedData.demoUsers].
  factory InMemoryUserService.seeded() => InMemoryUserService(
    initialUsers: [
      for (final raw in DemoSeedData.demoUsers) AppUser.fromJson(raw),
    ],
  );

  final Map<String, AppUser> _users = {};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  /// Read-only view of currently stored users.
  Map<String, AppUser> get users => Map.unmodifiable(_users);

  /// Inserts or updates [user] and notifies active watchers.
  void seedUser(AppUser user) {
    final normalizedId = user.id.trim();
    if (normalizedId.isEmpty) return;
    _users[normalizedId] = user.copyWith(id: normalizedId);
    _notifyChange();
  }

  /// Removes the user with [uid] if present and notifies active watchers.
  void removeUser(String uid) {
    if (_users.remove(uid.trim()) != null) {
      _notifyChange();
    }
  }

  /// Closes internal change streams.
  Future<void> dispose() => _changes.close();

  void _notifyChange() {
    if (!_changes.isClosed) _changes.add(null);
  }

  /// Hook overridden by test fakes to inject read errors.
  void beforeRead() {}

  /// Hook overridden by test fakes to inject write errors.
  void beforeWrite() {}

  @override
  Future<AppUser?> getUser(String uid) async {
    final normalizedUid = uid.trim();
    if (normalizedUid.isEmpty) return null;
    beforeRead();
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
      try {
        beforeRead();
        controller.add(_users[normalizedUid]);
      } catch (error, stackTrace) {
        controller.addError(error, stackTrace);
      }
    }

    controller = StreamController<AppUser?>(
      onListen: () {
        emitCurrent();
        subscription = _changes.stream.listen(
          (_) => emitCurrent(),
          onDone: () {
            if (!controller.isClosed) controller.close();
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
    beforeRead();
    return [
      for (final id in uniqueIds)
        if (_users.containsKey(id)) _users[id]!,
    ];
  }

  @override
  Future<AppUser?> findByUsername(String username) async {
    final normalized = normalizeUsernameLookup(username);
    if (normalized.isEmpty) return null;
    beforeRead();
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
    beforeWrite();
    final existing = _users[normalizedId];
    _users[normalizedId] = user.copyWith(
      id: normalizedId,
      createdAt: user.createdAt ?? existing?.createdAt,
    );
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
    beforeWrite();
    final existing = _users[normalizedUid];
    if (existing == null) {
      throw const DataServiceException(
        'The requested record could not be found.',
        code: 'not-found',
      );
    }
    _users[normalizedUid] = existing.copyWith(
      defaultCurrencyCode: UserPreferences.parseCurrencyCode(code),
    );
    _notifyChange();
  }
}
