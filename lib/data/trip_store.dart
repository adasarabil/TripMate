import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/models.dart';
import '../services/in_memory_trip_service.dart';
import '../services/service_exception.dart';
import '../services/trip_service.dart';

export '../models/transport_option.dart';

/// Trips of the signed-in user with their city stops and transport options,
/// kept in sync with a [TripService].
///
/// - [bindUser] listens to the trips the user is a member of.
/// - [bindTripTransport] listens to the transport options of one trip.
///
/// Both bind methods return early when nothing changed and must be called
/// from `initState` or a post-frame callback, never from `build`. Writes
/// update the local lists right away (write-through), and the live listeners
/// then keep every screen in sync. A failed write throws a
/// [DataServiceException] and leaves the local lists as they were.
///
/// Without a [service] the store uses an in-memory copy of the sample trips,
/// binds itself to [demoUserId] and listens to the transport options of
/// every trip, so the app keeps working until the Firestore service and the
/// signed-in user are passed in.
class TripStore extends ChangeNotifier {
  TripStore({TripService? service, DateTime Function()? now})
    : _service = service ?? InMemoryTripService.seeded(),
      _demoMode = service == null,
      _now = now ?? (service == null ? _demoNow : DateTime.now) {
    if (_demoMode) bindUser(demoUserId);
  }

  /// User the in-memory sample data is shown for.
  static const demoUserId = 'ada';

  /// Fixed day the sample trips are shown on: the Interrail trip is
  /// upcoming and the Balkan tour is in the past.
  static DateTime _demoNow() => DateTime(2027, 7);

  final TripService _service;
  final bool _demoMode;
  final DateTime Function() _now;

  StreamSubscription<List<Trip>>? _tripsSubscription;
  String? _userId;
  List<Trip> _trips = const [];
  bool _isLoading = false;
  String? _errorMessage;
  final _transport = <String, _OptionsFeed>{};
  var _disposed = false;

  // ------------------------------------------------------------- State

  /// ID of the user whose trips are listed, or null before [bindUser].
  String? get currentUserId => _userId;

  /// True until the first list of trips arrives after [bindUser].
  bool get isLoading => _isLoading;

  /// Message of the last failed trips load, or null.
  String? get errorMessage => _errorMessage;

  /// Trips of the current user, sorted by start day.
  List<Trip> get trips => _trips;

  /// Today's date without the time, used to split upcoming and past trips.
  DateTime get today => _dateOnly(_now());

  bool isTransportLoading(String tripId) =>
      _transport[tripId]?.isLoading ?? true;

  String? transportError(String tripId) => _transport[tripId]?.error;

  // ----------------------------------------------------------- Binding

  /// Listens to the trips of [uid]; null stops listening and forgets them.
  /// Calling it again for the same user does nothing.
  void bindUser(String? uid) {
    if (uid == _userId) return;
    if (uid == null) {
      clear();
      return;
    }
    _cancelAll();
    _transport.clear();
    _userId = uid;
    _trips = const [];
    _listenTrips(uid);
    _notify();
  }

  /// Listens to the transport options of [tripId]. Calling it again for the
  /// same trip does nothing.
  void bindTripTransport(String tripId) {
    if (_transport.containsKey(tripId)) return;
    _transport[tripId] = _listenOptions(tripId);
  }

  /// Loads the trips again after an error.
  void retryTrips() {
    final uid = _userId;
    if (uid == null) return;
    _tripsSubscription?.cancel();
    _listenTrips(uid);
    _notify();
  }

  /// Loads the transport options of [tripId] again after an error.
  void retryTransport(String tripId) {
    _transport.remove(tripId)?.cancel();
    bindTripTransport(tripId);
    _notify();
  }

  /// Stops all listeners and forgets all data, for example after logout.
  void clear() {
    _cancelAll();
    _transport.clear();
    _userId = null;
    _trips = const [];
    _isLoading = false;
    _errorMessage = null;
    _notify();
  }

  // ------------------------------------------------------------- Trips

  Trip? byId(String id) {
    for (final trip in _trips) {
      if (trip.id == id) return trip;
    }
    return null;
  }

