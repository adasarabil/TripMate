import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/app_user.dart';
import '../models/user_preferences.dart';
import 'firestore_offline.dart';
import 'service_exception.dart';

/// Reads and writes user profiles stored in the `users` collection.
abstract interface class UserService {
  /// Returns the user profile at `users/{uid}`, or null if it does not exist.
  Future<AppUser?> getUser(String uid);

  /// Streams changes to the user profile at `users/{uid}`.
  Stream<AppUser?> watchUser(String uid);

  /// Loads profiles for [uids] in chunks of at most 10 IDs.
  /// Returns an empty list immediately when [uids] contains no non-empty IDs.
  Future<List<AppUser>> getUsersByIds(List<String> uids);

  /// Finds a user by case-insensitive username (`usernameLower`).
  Future<AppUser?> findByUsername(String username);

  /// Creates or updates the profile document at `users/{user.id}`.
  Future<void> upsertUser(AppUser user);

  /// Updates `defaultCurrencyCode` on `users/{uid}`.
  Future<void> updateDefaultCurrency(String uid, String code);
}

/// Normalizes a typed or stored username for `usernameLower` lookups.
String normalizeUsernameLookup(String raw) {
  final trimmed = raw.trim().toLowerCase();
  return trimmed.startsWith('@') ? trimmed.substring(1).trim() : trimmed;
}

/// [UserService] backed by Cloud Firestore.
class FirestoreUserService implements UserService {
  FirestoreUserService({this._firestore});

  static const int _whereInChunkSize = 10;

  final FirebaseFirestore? _firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _users =>
      _db.collection('users');

  @override
  Future<AppUser?> getUser(String uid) async {
    final normalizedUid = uid.trim();
    if (normalizedUid.isEmpty) return null;
    try {
      final snapshot = await _users.doc(normalizedUid).get();
      final data = snapshot.data();
      if (!snapshot.exists || data == null) return null;
      return AppUser.fromMap(data, id: snapshot.id);
    } catch (error) {
      throw mapFirestoreException(
        error,
        fallback: 'Could not load user profile.',
      );
    }
  }

  @override
  Stream<AppUser?> watchUser(String uid) {
    final normalizedUid = uid.trim();
    if (normalizedUid.isEmpty) return Stream<AppUser?>.value(null);
    return _users
        .doc(normalizedUid)
        .snapshots()
        .map((snapshot) {
          final data = snapshot.data();
          if (!snapshot.exists || data == null) return null;
          return AppUser.fromMap(data, id: snapshot.id);
        })
        .transform(
          StreamTransformer<AppUser?, AppUser?>.fromHandlers(
            handleData: (data, sink) => sink.add(data),
            handleError: (error, stackTrace, sink) => sink.addError(
              mapFirestoreException(
                error,
                fallback: 'Could not watch user profile.',
              ),
              stackTrace,
            ),
          ),
        );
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

    try {
      final byId = <String, AppUser>{};
      for (var i = 0; i < uniqueIds.length; i += _whereInChunkSize) {
        final end = i + _whereInChunkSize > uniqueIds.length
            ? uniqueIds.length
            : i + _whereInChunkSize;
        final chunk = uniqueIds.sublist(i, end);
        final snapshot = await _users
            .where(FieldPath.documentId, whereIn: chunk)
            .get();
        for (final doc in snapshot.docs) {
          byId[doc.id] = AppUser.fromMap(doc.data(), id: doc.id);
        }
      }
      return [
        for (final id in uniqueIds)
          if (byId.containsKey(id)) byId[id]!,
      ];
    } catch (error) {
      throw mapFirestoreException(
        error,
        fallback: 'Could not load user profiles.',
      );
    }
  }

  @override
  Future<AppUser?> findByUsername(String username) async {
    final normalized = normalizeUsernameLookup(username);
    if (normalized.isEmpty) return null;
    try {
      final snapshot = await requireServer(
        () => _users
            .where('usernameLower', isEqualTo: normalized)
            .limit(1)
            .get(const GetOptions(source: Source.server)),
      );
      if (snapshot.docs.isEmpty) return null;
      final doc = snapshot.docs.first;
      return AppUser.fromMap(doc.data(), id: doc.id);
    } catch (error) {
      throw mapFirestoreException(
        error,
        fallback: 'Could not search for that username.',
      );
    }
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
    try {
      final payload = user.copyWith(id: normalizedId).toMap();
      if (user.createdAt == null) {
        payload.remove('createdAt');
      }
      await sendOrQueue(
        _users.doc(normalizedId).set(payload, SetOptions(merge: true)),
      );
    } catch (error) {
      throw mapFirestoreException(
        error,
        fallback: 'Could not save user profile.',
      );
    }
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
    final normalizedCode = UserPreferences.parseCurrencyCode(code);
    try {
      await sendOrQueue(
        _users.doc(normalizedUid).update({
          'defaultCurrencyCode': normalizedCode,
        }),
      );
    } catch (error) {
      throw mapFirestoreException(
        error,
        fallback: 'Could not update default currency.',
      );
    }
  }
}
