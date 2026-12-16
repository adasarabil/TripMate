import 'package:tripmate/services/connection_service.dart';

/// [ConnectionService] for tests; flip it with [setOnline].
class FakeConnectionService extends InMemoryConnectionService {
  /// The user IDs [watchOnline] was called with.
  final List<String> watchedUids = [];

  @override
  Stream<bool> watchOnline(String uid) {
    watchedUids.add(uid);
    return super.watchOnline(uid);
  }
}