  /// Saves a new trip without stops and returns its ID. [memberIds] should
  /// be the members of the trip's group; the current user is always added.
  Future<String> addTrip({
    required String title,
    required String groupId,
    required DateTime start,
    required DateTime end,
    required String currencyCode,
    List<String> memberIds = const [],
    String? coverAsset,
  }) async {
    final owner = _userId ?? '';
    final members = {if (owner.isNotEmpty) owner, ...memberIds}.toList();
    final draft = Trip(
      id: '',
      title: title.trim(),
      groupId: groupId,
      ownerId: owner,
      memberIds: members,
      start: _dateOnly(start),
      end: _dateOnly(end),
      currencyCode: currencyCode,
      stops: const [],
      coverAsset: coverAsset,
      createdAt: _now().toUtc(),
    );
    final id = await _service.createTrip(draft);
    _putTrip(draft.copyWith(id: id));
    return id;
  }

  /// Saves the edited [trip].
  Future<void> updateTrip(Trip trip) async {
    await _service.updateTrip(trip);
    _putTrip(trip);
  }

  /// Sets the trip's spending target in minor units of its currency, or
  /// removes it when [budgetMinor] is null.
  Future<void> setBudget(String tripId, int? budgetMinor) async {
    if (budgetMinor != null && budgetMinor <= 0) {
      throw ArgumentError.value(budgetMinor, 'budgetMinor', 'must be > 0');
    }
    final trip = byId(tripId);
    if (trip == null || trip.budgetMinor == budgetMinor) return;
    await updateTrip(
      budgetMinor == null
          ? trip.copyWith(clearBudget: true)
          : trip.copyWith(budgetMinor: budgetMinor),
    );
  }

  /// Deletes the trip with everything under it. Returns false if it is not
  /// in the store.
  Future<bool> removeTrip(String id) async {
    if (byId(id) == null) return false;
    await _service.deleteTrip(id);
    _trips = List.unmodifiable(_trips.where((trip) => trip.id != id));
    _transport.remove(id)?.cancel();
    _notify();
    return true;
  }

  // ------------------------------------------------------------- Stops

  CityStop? stopById(String tripId, String stopId) {
    final trip = byId(tripId);
    if (trip == null) return null;
    for (final stop in trip.stops) {
      if (stop.id == stopId) return stop;
    }
    return null;
  }

  /// Updates the stop with [stopId], or appends a new stop when [stopId] is
  /// null. Returns the saved stop ID, or null if the trip or stop is gone.
  Future<String?> saveStop(
    String tripId, {
    String? stopId,
    required String name,
    required DateTime arrival,
    required DateTime departure,
    required String hotelName,
    required String hotelAddress,
  }) async {
    final trip = byId(tripId);
    if (trip == null) return null;
    final stops = List.of(trip.stops);

    final id = stopId ?? _service.generateId();
    final index = stopId == null ? -1 : stops.indexWhere((s) => s.id == stopId);
    if (stopId != null && index < 0) return null;
    final old = index < 0 ? null : stops[index];
    var stop = CityStop(
      id: id,
      name: name.trim(),
      arrival: _dateOnly(arrival),
      departure: _dateOnly(departure),
      hotelName: hotelName.trim(),
      hotelAddress: hotelAddress.trim(),
    );
    // The map location still fits while the city and address are the same.
    if (old != null &&
        old.hasLocation &&
        old.name == stop.name &&
        old.hotelAddress == stop.hotelAddress) {
      stop = stop.copyWith(latitude: old.latitude, longitude: old.longitude);
    }
    if (old == null) {
      stops.add(stop);
    } else {
      stops[index] = stop;
    }
    await _service.saveStops(tripId, stops);
    _putStops(tripId, stops);
    return id;
  }

  /// Saves map locations found for stops of [tripId], keyed by stop ID, so
  /// the map does not have to look them up again. Stops that are gone or
  /// already have a location are left as they are.
  Future<void> saveStopLocations(
    String tripId,
    Map<String, ({double latitude, double longitude})> locations,
  ) async {
    final trip = byId(tripId);
    if (trip == null) return;
    var changed = false;
    final stops = <CityStop>[];
    for (final stop in trip.stops) {
      final found = locations[stop.id];
      if (found == null || stop.hasLocation) {
        stops.add(stop);
        continue;
      }
      changed = true;
      stops.add(
        stop.copyWith(latitude: found.latitude, longitude: found.longitude),
      );
    }
    if (!changed) return;
    await _service.saveStops(tripId, stops);
    _putStops(tripId, stops);
  }

