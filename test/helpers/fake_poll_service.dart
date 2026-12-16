import 'package:tripmate/models/trip_poll.dart';
import 'package:tripmate/services/in_memory_poll_service.dart';
import 'package:tripmate/services/service_exception.dart';

/// In-memory [InMemoryPollService] for tests that can also fail on purpose:
/// while [readError] is set, every new listener gets it as an error; while
/// [writeError] is set, every write throws it.
class FakePollService extends InMemoryPollService {
  FakePollService({super.polls});

  /// Starts with the sample Interrail polls from DemoSeedData.
  FakePollService.seeded() : super.seeded();

  DataServiceException? readError;
  DataServiceException? writeError;

  /// Number of write calls, including the ones that failed.
  var writeCount = 0;

  @override
  void beforeWrite() {
    writeCount++;
    final error = writeError;
    if (error != null) throw error;
  }

  @override
  Stream<List<TripPoll>> watchPolls(String tripId) {
    final error = readError;
    return error == null ? super.watchPolls(tripId) : Stream.error(error);
  }
}
