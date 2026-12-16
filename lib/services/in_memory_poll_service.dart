import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/demo_seed_data.dart';
import '../models/trip_poll.dart';
import 'poll_service.dart';

/// [PollService] that keeps polls in memory.
///
/// Used when Firebase is not initialized, so the app runs without it; tests
/// use the `FakePollService` subclass. Changes are sent to listeners right
/// away; the first list of a new listener arrives in a microtask, so a
/// screen can start listening while it builds.
class InMemoryPollService implements PollService {
  InMemoryPollService({List<TripPoll> polls = const []})
    : _polls = List.of(polls);

  /// Starts with the sample Interrail polls from [DemoSeedData].
  InMemoryPollService.seeded()
    : this(polls: DemoSeedData.polls.map(TripPoll.fromJson).toList());

  final List<TripPoll> _polls;
  final _changes = StreamController<void>.broadcast(sync: true);
  var _sequence = 0;

  /// Polls of [tripId] as stored, in the order they were added.
  List<TripPoll> pollsOf(String tripId) =>
      List.unmodifiable(_polls.where((poll) => poll.tripId == tripId));

  @override
  Stream<List<TripPoll>> watchPolls(String tripId) {
    return Stream.multi((controller) {
      var cancelled = false;
      scheduleMicrotask(() {
        if (!cancelled) controller.addSync(pollsOf(tripId));
      });
      final subscription = _changes.stream.listen(
        (_) => controller.addSync(pollsOf(tripId)),
      );
      controller.onCancel = () {
        cancelled = true;
        return subscription.cancel();
      };
    });
  }

  @override
  Future<String> addPoll(TripPoll poll) async {
    beforeWrite();
    String id;
    do {
      id = 'poll-${++_sequence}';
    } while (_polls.any((p) => p.id == id));
    _polls.add(poll.copyWith(id: id));
    _emit();
    return id;
  }

  @override
  Future<void> setVote(
    String tripId,
    String pollId,
    String userId,
    int? optionIndex,
  ) async {
    beforeWrite();
    _replace(tripId, pollId, (poll) => poll.withVote(userId, optionIndex));
  }

  @override
  Future<void> setClosed(String tripId, String pollId, bool closed) async {
    beforeWrite();
    _replace(tripId, pollId, (poll) => poll.copyWith(closed: closed));
  }

  @override
  Future<void> deletePoll(String tripId, String pollId) async {
    beforeWrite();
    _polls.removeWhere((p) => p.tripId == tripId && p.id == pollId);
    _emit();
  }

  /// Called before every write; test subclasses override it to fail on purpose.
  @protected
  void beforeWrite() {}

  /// Closes the change stream; call from `tearDown` when needed.
  Future<void> dispose() => _changes.close();

  void _replace(
    String tripId,
    String pollId,
    TripPoll Function(TripPoll) change,
  ) {
    final index = _polls.indexWhere(
      (p) => p.tripId == tripId && p.id == pollId,
    );
    if (index == -1) return;
    _polls[index] = change(_polls[index]);
    _emit();
  }

  void _emit() {
    if (!_changes.isClosed) _changes.add(null);
  }
}
