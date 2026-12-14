import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/activity.dart';
import '../models/nearby_place.dart';
import '../models/place_log.dart';
import '../models/place_type.dart';
import '../services/geocoding_service.dart' show GeoPoint;
import '../services/in_memory_places_service.dart';
import '../services/places_service.dart';
import '../services/service_exception.dart';
import 'user_store.dart';

export '../models/activity.dart';
export '../models/nearby_place.dart';
export '../models/place_log.dart';
export '../models/place_type.dart';

/// Discover data (activities, place logs and nearby places) kept in sync
/// with a [PlacesService].
///
/// - [bindTripLogs] listens to the place logs of all of the user's trips,
///   so [logCountForTrips] is right even before a trip is opened.
/// - [bindTripActivities] listens to the activities of an opened trip.
/// - [loadNearby] loads the nearby catalog of a city once.
///
/// The bind and load methods return early when nothing changed and must be
/// called from `initState` or a post-frame callback, never from `build`.
/// Writes update the local lists right away (write-through), and the live
/// listeners then keep every screen in sync.
///
/// Without a [service] the store uses an in-memory copy of the sample data,
/// so the app keeps working until the Firestore service is passed in.
class PlacesStore extends ChangeNotifier {
  PlacesStore({PlacesService? service, this._userStore})
    : _service = service ?? InMemoryPlacesService.seeded() {
    if (service == null) bindTripLogs(_demoTripIds);
  }

  static const _demoTripIds = [
    'interrail-summer',
    'weekend-in-izmir',
    'balkan-tour',
  ];

  final PlacesService _service;
  final UserStore? _userStore;

  final _activities = <String, _Feed<Activity>>{};
  final _logs = <String, _Feed<PlaceLog>>{};
  final _nearby = <String, _NearbyLoad>{};
  var _disposed = false;

  // Binding

  /// Listens to the place logs of [tripIds] and stops listening to trips
  /// that are no longer in the list.
  void bindTripLogs(List<String> tripIds) {
    final next = tripIds.toSet();
    final removed = _logs.keys.where((id) => !next.contains(id)).toList();
    for (final id in removed) {
      _logs.remove(id)?.cancel();
    }
    for (final id in next) {
      if (!_logs.containsKey(id)) _logs[id] = _listenLogs(id);
    }
    if (removed.isNotEmpty) _notify();
  }

  /// Also listens to the place logs of [tripId], keeping the trips that are
  /// already bound. Used by the screens of one trip.
  void ensureTripLogs(String tripId) {
    if (_logs.containsKey(tripId)) return;
    _logs[tripId] = _listenLogs(tripId);
  }

  /// Listens to the activities of [tripId]. Calling it again for the same
  /// trip does nothing.
  void bindTripActivities(String tripId) {
    if (_activities.containsKey(tripId)) return;
    _activities[tripId] = _listenActivities(tripId);
  }

  /// Loads the nearby catalog of [cityName] once.
  Future<void> loadNearby(String cityName) async {
    final key = NearbyPlace.normalizeCityKey(cityName);
    final current = _nearby[key];
    if (current != null && current.error == null) return current.future;
    final load = _NearbyLoad();
    _nearby[key] = load;
    if (current != null) _notify();
    load.future = _service
        .fetchNearbyForCity(key)
        .then(
          (places) {
            load.places = places;
            _notify();
          },
          onError: (Object error) {
            load.error = _messageFor(error, 'Could not load nearby places.');
            _notify();
          },
        );
    return load.future;
  }

  /// Stops all listeners and forgets all data, for example after logout.
  void clear() {
    _cancelAll();
    _activities.clear();
    _logs.clear();
    _nearby.clear();
    _notify();
  }

  // Loading state

  bool isActivitiesLoading(String tripId) =>
      _activities[tripId]?.isLoading ?? true;

  String? activitiesError(String tripId) => _activities[tripId]?.error;

  bool isLogsLoading(String tripId) => _logs[tripId]?.isLoading ?? true;

  String? logsError(String tripId) => _logs[tripId]?.error;

  bool isNearbyLoading(String cityName) {
    final load = _nearby[NearbyPlace.normalizeCityKey(cityName)];
    return load == null || (load.places == null && load.error == null);
  }

  String? nearbyError(String cityName) =>
      _nearby[NearbyPlace.normalizeCityKey(cityName)]?.error;

  void retryActivities(String tripId) {
    _activities.remove(tripId)?.cancel();
    bindTripActivities(tripId);
    _notify();
  }

  void retryLogs(String tripId) {
    _logs.remove(tripId)?.cancel();
    ensureTripLogs(tripId);
    _notify();
  }

  Future<void> retryNearby(String cityName) {
    _nearby.remove(NearbyPlace.normalizeCityKey(cityName));
    _notify();
    return loadNearby(cityName);
  }

  // Activities

