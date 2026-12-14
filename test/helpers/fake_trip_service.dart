import 'package:tripmate/models/transport_option.dart';
import 'package:tripmate/models/trip.dart';
import 'package:tripmate/services/in_memory_trip_service.dart';
import 'package:tripmate/services/service_exception.dart';

/// In-memory [InMemoryTripService] for tests that can also fail on purpose:
/// while [readError] is set, every read emits or throws it; while
/// [writeError] is set, every write throws it.
///
/// One instance plays the role of the database, so a second `TripStore`
/// bound to the same fake sees what the first one saved, like an app that
/// was closed and opened again.
class FakeTripService extends InMemoryTripService {
  FakeTripService({super.trips, super.options});

  /// Starts with the sample trips and transport options.
  FakeTripService.seeded() : super.seeded();

  DataServiceException? readError;
  DataServiceException? writeError;

  /// Number of writes that reached the fake, including failed ones.
  var writeCount = 0;

  @override
  void beforeRead() {
    final error = readError;
    if (error != null) throw error;
  }

  @override
  void beforeWrite() {
    writeCount++;
    final error = writeError;
    if (error != null) throw error;
  }

  @override
  Stream<List<Trip>> watchTripsForUser(String userId) {
    final error = readError;
    return error == null
        ? super.watchTripsForUser(userId)
        : Stream.error(error);
  }

  @override
  Stream<List<TransportOption>> watchTransportOptions(String tripId) {
    final error = readError;
    return error == null
        ? super.watchTransportOptions(tripId)
        : Stream.error(error);
  }
}
