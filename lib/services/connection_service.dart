import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

/// Tells the app whether it can reach the server right now.
///
/// Firestore keeps working without a connection: reads come from the local
/// cache and writes wait in a queue. This service only reports that state so
/// the UI can show it.
abstract interface class ConnectionService {
  /// Emits `true` while snapshots come from the server and `false` while
  /// they only come from the local cache.
  Stream<bool> watchOnline(String uid);

  /// Completes when every queued local write has reached the server.
  Future<void> waitForPendingWrites();
}

/// [ConnectionService] that reads snapshot metadata from Firestore.
///
/// It listens to the signed-in user's own profile document with
/// `includeMetadataChanges`, so a snapshot arrives whenever the source
/// switches between the cache and the server.
class FirestoreConnectionService implements ConnectionService {
  FirestoreConnectionService({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  @override
  Stream<bool> watchOnline(String uid) {
    return _db
        .collection('users')
        .doc(uid)
        .snapshots(includeMetadataChanges: true)
        .map((snapshot) => !snapshot.metadata.isFromCache)
        .distinct();
  }

  @override
  Future<void> waitForPendingWrites() => _db.waitForPendingWrites();
}

/// [ConnectionService] without a server: it is online unless told otherwise.
class InMemoryConnectionService implements ConnectionService {
  final StreamController<bool> _changes = StreamController<bool>.broadcast();
  bool _online = true;
  Completer<void>? _pendingWrites;

  bool get isOnline => _online;

  /// Switches the fake connection on or off.
  void setOnline(bool online) {
    if (online == _online) return;
    _online = online;
    _changes.add(online);
  }

  /// Makes [waitForPendingWrites] wait until [finishPendingWrites] is called.
  void holdPendingWrites() {
    _pendingWrites ??= Completer<void>();
  }

  void finishPendingWrites() {
    _pendingWrites?.complete();
    _pendingWrites = null;
  }

  @override
  Stream<bool> watchOnline(String uid) async* {
    yield _online;
    yield* _changes.stream;
  }

  @override
  Future<void> waitForPendingWrites() =>
      _pendingWrites?.future ?? Future<void>.value();
}
