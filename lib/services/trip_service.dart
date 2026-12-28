import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/city_stop.dart';
import '../models/transport_option.dart';
import '../models/trip.dart';
import 'firestore_offline.dart';
import 'service_exception.dart';

/// Reads and writes trips, their city stops and their transport options.
///
/// Collections:
/// - `trips/{tripId}`: one trip; its city stops are stored in route order in
///   the `stops` array and `memberIds` lists the users who can see it.
/// - `trips/{tripId}/transport_options/{optionId}`: saved ways to travel one
///   leg of the route.
/// - `groups/{groupId}.tripIds`: kept in step when a trip is created or
///   deleted, so the group can reach its trips without a query.
///
/// The Firestore implementation and the in-memory version both build on
/// this interface, so `TripStore` does not depend on Firestore directly.
abstract interface class TripService {
  /// A new unique document ID, also used for new [CityStop.id] values.
  String generateId();

  /// Emits the trips that list [userId] in `memberIds` whenever they
  /// change, sorted by start day.
  Stream<List<Trip>> watchTripsForUser(String userId);

  /// Loads one trip, or null if it does not exist.
  Future<Trip?> getTrip(String tripId);

  /// Saves a new trip, adds it to its group's `tripIds` and returns the ID
  /// of the stored document. An empty [Trip.id] gets a generated ID.
  Future<String> createTrip(Trip trip);

  /// Replaces the stored trip that has the same [Trip.id].
  Future<void> updateTrip(Trip trip);

  /// Deletes the trip with everything stored under it (transport options,
  /// activities, place logs, expenses and settlement state) and removes it
  /// from its group's `tripIds`.
  Future<void> deleteTrip(String tripId);

  /// Stores [stops] as the full route of the trip, in this order. Used to
  /// add, edit and reorder city stops in one update.
  Future<void> saveStops(String tripId, List<CityStop> stops);

  /// Stores [remainingStops] as the route and deletes every transport option
  /// that starts or ends at [removedStopId], in one batch.
  Future<void> removeStopAndTransports(
    String tripId,
    List<CityStop> remainingStops,
    String removedStopId,
  );

  /// Emits all transport options of one trip whenever they change.
  Stream<List<TransportOption>> watchTransportOptions(String tripId);

  /// Saves a new option and returns the ID of the stored document.
  Future<String> addTransportOption(TransportOption option);

  Future<void> deleteTransportOption(String tripId, String optionId);
}

/// [TripService] backed by Cloud Firestore.
class FirestoreTripService implements TripService {
  FirestoreTripService({this._firestore});

  final FirebaseFirestore? _firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  /// Collections stored under `trips/{tripId}` that [deleteTrip] clears.
  static const tripSubcollections = [
    'transport_options',
    'activities',
    'place_logs',
    'expenses',
    'settlement_state',
  ];

  /// Firestore allows 500 writes per batch; stay below it.
  static const _batchLimit = 450;

  CollectionReference<Map<String, dynamic>> get _trips =>
      _db.collection('trips');

  CollectionReference<Map<String, dynamic>> _options(String tripId) =>
      _trips.doc(tripId).collection('transport_options');

  DocumentReference<Map<String, dynamic>> _group(String groupId) =>
      _db.collection('groups').doc(groupId);

  @override
  String generateId() => _trips.doc().id;

  @override
  Stream<List<Trip>> watchTripsForUser(String userId) => _trips
      .where('memberIds', arrayContains: userId)
      .snapshots()
      .map(
        (snapshot) => sortTrips([
          for (final doc in snapshot.docs) Trip.fromMap(doc.data(), id: doc.id),
        ]),
      )
      .handleError(
        (Object error) => throw mapFirestoreException(
          error,
          fallback: 'Could not load trips.',
        ),
      );

  @override
  Future<Trip?> getTrip(String tripId) =>
      _guard('Could not load the trip.', () async {
        final doc = await _trips.doc(tripId).get();
        final data = doc.data();
        return data == null ? null : Trip.fromMap(data, id: doc.id);
      });

  @override
  Future<String> createTrip(Trip trip) =>
      _guard('Could not create the trip.', () async {
        final ref = trip.id.isEmpty ? _trips.doc() : _trips.doc(trip.id);
        final batch = _db.batch()..set(ref, trip.copyWith(id: ref.id).toMap());
        if (trip.groupId.isNotEmpty) {
          batch.update(_group(trip.groupId), {
            'tripIds': FieldValue.arrayUnion([ref.id]),
          });
        }
        await sendOrQueue(batch.commit());
        return ref.id;
      });

