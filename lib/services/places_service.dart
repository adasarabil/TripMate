import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/activity.dart';
import '../models/nearby_place.dart';
import '../models/place_log.dart';
import 'service_exception.dart';

/// Reads and writes Discover data: itinerary activities, place logs and the
/// nearby places catalog.
///
/// Collections:
/// - `activities/{activityId}`: filtered by `tripId` and `stopId`.
/// - `place_logs/{logId}`: filtered by `tripId` and `stopId`.
/// - `nearby_places/{placeId}`: shared catalog, filtered by `cityKey`.
///
/// The Firestore implementation and the in-memory test fake both build on
/// this interface, so `PlacesStore` does not depend on Firestore directly.
abstract interface class PlacesService {
  /// Emits the activities of one trip stop whenever they change.
  Stream<List<Activity>> watchActivities(String tripId, String stopId);

  /// Saves a new activity and returns the id of the stored document.
  Future<String> addActivity(Activity activity);

  Future<void> deleteActivity(String activityId);

  /// Emits the place logs of one trip stop whenever they change.
  Stream<List<PlaceLog>> watchLogs(String tripId, String stopId);

  /// Saves a new place log and returns the id of the stored document.
  Future<String> addLog(PlaceLog log);

  /// Replaces the stored log that has the same [PlaceLog.id].
  Future<void> updateLog(PlaceLog log);

  Future<void> deleteLog(String logId);

  /// Loads the nearby places catalog for one city.
  Future<List<NearbyPlace>> nearbyPlaces(String cityKey);
}

/// [PlacesService] backed by Cloud Firestore.
///
/// Lists are sorted on the device instead of with `orderBy`, so the
/// `tripId` + `stopId` filters do not need a composite index.
class FirestorePlacesService implements PlacesService {
  FirestorePlacesService({FirebaseFirestore? firestore})
      : _firestore = firestore;

  final FirebaseFirestore? _firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _activities =>
      _db.collection('activities');

  CollectionReference<Map<String, dynamic>> get _logs =>
      _db.collection('place_logs');

  CollectionReference<Map<String, dynamic>> get _nearby =>
      _db.collection('nearby_places');

  @override
  Stream<List<Activity>> watchActivities(String tripId, String stopId) =>
      _activities
          .where('tripId', isEqualTo: tripId)
          .where('stopId', isEqualTo: stopId)
          .snapshots()
          .map((snapshot) {
            final items = [
              for (final doc in snapshot.docs)
                Activity.fromMap(doc.data(), id: doc.id),
            ];
            items.sort((a, b) => a.start.compareTo(b.start));
            return items;
          })
          .handleError(
            (Object error) => throw mapFirestoreException(
              error,
              fallback: 'Could not load activities.',
            ),
          );

  @override
  Future<String> addActivity(Activity activity) =>
      _guard('Could not save the activity.', () async {
        final ref = _activities.doc();
        await ref.set(activity.copyWith(id: ref.id).toMap());
        return ref.id;
      });

  @override
  Future<void> deleteActivity(String activityId) => _guard(
        'Could not delete the activity.',
        () => _activities.doc(activityId).delete(),
      );

  @override
  Stream<List<PlaceLog>> watchLogs(String tripId, String stopId) => _logs
      .where('tripId', isEqualTo: tripId)
      .where('stopId', isEqualTo: stopId)
      .snapshots()
      .map((snapshot) {
        final items = [
          for (final doc in snapshot.docs)
            PlaceLog.fromMap(doc.data(), id: doc.id),
        ];
        items.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
        return items;
      })
      .handleError(
        (Object error) => throw mapFirestoreException(
          error,
          fallback: 'Could not load place logs.',
        ),
      );

  @override
  Future<String> addLog(PlaceLog log) =>
      _guard('Could not save the place log.', () async {
        final ref = _logs.doc();
        await ref.set(log.copyWith(id: ref.id).toMap());
        return ref.id;
      });

  @override
  Future<void> updateLog(PlaceLog log) => _guard(
        'Could not update the place log.',
        () => _logs.doc(log.id).update(log.toMap()),
      );

  @override
  Future<void> deleteLog(String logId) => _guard(
        'Could not delete the place log.',
        () => _logs.doc(logId).delete(),
      );

  @override
  Future<List<NearbyPlace>> nearbyPlaces(String cityKey) =>
      _guard('Could not load nearby places.', () async {
        final snapshot =
            await _nearby.where('cityKey', isEqualTo: cityKey).get();
        final items = [
          for (final doc in snapshot.docs)
            NearbyPlace.fromMap(doc.data(), id: doc.id),
        ];
        items.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
        return items;
      });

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
