import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/demo_fixtures.dart';
import '../models/city_stop.dart';
import '../models/transport_option.dart';
import '../models/trip.dart';
import 'trip_service.dart';

/// [TripService] that keeps trips and transport options in memory.
///
/// Used when no Firestore service is passed to `TripStore`, so the app runs
/// without Firebase; tests use the `FakeTripService` subclass. Changes are
/// sent to listeners right away; the first list of a new listener arrives in
/// a microtask, so a screen can start listening while it builds.
///
/// Groups live in their own service, so unlike Firestore this version does
/// not update a group's `tripIds`.
class InMemoryTripService implements TripService {
  InMemoryTripService({
    List<Trip> trips = const [],
    List<TransportOption> options = const [],
  }) : _trips = List.of(trips),
       _options = List.of(options);

  /// Starts with the sample trips, each shared with the members of its
  /// sample group, and their sample transport options.
  InMemoryTripService.seeded() : this(trips: seedTrips, options: seedOptions);

  final List<Trip> _trips;
  final List<TransportOption> _options;
  final _tripChanges = StreamController<void>.broadcast(sync: true);
  final _optionChanges = StreamController<void>.broadcast(sync: true);
  var _sequence = 0;

  /// Number of trips and options currently stored, for tests.
  int get storedTripCount => _trips.length;
  int get storedOptionCount => _options.length;

  @override
  String generateId() =>
      _newId('id', (id) => _trips.any((t) => t.id == id || _hasStop(t, id)));

  @override
  Stream<List<Trip>> watchTripsForUser(String userId) => _watch(
    _tripChanges,
    () => List.unmodifiable(
      sortTrips(_trips.where((t) => t.memberIds.contains(userId)).toList()),
    ),
  );

  @override
  Future<Trip?> getTrip(String tripId) async {
    beforeRead();
    final index = _tripIndex(tripId);
    return index == -1 ? null : _trips[index];
  }

  @override
  Future<String> createTrip(Trip trip) async {
    beforeWrite();
    final id = trip.id.isEmpty
        ? _newId('trip', (id) => _tripIndex(id) != -1)
        : trip.id;
    _trips.add(trip.copyWith(id: id));
    _emit(_tripChanges);
    return id;
  }

  @override
  Future<void> updateTrip(Trip trip) async {
    beforeWrite();
    final index = _tripIndex(trip.id);
    if (index == -1) return;
    _trips[index] = trip;
    _emit(_tripChanges);
  }

  @override
  Future<void> deleteTrip(String tripId) async {
    beforeWrite();
    _options.removeWhere((option) => option.tripId == tripId);
    _trips.removeWhere((trip) => trip.id == tripId);
    _emit(_optionChanges);
    _emit(_tripChanges);
  }

  @override
  Future<void> saveStops(String tripId, List<CityStop> stops) async {
    beforeWrite();
    final index = _tripIndex(tripId);
    if (index == -1) return;
    _trips[index] = _trips[index].copyWith(stops: stops);
    _emit(_tripChanges);
  }

  @override
  Future<void> removeStopAndTransports(
    String tripId,
    List<CityStop> remainingStops,
    String removedStopId,
  ) async {
    beforeWrite();
    _options.removeWhere(
      (option) =>
          option.tripId == tripId &&
          (option.fromStopId == removedStopId ||
              option.toStopId == removedStopId),
    );
    final index = _tripIndex(tripId);
    if (index != -1) {
      _trips[index] = _trips[index].copyWith(stops: remainingStops);
    }
    _emit(_optionChanges);
    _emit(_tripChanges);
  }

  @override
  Stream<List<TransportOption>> watchTransportOptions(String tripId) => _watch(
    _optionChanges,
    () => List.unmodifiable(_options.where((o) => o.tripId == tripId)),
  );

  @override
  Future<String> addTransportOption(TransportOption option) async {
    beforeWrite();
    final id = _newId('option', (id) => _options.any((o) => o.id == id));
    _options.add(option.copyWith(id: id));
    _emit(_optionChanges);
    return id;
  }

