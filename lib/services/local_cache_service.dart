import 'package:cloud_firestore/cloud_firestore.dart';

import 'response_cache.dart';

/// Removes the data cached for a user when their session ends, so the next
/// user of the device cannot see it.
abstract interface class LocalCacheService {
  /// Deletes all cached records. Must only run after sign-out.
  Future<void> clear();
}

/// [LocalCacheService] for Firestore's offline database and the saved REST
/// answers.
class DeviceCacheService implements LocalCacheService {
  DeviceCacheService({
    this._firestore,
    this._responses = const ResponseCache(),
  });

  final FirebaseFirestore? _firestore;
  final ResponseCache _responses;

  @override
  Future<void> clear() async {
    await _responses.clear();
    final db = _firestore ?? FirebaseFirestore.instance;
    // Firestore only clears its cache while it is stopped. The next call
    // after this starts it again with the same settings.
    await db.terminate();
    await db.clearPersistence();
  }
}
