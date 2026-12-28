import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/activity.dart';
import '../models/nearby_place.dart';
import '../models/place_log.dart';
import 'firestore_offline.dart';
import 'seed_service.dart';
import 'service_exception.dart';

/// Reads and writes Discover data: itinerary activities, place logs and the
/// nearby places catalog.
///
/// Collections:
/// - `trips/{tripId}/activities/{activityId}`: activities of one trip.
/// - `trips/{tripId}/place_logs/{logId}`: place logs of one trip.
/// - `nearby_places/{placeId}`: shared catalog, filtered by `cityKey`.
///
/// Activities and logs live under their trip, the same layout the seed
/// service writes, so only members of the trip can reach them.
///
/// The Firestore implementation and the in-memory version both build on
/// this interface, so `PlacesStore` does not depend on Firestore directly.
abstract interface class PlacesService {
  /// Emits all activities of one trip whenever they change.
  Stream<List<Activity>> watchActivities(String tripId);

  /// Saves a new activity and returns the id of the stored document.
  Future<String> addActivity(Activity activity);

  /// Replaces the stored activity that has the same [Activity.id].
  Future<void> updateActivity(Activity activity);

  Future<void> deleteActivity(String tripId, String activityId);

  /// Emits all place logs of one trip whenever they change.
  Stream<List<PlaceLog>> watchPlaceLogs(String tripId);

  /// Saves a new place log and returns the id of the stored document.
  Future<String> addPlaceLog(PlaceLog log);

  /// Replaces the stored log that has the same [PlaceLog.id].
  Future<void> updatePlaceLog(PlaceLog log);

  Future<void> deletePlaceLog(String tripId, String logId);

  /// Loads the nearby places catalog for one city, nearest first.
  Future<List<NearbyPlace>> fetchNearbyForCity(String cityKey);
}

/// [PlacesService] backed by Cloud Firestore.
class FirestorePlacesService implements PlacesService {
  FirestorePlacesService({this._firestore, this._seedService});

  final FirebaseFirestore? _firestore;
  final SeedService? _seedService;
  var _catalogChecked = false;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _activities(String tripId) =>
      _db.collection('trips').doc(tripId).collection('activities');

  CollectionReference<Map<String, dynamic>> _logs(String tripId) =>
      _db.collection('trips').doc(tripId).collection('place_logs');

  CollectionReference<Map<String, dynamic>> get _nearby =>
      _db.collection('nearby_places');

  @override
  Stream<List<Activity>> watchActivities(String tripId) => _activities(tripId)
      .snapshots()
      .map(
        (snapshot) => [
          for (final doc in snapshot.docs)
            Activity.fromMap(doc.data(), id: doc.id),
        ],
      )
      .handleError(
        (Object error) => throw mapFirestoreException(
          error,
          fallback: 'Could not load activities.',
        ),
      );

  @override
  Future<String> addActivity(Activity activity) =>
      _guard('Could not save the activity.', () async {
        final ref = _activities(activity.tripId).doc();
        await sendOrQueue(ref.set(activity.copyWith(id: ref.id).toMap()));
        return ref.id;
      });

  @override
  Future<void> updateActivity(Activity activity) => _guard(
    'Could not update the activity.',
    () => sendOrQueue(
      _activities(activity.tripId).doc(activity.id).set(activity.toMap()),
    ),
  );

  @override
  Future<void> deleteActivity(String tripId, String activityId) => _guard(
    'Could not delete the activity.',
    () => sendOrQueue(_activities(tripId).doc(activityId).delete()),
  );

  @override
  Stream<List<PlaceLog>> watchPlaceLogs(String tripId) => _logs(tripId)
      .snapshots()
      .map(
        (snapshot) => [
          for (final doc in snapshot.docs)
            PlaceLog.fromMap(doc.data(), id: doc.id),
        ],
      )
      .handleError(
        (Object error) => throw mapFirestoreException(
          error,
          fallback: 'Could not load place logs.',
        ),
      );

  @override
  Future<String> addPlaceLog(PlaceLog log) =>
      _guard('Could not save the place log.', () async {
        final ref = _logs(log.tripId).doc();
        await sendOrQueue(ref.set(log.copyWith(id: ref.id).toMap()));
        return ref.id;
      });

  @override
  Future<void> updatePlaceLog(PlaceLog log) => _guard(
    'Could not update the place log.',
    () => sendOrQueue(_logs(log.tripId).doc(log.id).set(log.toMap())),
  );

  @override
  Future<void> deletePlaceLog(String tripId, String logId) => _guard(
    'Could not delete the place log.',
    () => sendOrQueue(_logs(tripId).doc(logId).delete()),
  );

  @override
  Future<List<NearbyPlace>> fetchNearbyForCity(String cityKey) =>
      _guard('Could not load nearby places.', () async {
        final normalizedKey = NearbyPlace.normalizeCityKey(cityKey);
        if (normalizedKey.isEmpty) return const [];
        var snapshot = await _nearby
            .where('cityKey', isEqualTo: normalizedKey)
            .get();
        // An empty answer from the cache only means this city was never
        // loaded, not that it has no places.
        if (snapshot.docs.isEmpty && snapshot.metadata.isFromCache) {
          throw offlineException();
        }
        if (snapshot.docs.isEmpty && !_catalogChecked && _seedService != null) {
          _catalogChecked = true;
          try {
            await _seedService.ensureCatalogSeeded();
            snapshot = await _nearby
                .where('cityKey', isEqualTo: normalizedKey)
                .get();
          } catch (_) {
            // Keep empty result if catalog seeding is not permitted.
          }
        }
        return [
          for (final doc in snapshot.docs)
            NearbyPlace.fromMap(doc.data(), id: doc.id),
        ]..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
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
