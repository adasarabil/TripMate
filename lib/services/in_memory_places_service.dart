import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/demo_seed_data.dart';
import '../models/activity.dart';
import '../models/nearby_place.dart';
import '../models/place_log.dart';
import 'places_service.dart';

/// [PlacesService] that keeps Discover data in memory.
///
/// Used when no Firestore service is passed to `PlacesStore`, so the app
/// runs without Firebase; tests use the `FakePlacesService` subclass. Changes
/// are sent to listeners right away; the first list of a new listener arrives
/// in a microtask, so a screen can start listening while it builds.
class InMemoryPlacesService implements PlacesService {
  InMemoryPlacesService({
    List<Activity> activities = const [],
    List<PlaceLog> logs = const [],
    List<NearbyPlace> nearby = const [],
  }) : _activities = List.of(activities),
       _logs = List.of(logs),
       _nearby = List.of(nearby);

  /// Starts with the sample Interrail activities and [DemoSeedData] logs and
  /// nearby places catalog.
  InMemoryPlacesService.seeded()
    : this(
        activities: _seedActivities,
        logs: DemoSeedData.placeLogs.map(PlaceLog.fromJson).toList(),
        nearby: DemoSeedData.nearbyPlaces.map(NearbyPlace.fromJson).toList(),
      );

  final List<Activity> _activities;
  final List<PlaceLog> _logs;
  final List<NearbyPlace> _nearby;
  final _activityChanges = StreamController<void>.broadcast(sync: true);
  final _logChanges = StreamController<void>.broadcast(sync: true);
  var _sequence = 0;

  @override
  Stream<List<Activity>> watchActivities(String tripId) => _watch(
    _activityChanges,
    () => List.unmodifiable(_activities.where((a) => a.tripId == tripId)),
  );

  @override
  Future<String> addActivity(Activity activity) async {
    beforeWrite();
    final id = _newId('activity', (id) => _activities.any((a) => a.id == id));
    _activities.add(activity.copyWith(id: id));
    _emitChange(_activityChanges);
    return id;
  }

  @override
  Future<void> updateActivity(Activity activity) async {
    beforeWrite();
    final index = _activities.indexWhere(
      (a) => a.tripId == activity.tripId && a.id == activity.id,
    );
    if (index == -1) return;
    _activities[index] = activity;
    _emitChange(_activityChanges);
  }

  @override
  Future<void> deleteActivity(String tripId, String activityId) async {
    beforeWrite();
    _activities.removeWhere((a) => a.tripId == tripId && a.id == activityId);
    _emitChange(_activityChanges);
  }

  @override
  Stream<List<PlaceLog>> watchPlaceLogs(String tripId) => _watch(
    _logChanges,
    () => List.unmodifiable(_logs.where((log) => log.tripId == tripId)),
  );

  @override
  Future<String> addPlaceLog(PlaceLog log) async {
    beforeWrite();
    final id = _newId('log', (id) => _logs.any((l) => l.id == id));
    _logs.add(log.copyWith(id: id));
    _emitChange(_logChanges);
    return id;
  }

  @override
  Future<void> updatePlaceLog(PlaceLog log) async {
    beforeWrite();
    final index = _logs.indexWhere(
      (l) => l.tripId == log.tripId && l.id == log.id,
    );
    if (index == -1) return;
    _logs[index] = log;
    _emitChange(_logChanges);
  }

  @override
  Future<void> deletePlaceLog(String tripId, String logId) async {
    beforeWrite();
    _logs.removeWhere((log) => log.tripId == tripId && log.id == logId);
    _emitChange(_logChanges);
  }

  @override
  Future<List<NearbyPlace>> fetchNearbyForCity(String cityKey) async {
    final normalizedKey = NearbyPlace.normalizeCityKey(cityKey);
    return List.unmodifiable(
      _nearby.where((place) => place.cityKey == normalizedKey).toList()
        ..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters)),
    );
  }

  /// Called before every write; test subclasses override it to fail on purpose.
  @protected
  void beforeWrite() {}

  /// Closes the change streams; call from `tearDown` when needed.
  Future<void> dispose() async {
    await _activityChanges.close();
    await _logChanges.close();
  }

  void _emitChange(StreamController<void> controller) {
    if (!controller.isClosed) controller.add(null);
  }

  /// Emits [current] once in a microtask and again after every change.
  Stream<List<T>> _watch<T>(
    StreamController<void> changes,
    List<T> Function() current,
  ) {
    return Stream.multi((controller) {
      var cancelled = false;
      scheduleMicrotask(() {
        if (!cancelled) controller.addSync(current());
      });
      final subscription = changes.stream.listen(
        (_) => controller.addSync(current()),
      );
      controller.onCancel = () {
        cancelled = true;
        return subscription.cancel();
      };
    });
  }

  String _newId(String prefix, bool Function(String id) isTaken) {
    String id;
    do {
      id = '$prefix-${++_sequence}';
    } while (isTaken(id));
    return id;
  }

  static const _trip = 'interrail-summer';

  // Kept on the 2026 demo fixture dates until TripStore migrates to
  // DemoSeedData (2027) in Wave 2C.
  static final _seedActivities = List<Activity>.unmodifiable([
    Activity(
      id: 'rome-colosseum-tour',
      tripId: _trip,
      stopId: 'rome',
      start: DateTime(2026, 7, 12, 9),
      title: 'Colosseum tour',
      location: 'Piazza del Colosseo',
    ),
    Activity(
      id: 'rome-trastevere-lunch',
      tripId: _trip,
      stopId: 'rome',
      start: DateTime(2026, 7, 12, 13),
      title: 'Lunch in Trastevere',
      location: 'Trastevere',
    ),
    Activity(
      id: 'rome-trevi-walk',
      tripId: _trip,
      stopId: 'rome',
      start: DateTime(2026, 7, 12, 18),
      title: 'Trevi Fountain walk',
      location: 'Piazza di Trevi',
    ),
    Activity(
      id: 'rome-vatican',
      tripId: _trip,
      stopId: 'rome',
      start: DateTime(2026, 7, 13, 10),
      title: 'Vatican Museums',
      location: 'Viale Vaticano',
    ),
    Activity(
      id: 'florence-duomo',
      tripId: _trip,
      stopId: 'florence',
      start: DateTime(2026, 7, 14, 15),
      title: 'Duomo climb',
      location: 'Piazza del Duomo',
    ),
    Activity(
      id: 'venice-gondola',
      tripId: _trip,
      stopId: 'venice',
      start: DateTime(2026, 7, 17, 11),
      title: 'Gondola ride',
      location: 'Grand Canal',
    ),
  ]);
}