  @override
  Future<void> updateTrip(Trip trip) => _guard(
    'Could not update the trip.',
    () => sendOrQueue(_trips.doc(trip.id).set(trip.toMap())),
  );

  @override
  Future<void> deleteTrip(String tripId) =>
      _guard('Could not delete the trip.', () async {
        final tripRef = _trips.doc(tripId);
        // Read from the server: the cache may not hold every record under the
        // trip, and those would be left behind.
        const server = GetOptions(source: Source.server);
        final tripDoc = await requireServer(() => tripRef.get(server));

        // Children first, so nothing is left behind without its trip.
        final children = <DocumentReference<Map<String, dynamic>>>[];
        for (final name in tripSubcollections) {
          final snapshot = await requireServer(
            () => tripRef.collection(name).get(server),
          );
          children.addAll(snapshot.docs.map((doc) => doc.reference));
        }
        for (var i = 0; i < children.length; i += _batchLimit) {
          final batch = _db.batch();
          for (final ref in children.skip(i).take(_batchLimit)) {
            batch.delete(ref);
          }
          await sendOrQueue(batch.commit());
        }

        final batch = _db.batch()..delete(tripRef);
        final groupId = tripDoc.data()?['groupId'];
        if (groupId is String && groupId.isNotEmpty) {
          batch.update(_group(groupId), {
            'tripIds': FieldValue.arrayRemove([tripId]),
          });
        }
        await sendOrQueue(batch.commit());
      });

  @override
  Future<void> saveStops(String tripId, List<CityStop> stops) => _guard(
    'Could not save the route.',
    () => sendOrQueue(
      _trips.doc(tripId).update({'stops': _stopMaps(stops)}),
    ),
  );

  @override
  Future<void> removeStopAndTransports(
    String tripId,
    List<CityStop> remainingStops,
    String removedStopId,
  ) => _guard('Could not remove the city stop.', () async {
    // Two single-field queries, so no composite index is needed.
    final from = await _options(tripId)
        .where('fromStopId', isEqualTo: removedStopId)
        .get();
    final to = await _options(tripId)
        .where('toStopId', isEqualTo: removedStopId)
        .get();
    final refs = {
      for (final doc in [...from.docs, ...to.docs])
        doc.reference.path: doc.reference,
    }.values.toList();

    // Options beyond one batch go first; the last batch also saves the route.
    var start = 0;
    while (refs.length - start > _batchLimit) {
      final batch = _db.batch();
      for (final ref in refs.skip(start).take(_batchLimit)) {
        batch.delete(ref);
      }
      await sendOrQueue(batch.commit());
      start += _batchLimit;
    }
    final batch = _db.batch();
    for (final ref in refs.skip(start)) {
      batch.delete(ref);
    }
    batch.update(_trips.doc(tripId), {'stops': _stopMaps(remainingStops)});
    await sendOrQueue(batch.commit());
  });

  @override
  Stream<List<TransportOption>> watchTransportOptions(String tripId) =>
      _options(tripId)
          .snapshots()
          .map(
            (snapshot) => [
              for (final doc in snapshot.docs)
                TransportOption.fromMap(doc.data(), id: doc.id),
            ]..sort(compareOptions),
          )
          .handleError(
            (Object error) => throw mapFirestoreException(
              error,
              fallback: 'Could not load transport options.',
            ),
          );

  @override
  Future<String> addTransportOption(TransportOption option) =>
      _guard('Could not save the transport option.', () async {
        final ref = _options(option.tripId).doc();
        await sendOrQueue(ref.set(option.copyWith(id: ref.id).toMap()));
        return ref.id;
      });

  @override
  Future<void> deleteTransportOption(String tripId, String optionId) => _guard(
    'Could not delete the transport option.',
    () => sendOrQueue(_options(tripId).doc(optionId).delete()),
  );

  static List<Map<String, dynamic>> _stopMaps(List<CityStop> stops) => [
    for (final stop in stops) stop.toMap(),
  ];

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

/// Trips sorted by start day, then by ID so equal days keep a stable order.
List<Trip> sortTrips(List<Trip> trips) => trips
  ..sort((a, b) {
    final byStart = a.start.compareTo(b.start);
    return byStart != 0 ? byStart : a.id.compareTo(b.id);
  });

/// Firestore returns documents in ID order, which for auto-IDs is random, so
/// options are listed by departure time, then by ID.
int compareOptions(TransportOption a, TransportOption b) {
  final byDeparture = a.departure.compareTo(b.departure);
  return byDeparture != 0 ? byDeparture : a.id.compareTo(b.id);
}