  /// Removes a stop and every transport option that starts or ends there.
  /// Returns false if the trip or stop is gone.
  Future<bool> removeStop(String tripId, String stopId) async {
    final trip = byId(tripId);
    if (trip == null) return false;
    final stops = List.of(trip.stops);
    final lengthBefore = stops.length;
    stops.removeWhere((stop) => stop.id == stopId);
    if (stops.length == lengthBefore) return false;

    await _service.removeStopAndTransports(tripId, stops, stopId);
    _transport[tripId]?.drop(
      (option) => option.fromStopId == stopId || option.toStopId == stopId,
    );
    _putStops(tripId, stops);
    return true;
  }

  /// Moves the stop at [from] so it ends up at index [to] of the new order.
  /// Stop dates are kept as they are; the user edits them explicitly.
  ///
  /// The new order shows right away so a dragged stop does not jump back;
  /// if saving fails the old order returns and the error is rethrown.
  Future<void> moveStop(String tripId, int from, int to) async {
    final trip = byId(tripId);
    if (trip == null) return;
    final stops = List.of(trip.stops);
    if (from < 0 || from >= stops.length || to < 0 || to >= stops.length) {
      return;
    }
    if (from == to) return;
    stops.insert(to, stops.removeAt(from));
    _putStops(tripId, stops);
    try {
      await _service.saveStops(tripId, stops);
    } catch (_) {
      if (byId(tripId) != null) _putStops(tripId, trip.stops);
      rethrow;
    }
  }

  // --------------------------------------------------------- Transport

  /// Options of one directed leg in the order they were added.
  List<TransportOption> optionsForLeg(
    String tripId,
    String fromStopId,
    String toStopId,
  ) => List.unmodifiable(
    _optionsOf(tripId)
        .where((option) => option.isFor(tripId, fromStopId, toStopId)),
  );

  /// The lowest-priced option of the leg. Ties keep the earlier option.
  TransportOption? cheapestForLeg(
    String tripId,
    String fromStopId,
    String toStopId,
  ) {
    TransportOption? cheapest;
    for (final option in _optionsOf(tripId)) {
      if (!option.isFor(tripId, fromStopId, toStopId)) continue;
      if (cheapest == null || option.priceMinor < cheapest.priceMinor) {
        cheapest = option;
      }
    }
    return cheapest;
  }

  /// Neighbouring stop pairs of the current route order.
  List<RouteLeg> legsOf(String tripId) {
    final trip = byId(tripId);
    if (trip == null) return const [];
    return [
      for (var i = 0; i + 1 < trip.stops.length; i++)
        RouteLeg(
          index: i,
          from: trip.stops[i],
          to: trip.stops[i + 1],
          cheapest: cheapestForLeg(
            tripId,
            trip.stops[i].id,
            trip.stops[i + 1].id,
          ),
        ),
    ];
  }

  /// The leg from [fromStopId] to [toStopId], or null if they are no longer
  /// neighbours in that direction.
  RouteLeg? legFor(String tripId, String fromStopId, String toStopId) {
    for (final leg in legsOf(tripId)) {
      if (leg.from.id == fromStopId && leg.to.id == toStopId) return leg;
    }
    return null;
  }

  RouteCostSummary routeSummary(String tripId) {
    final legs = legsOf(tripId);
    var total = 0;
    var missing = 0;
    for (final leg in legs) {
      final cheapest = leg.cheapest;
      if (cheapest == null) {
        missing++;
      } else {
        total += cheapest.priceMinor;
      }
    }
    return RouteCostSummary(
      totalMinor: total,
      legCount: legs.length,
      missingLegCount: missing,
    );
  }