  @override
  Future<void> deleteTransportOption(String tripId, String optionId) async {
    beforeWrite();
    _options.removeWhere((o) => o.tripId == tripId && o.id == optionId);
    _emit(_optionChanges);
  }

  /// Called before every one-off read; test subclasses override it to fail
  /// on purpose.
  @protected
  void beforeRead() {}

  /// Called before every write; test subclasses override it to fail on
  /// purpose.
  @protected
  void beforeWrite() {}

  /// Closes the change streams; call from `tearDown` when needed.
  Future<void> dispose() async {
    await _tripChanges.close();
    await _optionChanges.close();
  }

  int _tripIndex(String id) => _trips.indexWhere((t) => t.id == id);

  static bool _hasStop(Trip trip, String id) =>
      trip.stops.any((stop) => stop.id == id);

  void _emit(StreamController<void> controller) {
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

  /// The sample trips, shared with the members of their sample group.
  static final seedTrips = List<Trip>.unmodifiable([
    for (final trip in DemoFixtures.trips)
      trip.copyWith(
        ownerId: 'ada',
        memberIds: [
          for (final group in DemoFixtures.groups)
            if (group.id == trip.groupId) ...group.memberIds,
        ],
      ),
  ]);

  // Kept on the 2026 demo fixture dates, like the sample activities.
  static final seedOptions = List<TransportOption>.unmodifiable([
    TransportOption(
      id: 'rome-florence-bus',
      tripId: 'interrail-summer',
      fromStopId: 'rome',
      toStopId: 'florence',
      mode: TransportMode.bus,
      company: 'FlixBus',
      priceMinor: 1900,
      durationMinutes: 195,
      departure: DateTime(2026, 7, 14, 8, 30),
    ),
    TransportOption(
      id: 'rome-florence-train',
      tripId: 'interrail-summer',
      fromStopId: 'rome',
      toStopId: 'florence',
      mode: TransportMode.train,
      company: 'Italo',
      priceMinor: 2900,
      durationMinutes: 95,
      departure: DateTime(2026, 7, 14, 9, 10),
    ),
    TransportOption(
      id: 'rome-florence-flight',
      tripId: 'interrail-summer',
      fromStopId: 'rome',
      toStopId: 'florence',
      mode: TransportMode.flight,
      company: 'ITA Airways',
      priceMinor: 7400,
      durationMinutes: 65,
      departure: DateTime(2026, 7, 14, 11, 45),
    ),
    TransportOption(
      id: 'florence-venice-train',
      tripId: 'interrail-summer',
      fromStopId: 'florence',
      toStopId: 'venice',
      mode: TransportMode.train,
      company: 'Trenitalia Regionale',
      priceMinor: 1200,
      durationMinutes: 125,
      departure: DateTime(2026, 7, 16, 10, 5),
    ),
    TransportOption(
      id: 'florence-venice-bus',
      tripId: 'interrail-summer',
      fromStopId: 'florence',
      toStopId: 'venice',
      mode: TransportMode.bus,
      company: 'FlixBus',
      priceMinor: 1500,
      durationMinutes: 180,
      departure: DateTime(2026, 7, 16, 9, 0),
    ),
    TransportOption(
      id: 'izmir-cesme-bus',
      tripId: 'weekend-in-izmir',
      fromStopId: 'izmir',
      toStopId: 'cesme',
      mode: TransportMode.bus,
      company: 'Çeşme Seyahat',
      priceMinor: 25000,
      durationMinutes: 75,
      departure: DateTime(2026, 10, 4, 10, 0),
    ),
    TransportOption(
      id: 'sarajevo-mostar-train',
      tripId: 'balkan-tour',
      fromStopId: 'sarajevo',
      toStopId: 'mostar',
      mode: TransportMode.train,
      company: 'ŽFBH',
      priceMinor: 800,
      durationMinutes: 125,
      departure: DateTime(2026, 4, 12, 7, 15),
    ),
  ]);
}
