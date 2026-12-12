import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/activity.dart';
import '../models/nearby_place.dart';
import '../models/place_log.dart';
import '../models/place_type.dart';
import '../services/in_memory_places_service.dart';
import '../services/places_service.dart';
import '../services/service_exception.dart';

export '../models/activity.dart';
export '../models/nearby_place.dart';
export '../models/place_log.dart';
export '../models/place_type.dart';

/// Where a list of data is in its loading cycle.
enum LoadStatus { loading, ready, error }

/// Discover data (activities, place logs and nearby places) kept in sync
/// with a [PlacesService].
///
/// A trip starts listening the first time a screen asks for its data, so
/// screens can call the read methods straight from `build`. Writes go to the
/// service, and the new lists come back through the same listeners, so every
/// screen watching the store updates without a manual refresh.
///
/// Without a [service] the store uses an in-memory copy of the sample data,
/// so the app and its tests keep working until the Firestore service is
/// passed in.
class PlacesStore extends ChangeNotifier {
  PlacesStore({PlacesService? service})
    : _service = service ?? InMemoryPlacesService.seeded();

  final PlacesService _service;
  final _trips = <String, _TripData>{};
  final _cities = <String, _CityData>{};
  var _disposed = false;

  // Loading state

  LoadStatus statusFor(String tripId) => _trip(tripId).status;

  String? errorFor(String tripId) => _trip(tripId).error;

  /// Listens to the trip again after a load error.
  void retry(String tripId) {
    _trips.remove(tripId)?.cancel();
    _trip(tripId);
    notifyListeners();
  }

  LoadStatus nearbyStatusFor(String cityKey) => _city(cityKey).status;

  String? nearbyErrorFor(String cityKey) => _city(cityKey).error;

  /// Loads the nearby catalog of the city again after a load error.
  void retryNearby(String cityKey) {
    _cities.remove(cityKey);
    _city(cityKey);
    notifyListeners();
  }

  // Activities

  List<Activity> activitiesFor(String tripId, String stopId, DateTime day) {
    return (_trip(tripId).activities ?? const <Activity>[])
        .where(
          (a) =>
              a.stopId == stopId &&
              a.start.year == day.year &&
              a.start.month == day.month &&
              a.start.day == day.day,
        )
        .toList()
      ..sort((a, b) {
        final byTime = a.start.compareTo(b.start);
        return byTime != 0 ? byTime : a.id.compareTo(b.id);
      });
  }

  /// Saves a new activity and returns its ID.
  Future<String> addActivity({
    required String tripId,
    required String stopId,
    required DateTime start,
    required String title,
    String? location,
    String? note,
  }) {
    return _service.addActivity(
      Activity(
        id: '',
        tripId: tripId,
        stopId: stopId,
        start: start,
        title: title.trim(),
        location: _optional(location),
        note: _optional(note),
      ),
    );
  }

  /// Deletes the activity. Returns false if it is not in the store.
  Future<bool> removeActivity(String id) async {
    for (final trip in _trips.values) {
      for (final activity in trip.activities ?? const <Activity>[]) {
        if (activity.id == id) {
          await _service.deleteActivity(activity.tripId, id);
          return true;
        }
      }
    }
    return false;
  }

  // Place logs

  /// Logs of one stop, newest first.
  List<PlaceLog> logsFor(String tripId, String stopId, {PlaceType? type}) => [
    for (final log in (_trip(tripId).logs ?? const <PlaceLog>[]).reversed)
      if (log.stopId == stopId && (type == null || log.type == type)) log,
  ];

  PlaceLog? logForPlace(String tripId, String placeId) {
    for (final log in (_trip(tripId).logs ?? const <PlaceLog>[]).reversed) {
      if (log.placeId == placeId) return log;
    }
    return null;
  }

  int logCountForTrips(Set<String> tripIds) => tripIds.fold(
    0,
    (count, tripId) => count + (_trip(tripId).logs?.length ?? 0),
  );

