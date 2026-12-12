import 'package:tripmate/models/activity.dart';
import 'package:tripmate/models/nearby_place.dart';
import 'package:tripmate/models/place_log.dart';
import 'package:tripmate/services/in_memory_places_service.dart';
import 'package:tripmate/services/service_exception.dart';

/// In-memory [InMemoryPlacesService] for tests that can also fail on
/// purpose: while [readError] is set, every read emits or throws it; while
/// [writeError] is set, every write throws it.
class FakePlacesService extends InMemoryPlacesService {
  FakePlacesService({super.activities, super.logs, super.nearby});

  /// Starts with the sample Interrail trip data and DemoSeedData catalog.
  FakePlacesService.seeded() : super.seeded();

  DataServiceException? readError;
  DataServiceException? writeError;

  @override
  void beforeWrite() {
    final error = writeError;
    if (error != null) throw error;
  }

  @override
  Stream<List<Activity>> watchActivities(String tripId) {
    final error = readError;
    return error == null ? super.watchActivities(tripId) : Stream.error(error);
  }

  @override
  Stream<List<PlaceLog>> watchPlaceLogs(String tripId) {
    final error = readError;
    return error == null ? super.watchPlaceLogs(tripId) : Stream.error(error);
  }

  @override
  Future<List<NearbyPlace>> fetchNearbyForCity(String cityKey) async {
    final error = readError;
    if (error != null) throw error;
    return super.fetchNearbyForCity(cityKey);
  }
}