  /// Saves a new option for an existing leg and returns its ID, or null when
  /// the stops are no longer neighbours or the values are not positive.
  Future<String?> addTransportOption({
    required String tripId,
    required String fromStopId,
    required String toStopId,
    required TransportMode mode,
    required String company,
    required int priceMinor,
    required int durationMinutes,
    required DateTime departure,
  }) async {
    if (legFor(tripId, fromStopId, toStopId) == null) return null;
    if (priceMinor <= 0 || durationMinutes <= 0) return null;
    bindTripTransport(tripId);
    final draft = TransportOption(
      id: '',
      tripId: tripId,
      fromStopId: fromStopId,
      toStopId: toStopId,
      mode: mode,
      company: company.trim(),
      priceMinor: priceMinor,
      durationMinutes: durationMinutes,
      departure: departure,
    );
    final id = await _service.addTransportOption(draft);
    _transport[tripId]?.put(draft.copyWith(id: id));
    _notify();
    return id;
  }

  /// Deletes the option. Returns false if it is not in the store.
  Future<bool> removeTransportOption(String optionId) async {
    TransportOption? option;
    for (final feed in _transport.values) {
      for (final item in feed.items ?? const <TransportOption>[]) {
        if (item.id == optionId) option = item;
      }
    }
    if (option == null) return false;
    await _service.deleteTransportOption(option.tripId, optionId);
    _transport[option.tripId]?.drop((o) => o.id == optionId);
    _notify();
    return true;
  }

  // ----------------------------------------------------------- Helpers

  void _listenTrips(String uid) {
    _isLoading = true;
    _errorMessage = null;
    _tripsSubscription = _service
        .watchTripsForUser(uid)
        .listen(
          (trips) {
            _trips = List.unmodifiable(trips);
            _isLoading = false;
            _errorMessage = null;
            if (_demoMode) {
              for (final trip in trips) {
                bindTripTransport(trip.id);
              }
            }
            _notify();
          },
          onError: (Object error) {
            _isLoading = false;
            _errorMessage = _messageFor(error, 'Could not load trips.');
            _notify();
          },
        );
  }

  _OptionsFeed _listenOptions(String tripId) {
    final feed = _OptionsFeed();
    feed.subscription = _service
        .watchTransportOptions(tripId)
        .listen(
          (items) {
            feed.items = List.unmodifiable(items);
            feed.error = null;
            _notify();
          },
          onError: (Object error) {
            feed.error = _messageFor(
              error,
              'Could not load transport options.',
            );
            _notify();
          },
        );
    return feed;
  }

  List<TransportOption> _optionsOf(String tripId) =>
      _transport[tripId]?.items ?? const [];

  /// Adds [trip], or replaces the trip with the same ID, keeping the order.
  void _putTrip(Trip trip) {
    final list = List.of(_trips);
    final index = list.indexWhere((t) => t.id == trip.id);
    if (index == -1) {
      list.add(trip);
    } else {
      list[index] = trip;
    }
    _trips = List.unmodifiable(sortTrips(list));
    _notify();
  }

  void _putStops(String tripId, List<CityStop> stops) {
    final trip = byId(tripId);
    if (trip != null) _putTrip(trip.copyWith(stops: stops));
  }

  void _cancelAll() {
    _tripsSubscription?.cancel();
    _tripsSubscription = null;
    for (final feed in _transport.values) {
      feed.cancel();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  static String _messageFor(Object error, String fallback) =>
      error is DataServiceException ? error.message : fallback;

  static DateTime _dateOnly(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  @override
  void dispose() {
    _disposed = true;
    _cancelAll();
    super.dispose();
  }
}

/// Live transport options of one trip, null until the first list arrives.
class _OptionsFeed {
  List<TransportOption>? items;
  String? error;
  StreamSubscription<List<TransportOption>>? subscription;

  bool get isLoading => items == null && error == null;

  /// Adds [option], or replaces the option with the same ID.
  void put(TransportOption option) {
    final list = List.of(items ?? const <TransportOption>[]);
    final index = list.indexWhere((o) => o.id == option.id);
    if (index == -1) {
      list.add(option);
    } else {
      list[index] = option;
    }
    items = List.unmodifiable(list);
  }

  void drop(bool Function(TransportOption) test) {
    items = List.unmodifiable(
      (items ?? const <TransportOption>[]).where((o) => !test(o)),
    );
  }

  void cancel() => subscription?.cancel();
}
