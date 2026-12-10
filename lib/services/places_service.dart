import '../models/activity.dart';
import '../models/nearby_place.dart';
import '../models/place_log.dart';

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
