import 'package:tripmate/data/demo_seed_data.dart';
import 'package:tripmate/models/group.dart';
import 'package:tripmate/services/in_memory_group_service.dart';

/// In-memory group service for tests that can count writes and fail on
/// purpose.
class FakeGroupService extends InMemoryGroupService {
  FakeGroupService({super.groups, super.tripMemberIds, super.activity});

  /// The sample groups, trips and activity used across the app's demo data.
  factory FakeGroupService.seeded() => FakeGroupService(
    groups: DemoSeedData.groups.map(Group.fromMap),
    tripMemberIds: InMemoryGroupService.seededTripMemberIds(),
    activity: InMemoryGroupService.seededActivity(),
  );

  /// When set, every call throws it (streams emit it as an error).
  Object? error;

  /// When set, only adding activity entries throws it.
  Object? activityError;

  /// Number of write calls that reached the fake.
  int writeCount = 0;

  @override
  void beforeRead() {
    if (error != null) throw error!;
  }

  @override
  void beforeWrite() {
    writeCount++;
    beforeRead();
  }

  @override
  void beforeActivityWrite() {
    if (activityError != null) throw activityError!;
    beforeRead();
  }
}
