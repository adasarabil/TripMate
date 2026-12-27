import 'package:tripmate/models/trip_draft.dart';
import 'package:tripmate/services/trip_draft_service.dart';

/// In-memory [TripDraftService] for widget tests.
class FakeTripDraftService implements TripDraftService {
  /// User ID → saved draft.
  final drafts = <String, TripDraft>{};

  @override
  Future<TripDraft?> load(String uid) async => drafts[uid];

  @override
  Future<void> save(String uid, TripDraft draft) async =>
      draft.isEmpty ? drafts.remove(uid) : drafts[uid] = draft;

  @override
  Future<void> clear(String uid) async => drafts.remove(uid);
}
