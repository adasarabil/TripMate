import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/activity.dart';
import '../models/nearby_place.dart';
import '../models/place_log.dart';
import '../models/place_type.dart';
import '../services/places_service.dart';

export '../models/activity.dart';
export '../models/nearby_place.dart';
export '../models/place_log.dart';
export '../models/place_type.dart';

/// Where a city stop's Discover data is while it comes from Firestore.
enum LoadStatus { loading, ready, error }

/// Holds the Discover data (activities, place logs, nearby places) for the
/// screens.
///
/// With a [PlacesService] the data lives in Firestore: a screen calls
/// [watchStop] for the city stop it shows, and the store keeps a live copy
/// of that stop's documents. Without a service (tests, offline demo) the
/// store starts with the built-in demo data and keeps everything in memory.
class PlacesStore extends ChangeNotifier {
  PlacesStore({PlacesService? service})
    : _service = service,
      _activities = service == null ? List.of(_seedActivities) : [],
      _logs = service == null ? List.of(_seedLogs) : [],
      _nearby = service == null ? List.of(_seedNearby) : [];

  final PlacesService? _service;
  final List<Activity> _activities;
  final List<PlaceLog> _logs;
  final List<NearbyPlace> _nearby;
  var _sequence = 0;

  /// One entry per city stop we are listening to, keyed by [_key].
  final _subscriptions = <String, List<StreamSubscription<Object?>>>{};
  final _statuses = <String, LoadStatus>{};

  static String _key(String tripId, String stopId) => '$tripId/$stopId';

  /// Whether the data for one city stop is still loading, ready or failed.
  /// Without a service everything is already in memory, so always ready.
  LoadStatus statusFor(String tripId, String stopId) {
    if (_service == null) return LoadStatus.ready;
    return _statuses[_key(tripId, stopId)] ?? LoadStatus.loading;
  }

  /// Starts listening to Firestore for one city stop. Safe to call from
  /// build: it does nothing if we already listen to this stop, and it never
  /// calls notifyListeners right away (only when data arrives later).
  void watchStop(String tripId, String stopId) {
    final service = _service;
    final key = _key(tripId, stopId);
    if (service == null || _subscriptions.containsKey(key)) return;

    bool inStop(String t, String s) => t == tripId && s == stopId;

    // The stop is ready once all three collections have answered once.
    final answered = <String>{};
    void onData(String part, void Function() replace) {
      replace();
      answered.add(part);
      if (answered.length == 3) _statuses[key] = LoadStatus.ready;
      notifyListeners();
    }

    void onError(Object error) {
      debugPrint('PlacesStore: loading $key failed: $error');
      _statuses[key] = LoadStatus.error;
      notifyListeners();
    }

    _subscriptions[key] = [
      service
          .watchActivities(tripId, stopId)
          .listen(
            (items) => onData('activities', () {
              _activities
                ..removeWhere((a) => inStop(a.tripId, a.stopId))
                ..addAll(items);
            }),
            onError: onError,
          ),
      service
          .watchLogs(tripId, stopId)
          .listen(
            (items) => onData('logs', () {
              _logs
                ..removeWhere((log) => inStop(log.tripId, log.stopId))
                ..addAll(items);
            }),
            onError: onError,
          ),
      service
          .watchNearby(tripId, stopId)
          .listen(
            (items) => onData('nearby', () {
              _nearby
                ..removeWhere((place) => inStop(place.tripId, place.stopId))
                ..addAll(items);
            }),
            onError: onError,
          ),
    ];
  }

  /// Drops the failed listeners of one city stop and starts again.
  void retryStop(String tripId, String stopId) {
    final key = _key(tripId, stopId);
    for (final subscription in _subscriptions.remove(key) ?? const []) {
      subscription.cancel();
    }
    _statuses.remove(key);
    notifyListeners();
    watchStop(tripId, stopId);
  }

  @override
  void dispose() {
    for (final list in _subscriptions.values) {
      for (final subscription in list) {
        subscription.cancel();
      }
    }
    super.dispose();
  }

  /// Sends a write to Firestore. The change is already in the local lists
  /// so the screen updates at once; if Firestore refuses it, [undo] puts
  /// the lists back the way they were.
  void _write(
    Future<void> Function(PlacesService service) write,
    void Function() undo,
  ) {
    final service = _service;
    if (service == null) return;
    write(service).catchError((Object error) {
      debugPrint('PlacesStore: write failed: $error');
      undo();
      notifyListeners();
    });
  }

