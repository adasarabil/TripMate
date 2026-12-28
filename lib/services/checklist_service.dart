import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

import '../models/checklist_item.dart';
import 'firestore_offline.dart';
import 'in_memory_checklist_service.dart';
import 'service_exception.dart';

/// Reads and writes the shared checklist of a trip.
///
/// Collection: `trips/{tripId}/checklist/{itemId}`. Only members of the trip
/// can read or change it.
///
/// The Firestore implementation and the in-memory version both build on
/// this interface, so `ChecklistStore` does not depend on Firestore directly.
abstract interface class ChecklistService {
  /// Emits all checklist items of one trip whenever they change.
  Stream<List<ChecklistItem>> watchItems(String tripId);

  /// Saves a new item and returns the id of the stored document.
  Future<String> addItem(ChecklistItem item);

  /// Replaces the stored item that has the same [ChecklistItem.id].
  Future<void> updateItem(ChecklistItem item);

  /// Ticks or unticks one item without touching its other fields.
  Future<void> setDone(String tripId, String itemId, bool done);

  Future<void> deleteItem(String tripId, String itemId);
}

ChecklistService? _sharedService;

/// The service the app uses when no other one is provided: Firestore once
/// Firebase is initialized, otherwise an in-memory copy of the sample data.
ChecklistService defaultChecklistService() =>
    _sharedService ??= _firebaseReady()
    ? FirestoreChecklistService()
    : InMemoryChecklistService.seeded();

bool _firebaseReady() {
  try {
    return Firebase.apps.isNotEmpty;
  } catch (_) {
    return false;
  }
}

/// [ChecklistService] backed by Cloud Firestore.
class FirestoreChecklistService implements ChecklistService {
  FirestoreChecklistService({this._firestore});

  final FirebaseFirestore? _firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _items(String tripId) =>
      _db.collection('trips').doc(tripId).collection('checklist');

  @override
  Stream<List<ChecklistItem>> watchItems(String tripId) => _items(tripId)
      .snapshots()
      .map(
        (snapshot) => [
          for (final doc in snapshot.docs)
            ChecklistItem.fromMap(doc.data(), id: doc.id),
        ],
      )
      .handleError(
        (Object error) => throw mapFirestoreException(
          error,
          fallback: 'Could not load the checklist.',
        ),
      );

  @override
  Future<String> addItem(ChecklistItem item) =>
      _guard('Could not save the item.', () async {
        final ref = _items(item.tripId).doc();
        await sendOrQueue(ref.set(item.copyWith(id: ref.id).toMap()));
        return ref.id;
      });

  @override
  Future<void> updateItem(ChecklistItem item) => _guard(
    'Could not update the item.',
    () => sendOrQueue(_items(item.tripId).doc(item.id).set(item.toMap())),
  );

  @override
  Future<void> setDone(String tripId, String itemId, bool done) => _guard(
    'Could not update the item.',
    () => sendOrQueue(_items(tripId).doc(itemId).update({'done': done})),
  );

  @override
  Future<void> deleteItem(String tripId, String itemId) => _guard(
    'Could not remove the item.',
    () => sendOrQueue(_items(tripId).doc(itemId).delete()),
  );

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
}
