import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

import '../models/trip_poll.dart';
import 'firestore_offline.dart';
import 'in_memory_poll_service.dart';
import 'service_exception.dart';

/// Reads and writes the polls of a trip.
///
/// Collection: `trips/{tripId}/polls/{pollId}`. Only members of the trip
/// can read them or vote, and each member can only change their own vote.
///
/// The Firestore implementation and the in-memory version both build on
/// this interface, so `PollStore` does not depend on Firestore directly.
abstract interface class PollService {
  /// Emits all polls of one trip whenever they change.
  Stream<List<TripPoll>> watchPolls(String tripId);

  /// Saves a new poll and returns the id of the stored document.
  Future<String> addPoll(TripPoll poll);

  /// Saves the vote of [userId] for the option at [optionIndex], or removes
  /// it when [optionIndex] is null. Other members' votes stay as they are.
  Future<void> setVote(
    String tripId,
    String pollId,
    String userId,
    int? optionIndex,
  );

  /// Closes or reopens a poll.
  Future<void> setClosed(String tripId, String pollId, bool closed);

  Future<void> deletePoll(String tripId, String pollId);
}

PollService? _sharedService;

/// The service the app uses when no other one is provided: Firestore once
/// Firebase is initialized, otherwise an in-memory copy of the sample data.
PollService defaultPollService() => _sharedService ??= _firebaseReady()
    ? FirestorePollService()
    : InMemoryPollService.seeded();

bool _firebaseReady() {
  try {
    return Firebase.apps.isNotEmpty;
  } catch (_) {
    return false;
  }
}

/// [PollService] backed by Cloud Firestore.
class FirestorePollService implements PollService {
  FirestorePollService({this._firestore});

  final FirebaseFirestore? _firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _polls(String tripId) =>
      _db.collection('trips').doc(tripId).collection('polls');

  @override
  Stream<List<TripPoll>> watchPolls(String tripId) => _polls(tripId)
      .snapshots()
      .map(
        (snapshot) => [
          for (final doc in snapshot.docs)
            TripPoll.fromMap(doc.data(), id: doc.id),
        ],
      )
      .handleError(
        (Object error) => throw mapFirestoreException(
          error,
          fallback: 'Could not load the polls.',
        ),
      );

  @override
  Future<String> addPoll(TripPoll poll) =>
      _guard('Could not create the poll.', () async {
        final ref = _polls(poll.tripId).doc();
        await sendOrQueue(ref.set(poll.copyWith(id: ref.id).toMap()));
        return ref.id;
      });

  /// Only the voter's own entry of `votesByUserId` is written, so two
  /// members voting at the same time never overwrite each other.
  @override
  Future<void> setVote(
    String tripId,
    String pollId,
    String userId,
    int? optionIndex,
  ) => _guard(
    'Could not save your vote.',
    () => sendOrQueue(
      _polls(tripId).doc(pollId).update({
        FieldPath(['votesByUserId', userId]):
            optionIndex ?? FieldValue.delete(),
      }),
    ),
  );

  @override
  Future<void> setClosed(String tripId, String pollId, bool closed) => _guard(
    'Could not update the poll.',
    () => sendOrQueue(
      _polls(tripId).doc(pollId).update({'closed': closed}),
    ),
  );

  @override
  Future<void> deletePoll(String tripId, String pollId) => _guard(
    'Could not delete the poll.',
    () => sendOrQueue(_polls(tripId).doc(pollId).delete()),
  );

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
