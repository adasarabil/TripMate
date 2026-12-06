import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/activity.dart';
import '../models/nearby_place.dart';
import '../models/place_log.dart';

/// Reads and writes the Discover data (activities, place logs and nearby
/// places) in Firestore. Every document stores its own tripId and stopId,
/// so the screens can ask for one city stop at a time.
class PlacesService {
  PlacesService({FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _activities =>
      _db.collection('activities');
  CollectionReference<Map<String, dynamic>> get _logs =>
      _db.collection('placeLogs');
  CollectionReference<Map<String, dynamic>> get _nearby =>
      _db.collection('nearbyPlaces');

  // Activities

  /// Live list of the activities for one city stop. Sorting is left to the
  /// caller so Firestore does not need a composite index.
  Stream<List<Activity>> watchActivities(String tripId, String stopId) {
    return _forStop(_activities, tripId, stopId).snapshots().map(
      (snapshot) => [
        for (final doc in snapshot.docs) Activity.fromMap(doc.id, doc.data()),
      ],
    );
  }

  /// A fresh document id, made on the phone without a network call, so the
  /// store can show the new activity before Firestore has saved it.
  String newActivityId() => _activities.doc().id;

  /// Saves a new activity under its own id (see [newActivityId]).
  Future<void> addActivity(Activity activity) {
    return _activities.doc(activity.id).set(activity.toMap());
  }

  Future<void> updateActivity(Activity activity) {
    return _activities.doc(activity.id).set(activity.toMap());
  }

  Future<void> deleteActivity(String id) => _activities.doc(id).delete();

  // Place logs

  Stream<List<PlaceLog>> watchLogs(String tripId, String stopId) {
    return _forStop(_logs, tripId, stopId).snapshots().map(
      (snapshot) => [
        for (final doc in snapshot.docs) PlaceLog.fromMap(doc.id, doc.data()),
      ],
    );
  }

  String newLogId() => _logs.doc().id;

  /// Saves a new log under its own id (see [newLogId]).
  Future<void> addLog(PlaceLog log) {
    return _logs.doc(log.id).set(log.toMap());
  }

  Future<void> updateLog(PlaceLog log) {
    return _logs.doc(log.id).set(log.toMap());
  }

  Future<void> deleteLog(String id) => _logs.doc(id).delete();

  // Nearby places (read only, filled in the Firebase console)

  Stream<List<NearbyPlace>> watchNearby(String tripId, String stopId) {
    return _forStop(_nearby, tripId, stopId).snapshots().map(
      (snapshot) => [
        for (final doc in snapshot.docs)
          NearbyPlace.fromMap(doc.id, doc.data()),
      ],
    );
  }

  Query<Map<String, dynamic>> _forStop(
    CollectionReference<Map<String, dynamic>> collection,
    String tripId,
    String stopId,
  ) {
    return collection
        .where('tripId', isEqualTo: tripId)
        .where('stopId', isEqualTo: stopId);
  }
}
