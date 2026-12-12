import 'dart:async';

import '../models/activity.dart';
import '../models/nearby_place.dart';
import '../models/place_log.dart';
import '../models/place_type.dart';
import 'places_service.dart';

/// [PlacesService] that keeps Discover data in memory.
///
/// Used when no Firestore service is passed to `PlacesStore`, so the app
/// runs without Firebase; tests use the `FakePlacesService` subclass. Changes are sent to listeners right
/// away; the first list of a new listener arrives in a microtask, so a screen
/// can start listening while it builds.
class InMemoryPlacesService implements PlacesService {
  InMemoryPlacesService({
    List<Activity> activities = const [],
    List<PlaceLog> logs = const [],
    List<NearbyPlace> nearby = const [],
  })  : _activities = List.of(activities),
        _logs = List.of(logs),
        _nearby = List.of(nearby);

  /// Starts with the sample Interrail trip data.
  InMemoryPlacesService.seeded()
      : this(activities: _seedActivities, logs: _seedLogs, nearby: _seedNearby);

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
    final id = _newId('activity', (id) => _activities.any((a) => a.id == id));
    _activities.add(activity.copyWith(id: id));
    _activityChanges.add(null);
    return id;
  }

  @override
  Future<void> updateActivity(Activity activity) async {
    final index = _activities.indexWhere((a) => a.id == activity.id);
    if (index == -1) return;
    _activities[index] = activity;
    _activityChanges.add(null);
  }

  @override
  Future<void> deleteActivity(String tripId, String activityId) async {
    _activities.removeWhere((a) => a.tripId == tripId && a.id == activityId);
    _activityChanges.add(null);
  }

  @override
  Stream<List<PlaceLog>> watchPlaceLogs(String tripId) => _watch(
        _logChanges,
        () => List.unmodifiable(_logs.where((log) => log.tripId == tripId)),
      );

  @override
  Future<String> addPlaceLog(PlaceLog log) async {
    final id = _newId('log', (id) => _logs.any((l) => l.id == id));
    _logs.add(log.copyWith(id: id));
    _logChanges.add(null);
    return id;
  }

  @override
  Future<void> updatePlaceLog(PlaceLog log) async {
    final index = _logs.indexWhere((l) => l.id == log.id);
    if (index == -1) return;
    _logs[index] = log;
    _logChanges.add(null);
  }

  @override
  Future<void> deletePlaceLog(String tripId, String logId) async {
    _logs.removeWhere((log) => log.tripId == tripId && log.id == logId);
    _logChanges.add(null);
  }

  @override
  Future<List<NearbyPlace>> fetchNearbyForCity(String cityKey) async =>
      List.unmodifiable(
        _nearby.where((place) => place.cityKey == cityKey).toList()
          ..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters)),
      );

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

  static const _unsplash = 'https://images.unsplash.com/photo-';
  static const _thumb = '?w=200&h=200&fit=crop';

  static const _seedLogs = <PlaceLog>[
    PlaceLog(
      id: 'log-rome-colosseum',
      tripId: _trip,
      stopId: 'rome',
      name: 'Colosseum',
      type: PlaceType.activity,
      rating: 4,
      authorId: 'ata',
      placeId: 'rome-colosseum',
      note: 'Book the morning slot to skip the queue.',
      imageUrl: '${_unsplash}1552832230-c0197dd311b5$_thumb',
    ),
    PlaceLog(
      id: 'log-rome-da-enzo',
      tripId: _trip,
      stopId: 'rome',
      name: 'Da Enzo al 29',
      type: PlaceType.food,
      rating: 5,
      authorId: 'naz',
      placeId: 'rome-da-enzo',
      note: 'Best cacio e pepe of the trip.',
      imageUrl: '${_unsplash}1621996346565-e3dbc646d9a9$_thumb',
    ),
    PlaceLog(
      id: 'log-rome-gelateria',
      tripId: _trip,
      stopId: 'rome',
      name: 'Gelateria del Teatro',
      type: PlaceType.food,
      rating: 5,
      authorId: 'emre',
      placeId: 'rome-gelateria',
      note: 'Try the lavender flavour.',
    ),
    PlaceLog(
      id: 'log-florence-duomo',
      tripId: _trip,
      stopId: 'florence',
      name: 'Duomo terrace',
      type: PlaceType.activity,
      rating: 5,
      authorId: 'arda',
      placeId: 'florence-duomo',
      note: '463 steps, worth every one.',
      imageUrl: '${_unsplash}1541370976299-4d24ebbc9077$_thumb',
    ),
    PlaceLog(
      id: 'log-florence-trattoria',
      tripId: _trip,
      stopId: 'florence',
      name: 'Trattoria Mario',
      type: PlaceType.food,
      rating: 4,
      authorId: 'ada',
      placeId: 'florence-trattoria',
      note: 'Lunch only, cash only.',
      imageUrl: '${_unsplash}1557499305-0af888c3d8ec$_thumb',
    ),
    PlaceLog(
      id: 'log-venice-grand-canal',
      tripId: _trip,
      stopId: 'venice',
      name: 'Grand Canal at sunset',
      type: PlaceType.activity,
      rating: 5,
      authorId: 'naz',
      placeId: 'venice-grand-canal',
      imageUrl: '${_unsplash}1514890547357-a9ee288728e0$_thumb',
    ),
  ];

  static const _seedNearby = <NearbyPlace>[
    NearbyPlace(
      id: 'rome-gelateria',
      cityKey: 'rome',
      tripId: _trip,
      stopId: 'rome',
      name: 'Gelateria del Teatro',
      type: PlaceType.food,
      distanceMeters: 350,
      description: 'Artisan gelato in a quiet alley.',
    ),
    NearbyPlace(
      id: 'rome-trevi',
      cityKey: 'rome',
      tripId: _trip,
      stopId: 'rome',
      name: 'Trevi Fountain',
      type: PlaceType.activity,
      distanceMeters: 900,
      description: 'Baroque fountain, best before 8 am.',
    ),
    NearbyPlace(
      id: 'rome-colosseum',
      cityKey: 'rome',
      tripId: _trip,
      stopId: 'rome',
      name: 'Colosseum',
      type: PlaceType.activity,
      distanceMeters: 1400,
      description: 'Ancient amphitheatre with guided tours.',
    ),
    NearbyPlace(
      id: 'rome-da-enzo',
      cityKey: 'rome',
      tripId: _trip,
      stopId: 'rome',
      name: 'Da Enzo al 29',
      type: PlaceType.food,
      distanceMeters: 2800,
      description: 'Roman trattoria in Trastevere.',
    ),
    NearbyPlace(
      id: 'rome-vatican',
      cityKey: 'rome',
      tripId: _trip,
      stopId: 'rome',
      name: 'Vatican Museums',
      type: PlaceType.activity,
      distanceMeters: 3100,
      description: 'Sistine Chapel and papal collections.',
    ),
    NearbyPlace(
      id: 'florence-trattoria',
      cityKey: 'florence',
      tripId: _trip,
      stopId: 'florence',
      name: 'Trattoria Mario',
      type: PlaceType.food,
      distanceMeters: 450,
      description: 'Family-run lunch spot near the market.',
    ),
    NearbyPlace(
      id: 'florence-duomo',
      cityKey: 'florence',
      tripId: _trip,
      stopId: 'florence',
      name: 'Duomo terrace',
      type: PlaceType.activity,
      distanceMeters: 750,
      description: 'Climb the dome for a view over the city.',
    ),
    NearbyPlace(
      id: 'florence-uffizi',
      cityKey: 'florence',
      tripId: _trip,
      stopId: 'florence',
      name: 'Uffizi Gallery',
      type: PlaceType.activity,
      distanceMeters: 1200,
      description: 'Renaissance masterpieces by the Arno.',
    ),
    NearbyPlace(
      id: 'venice-cicchetti',
      cityKey: 'venice',
      tripId: _trip,
      stopId: 'venice',
      name: 'Cantina Do Mori',
      type: PlaceType.food,
      distanceMeters: 600,
      description: 'Historic bacaro serving cicchetti.',
    ),
    NearbyPlace(
      id: 'venice-grand-canal',
      cityKey: 'venice',
      tripId: _trip,
      stopId: 'venice',
      name: 'Grand Canal at sunset',
      type: PlaceType.activity,
      distanceMeters: 1100,
      description: 'Watch the sunset from the Accademia bridge.',
    ),
  ];
}
