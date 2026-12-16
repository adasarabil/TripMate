import 'package:tripmate/models/checklist_item.dart';
import 'package:tripmate/services/in_memory_checklist_service.dart';
import 'package:tripmate/services/service_exception.dart';

/// In-memory [InMemoryChecklistService] for tests that can also fail on
/// purpose: while [readError] is set, every new listener gets it as an
/// error; while [writeError] is set, every write throws it.
class FakeChecklistService extends InMemoryChecklistService {
  FakeChecklistService({super.items});

  /// Starts with the sample Interrail checklist from DemoSeedData.
  FakeChecklistService.seeded() : super.seeded();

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
  Stream<List<ChecklistItem>> watchItems(String tripId) {
    final error = readError;
    return error == null ? super.watchItems(tripId) : Stream.error(error);
  }
}