  /// Saves a new place log and returns its ID.
  Future<String> addLog({
    required String tripId,
    required String stopId,
    required String name,
    required PlaceType type,
    required int rating,
    required String authorId,
    String? placeId,
    String? note,
    String? location,
  }) {
    assert(rating >= 1 && rating <= 5);
    return _service.addLog(
      PlaceLog(
        id: '',
        tripId: tripId,
        stopId: stopId,
        name: name.trim(),
        type: type,
        rating: rating,
        authorId: authorId,
        placeId: placeId,
        note: _optional(note),
        location: _optional(location),
      ),
    );
  }

  /// Saves the edited fields of [log]. The trip, author, linked nearby
  /// place and photo stay the same.
  Future<void> updateLog(
    PlaceLog log, {
    required String stopId,
    required String name,
    required PlaceType type,
    required int rating,
    String? note,
    String? location,
  }) {
    assert(rating >= 1 && rating <= 5);
    return _service.updateLog(
      PlaceLog(
        id: log.id,
        tripId: log.tripId,
        stopId: stopId,
        name: name.trim(),
        type: type,
        rating: rating,
        authorId: log.authorId,
        placeId: log.placeId,
        imageUrl: log.imageUrl,
        note: _optional(note),
        location: _optional(location),
      ),
    );
  }

  /// Deletes the log. Returns false if it is not in the store.
  Future<bool> removeLog(String id) async {
    for (final trip in _trips.values) {
      for (final log in trip.logs ?? const <PlaceLog>[]) {
        if (log.id == id) {
          await _service.deleteLog(log.tripId, id);
          return true;
        }
      }
    }
    return false;
  }

  // Nearby places

  /// Nearby places of the city, nearest first.
  List<NearbyPlace> nearbyFor(String cityKey, {PlaceType? type}) {
    return (_city(cityKey).places ?? const <NearbyPlace>[])
        .where((place) => type == null || place.type == type)
        .toList()
      ..sort((a, b) {
        final byDistance = a.distanceMeters.compareTo(b.distanceMeters);
        return byDistance != 0 ? byDistance : a.id.compareTo(b.id);
      });
  }

  // Listening

  _TripData _trip(String tripId) => _trips[tripId] ??= _listen(tripId);

  _TripData _listen(String tripId) {
    final data = _TripData();
    data.activitySub = _service
        .watchActivities(tripId)
        .listen(
          (items) {
            data.activities = items;
            data.activityError = null;
            _notify();
          },
          onError: (Object error) {
            data.activityError = _messageFor(
              error,
              'Could not load activities.',
            );
            _notify();
          },
        );
    data.logSub = _service
        .watchLogs(tripId)
        .listen(
          (items) {
            data.logs = items;
            data.logError = null;
            _notify();
          },
          onError: (Object error) {
            data.logError = _messageFor(error, 'Could not load place logs.');
            _notify();
          },
        );
    return data;
  }

  _CityData _city(String cityKey) => _cities[cityKey] ??= _load(cityKey);

  _CityData _load(String cityKey) {
    final data = _CityData();
    _service
        .nearbyPlaces(cityKey)
        .then(
          (places) {
            data.places = places;
            _notify();
          },
          onError: (Object error) {
            data.error = _messageFor(error, 'Could not load nearby places.');
            _notify();
          },
        );
    return data;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  static String _messageFor(Object error, String fallback) =>
      error is DataServiceException ? error.message : fallback;

  static String? _optional(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  @override
  void dispose() {
    _disposed = true;
    for (final trip in _trips.values) {
      trip.cancel();
    }
    super.dispose();
  }
}

/// Activities and logs of one trip, null until the first list arrives.
class _TripData {
  List<Activity>? activities;
  List<PlaceLog>? logs;
  String? activityError;
  String? logError;
  StreamSubscription<List<Activity>>? activitySub;
  StreamSubscription<List<PlaceLog>>? logSub;

  String? get error => activityError ?? logError;

  LoadStatus get status {
    if (error != null) return LoadStatus.error;
    if (activities == null || logs == null) return LoadStatus.loading;
    return LoadStatus.ready;
  }

  void cancel() {
    activitySub?.cancel();
    logSub?.cancel();
  }
}

/// Nearby catalog of one city, null until it is loaded.
class _CityData {
  List<NearbyPlace>? places;
  String? error;

  LoadStatus get status {
    if (error != null) return LoadStatus.error;
    if (places == null) return LoadStatus.loading;
    return LoadStatus.ready;
  }
}