  List<Activity> activitiesFor(String tripId, String stopId, DateTime day) {
    return _activities
        .where(
          (a) =>
              a.tripId == tripId &&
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

  String addActivity({
    required String tripId,
    required String stopId,
    required DateTime start,
    required String title,
    String? location,
    String? note,
  }) {
    final id =
        _service?.newActivityId() ??
        _newId('activity', (id) => _activities.any((a) => a.id == id));
    final activity = Activity(
      id: id,
      tripId: tripId,
      stopId: stopId,
      start: start,
      title: title.trim(),
      location: _optional(location),
      note: _optional(note),
    );
    _activities.add(activity);
    notifyListeners();
    _write(
      (service) => service.addActivity(activity),
      () => _activities.removeWhere((a) => a.id == id),
    );
    return id;
  }

  bool removeActivity(String id) {
    final index = _activities.indexWhere((a) => a.id == id);
    if (index == -1) return false;
    final removed = _activities.removeAt(index);
    notifyListeners();
    _write(
      (service) => service.deleteActivity(id),
      () => _activities.insert(index.clamp(0, _activities.length), removed),
    );
    return true;
  }

  List<PlaceLog> logsFor(String tripId, String stopId, {PlaceType? type}) => [
    for (final log in _logs.reversed)
      if (log.tripId == tripId &&
          log.stopId == stopId &&
          (type == null || log.type == type))
        log,
  ];

  PlaceLog? logForPlace(String tripId, String placeId) {
    for (final log in _logs.reversed) {
      if (log.tripId == tripId && log.placeId == placeId) return log;
    }
    return null;
  }

  int logCountForTrips(Set<String> tripIds) =>
      _logs.where((log) => tripIds.contains(log.tripId)).length;

  String addLog({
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
    final id =
        _service?.newLogId() ??
        _newId('log', (id) => _logs.any((log) => log.id == id));
    final log = PlaceLog(
      id: id,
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
    _logs.add(log);
    notifyListeners();
    _write(
      (service) => service.addLog(log),
      () => _logs.removeWhere((other) => other.id == id),
    );
    return id;
  }

  /// Changes an existing log. The trip, author and linked nearby place stay
  /// the same; returns false if there is no log with this [id].
  bool updateLog({
    required String id,
    required String stopId,
    required String name,
    required PlaceType type,
    required int rating,
    String? note,
    String? location,
  }) {
    assert(rating >= 1 && rating <= 5);
    final index = _logs.indexWhere((log) => log.id == id);
    if (index == -1) return false;
    final old = _logs[index];
    final updated = PlaceLog(
      id: id,
      tripId: old.tripId,
      stopId: stopId,
      name: name.trim(),
      type: type,
      rating: rating,
      authorId: old.authorId,
      placeId: old.placeId,
      note: _optional(note),
      location: _optional(location),
      imageUrl: old.imageUrl,
    );
    _logs[index] = updated;
    notifyListeners();
    _write((service) => service.updateLog(updated), () {
      final now = _logs.indexWhere((log) => log.id == id);
      if (now != -1) _logs[now] = old;
    });
    return true;
  }

  bool removeLog(String id) {
    final index = _logs.indexWhere((log) => log.id == id);
    if (index == -1) return false;
    final removed = _logs.removeAt(index);
    notifyListeners();
    _write(
      (service) => service.deleteLog(id),
      () => _logs.insert(index.clamp(0, _logs.length), removed),
    );
    return true;
  }

  List<NearbyPlace> nearbyFor(
    String tripId,
    String stopId, {
    PlaceType? type,
  }) {
    final seen = <String>{};
    return _nearby
        .where(
          (place) =>
              place.tripId == tripId &&
              place.stopId == stopId &&
              (type == null || place.type == type) &&
              seen.add(place.id),
        )
        .toList()
      ..sort((a, b) {
        final byDistance = a.distanceMeters.compareTo(b.distanceMeters);
        return byDistance != 0 ? byDistance : a.id.compareTo(b.id);
      });
  }

  String _newId(String prefix, bool Function(String id) isTaken) {
    String id;
    do {
      id = '$prefix-${++_sequence}';
    } while (isTaken(id));
    return id;
  }

  static String? _optional(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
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
      tripId: _trip,
      stopId: 'rome',
      name: 'Gelateria del Teatro',
      type: PlaceType.food,
      distanceMeters: 350,
      description: 'Artisan gelato in a quiet alley.',
    ),
    NearbyPlace(
      id: 'rome-trevi',
      tripId: _trip,
      stopId: 'rome',
      name: 'Trevi Fountain',
      type: PlaceType.activity,
      distanceMeters: 900,
      description: 'Baroque fountain, best before 8 am.',
    ),
    NearbyPlace(
      id: 'rome-colosseum',
      tripId: _trip,
      stopId: 'rome',
      name: 'Colosseum',
      type: PlaceType.activity,
      distanceMeters: 1400,
      description: 'Ancient amphitheatre with guided tours.',
    ),
    NearbyPlace(
      id: 'rome-da-enzo',
      tripId: _trip,
      stopId: 'rome',
      name: 'Da Enzo al 29',
      type: PlaceType.food,
      distanceMeters: 2800,
      description: 'Roman trattoria in Trastevere.',
    ),
    NearbyPlace(
      id: 'rome-vatican',
      tripId: _trip,
      stopId: 'rome',
      name: 'Vatican Museums',
      type: PlaceType.activity,
      distanceMeters: 3100,
      description: 'Sistine Chapel and papal collections.',
    ),
    NearbyPlace(
      id: 'florence-trattoria',
      tripId: _trip,
      stopId: 'florence',
      name: 'Trattoria Mario',
      type: PlaceType.food,
      distanceMeters: 450,
      description: 'Family-run lunch spot near the market.',
    ),
    NearbyPlace(
      id: 'florence-duomo',
      tripId: _trip,
      stopId: 'florence',
      name: 'Duomo terrace',
      type: PlaceType.activity,
      distanceMeters: 750,
      description: 'Climb the dome for a view over the city.',
    ),
    NearbyPlace(
      id: 'florence-uffizi',
      tripId: _trip,
      stopId: 'florence',
      name: 'Uffizi Gallery',
      type: PlaceType.activity,
      distanceMeters: 1200,
      description: 'Renaissance masterpieces by the Arno.',
    ),
    NearbyPlace(
      id: 'venice-cicchetti',
      tripId: _trip,
      stopId: 'venice',
      name: 'Cantina Do Mori',
      type: PlaceType.food,
      distanceMeters: 600,
      description: 'Historic bacaro serving cicchetti.',
    ),
    NearbyPlace(
      id: 'venice-grand-canal',
      tripId: _trip,
      stopId: 'venice',
      name: 'Grand Canal at sunset',
      type: PlaceType.activity,
      distanceMeters: 1100,
      description: 'Watch the sunset from the Accademia bridge.',
    ),
  ];
}