  List<Activity> activitiesFor(String tripId, String stopId, DateTime day) {
    return (_activities[tripId]?.items ?? const <Activity>[])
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
  }) async {
    final draft = Activity(
      id: '',
      tripId: tripId,
      stopId: stopId,
      start: start,
      title: title.trim(),
      location: _optional(location),
      note: _optional(note),
    );
    final id = await _service.addActivity(draft);
    _activities[tripId]?.put(draft.copyWith(id: id), (a) => a.id);
    _notify();
    return id;
  }

  /// Saves the edited [activity].
  Future<void> updateActivity(Activity activity) async {
    final location = _optional(activity.location);
    final note = _optional(activity.note);
    final saved = activity.copyWith(
      title: activity.title.trim(),
      location: location,
      clearLocation: location == null,
      note: note,
      clearNote: note == null,
    );
    await _service.updateActivity(saved);
    _activities[saved.tripId]?.put(saved, (a) => a.id);
    _notify();
  }

  /// Deletes the activity. Returns false if it is not in the store.
  Future<bool> removeActivity(String id) async {
    final activity = _find(_activities, (a) => a.id == id);
    if (activity == null) return false;
    await _service.deleteActivity(activity.tripId, id);
    _activities[activity.tripId]?.drop((a) => a.id == id);
    _notify();
    return true;
  }

  // Place logs

  /// Logs of one stop, newest first.
  List<PlaceLog> logsFor(String tripId, String stopId, {PlaceType? type}) => [
    for (final log in (_logs[tripId]?.items ?? const <PlaceLog>[]).reversed)
      if (log.stopId == stopId && (type == null || log.type == type)) log,
  ];

  PlaceLog? logForPlace(String tripId, String placeId) {
    for (final log in (_logs[tripId]?.items ?? const <PlaceLog>[]).reversed) {
      if (log.placeId == placeId) return log;
    }
    return null;
  }

  int logCountForTrips(Set<String> tripIds) => tripIds.fold(
    0,
    (count, tripId) => count + (_logs[tripId]?.items?.length ?? 0),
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
  }) async {
    assert(rating >= 1 && rating <= 5);
    final draft = PlaceLog(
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
    );
    final id = await _service.addPlaceLog(draft);
    _logs[tripId]?.put(draft.copyWith(id: id), (log) => log.id);
    _notify();
    return id;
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
  }) async {
    assert(rating >= 1 && rating <= 5);
    final saved = PlaceLog(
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
    );
    await _service.updatePlaceLog(saved);
    _logs[saved.tripId]?.put(saved, (l) => l.id);
    _notify();
  }

  /// Deletes the log. Returns false if it is not in the store.
  Future<bool> removeLog(String id) async {
    final log = _find(_logs, (l) => l.id == id);
    if (log == null) return false;
    await _service.deletePlaceLog(log.tripId, id);
    _logs[log.tripId]?.drop((l) => l.id == id);
    _notify();
    return true;
  }

  // Nearby places

  /// Nearby places of [cityName], nearest first. Empty until [loadNearby]
  /// has finished.
  ///
  /// With [from] (usually the hotel), places are sorted by their real
  /// distance from that point, see [distanceOf]. Without it, the saved
  /// `distanceMeters` is used.
  List<NearbyPlace> nearbyForCity(
    String cityName, {
    PlaceType? type,
    GeoPoint? from,
  }) {
    final places =
        _nearby[NearbyPlace.normalizeCityKey(cityName)]?.places ??
        const <NearbyPlace>[];
    final distances = {
      for (final place in places) place.id: distanceOf(place, from: from),
    };
    return places.where((place) => type == null || place.type == type).toList()
      ..sort((a, b) {
        final byDistance = distances[a.id]!.compareTo(distances[b.id]!);
        return byDistance != 0 ? byDistance : a.id.compareTo(b.id);
      });
  }

  /// Meters from [from] to [place], or the saved distance when there is no
  /// [from] point or the place has no coordinates.
  static int distanceOf(NearbyPlace place, {GeoPoint? from}) {
    if (from == null) return place.distanceMeters;
    return place.distanceFrom(from.latitude, from.longitude);
  }

  // Listening

  _Feed<Activity> _listenActivities(String tripId) {
    final feed = _Feed<Activity>();
    feed.subscription = _service
        .watchActivities(tripId)
        .listen(
          (items) {
            feed.items = items;
            feed.error = null;
            _notify();
          },
          onError: (Object error) {
            feed.error = _messageFor(error, 'Could not load activities.');
            _notify();
          },
        );
    return feed;
  }

  _Feed<PlaceLog> _listenLogs(String tripId) {
    final feed = _Feed<PlaceLog>();
    feed.subscription = _service
        .watchPlaceLogs(tripId)
        .listen(
          (items) {
            feed.items = items;
            feed.error = null;
            _notify();
            _userStore?.ensureLoaded({for (final log in items) log.authorId});
          },
          onError: (Object error) {
            feed.error = _messageFor(error, 'Could not load place logs.');
            _notify();
          },
        );
    return feed;
  }

  static T? _find<T>(Map<String, _Feed<T>> feeds, bool Function(T) test) {
    for (final feed in feeds.values) {
      for (final item in feed.items ?? <T>[]) {
        if (test(item)) return item;
      }
    }
    return null;
  }

  void _cancelAll() {
    for (final feed in _activities.values) {
      feed.cancel();
    }
    for (final feed in _logs.values) {
      feed.cancel();
    }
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
    _cancelAll();
    super.dispose();
  }
}

/// Live list of one trip, null until the first list arrives.
class _Feed<T> {
  List<T>? items;
  String? error;
  StreamSubscription<List<T>>? subscription;

  bool get isLoading => items == null && error == null;

  /// Adds [item], or replaces the item with the same key.
  void put(T item, String Function(T) key) {
    final list = List.of(items ?? <T>[]);
    final index = list.indexWhere((e) => key(e) == key(item));
    if (index == -1) {
      list.add(item);
    } else {
      list[index] = item;
    }
    items = List.unmodifiable(list);
  }

  void drop(bool Function(T) test) {
    items = List.unmodifiable((items ?? <T>[]).where((e) => !test(e)));
  }

  void cancel() => subscription?.cancel();
}

/// Nearby catalog of one city while it loads and after.
class _NearbyLoad {
  List<NearbyPlace>? places;
  String? error;
  Future<void> future = Future.value();
}
