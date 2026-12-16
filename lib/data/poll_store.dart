import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/trip_poll.dart';
import '../services/poll_service.dart';
import '../services/service_exception.dart';

export '../models/trip_poll.dart';

/// The polls of one trip, kept in sync with a [PollService].
///
/// [bindTrip] starts listening; calling it again for the same trip does
/// nothing, and it must be called from `initState` or a post-frame callback,
/// never from `build`. Writes update the local list right away
/// (write-through), and the live listener then keeps every screen in sync.
class PollStore extends ChangeNotifier {
  PollStore({required this._service});

  static const maxOptions = 6;

  final PollService _service;

  String? _tripId;
  List<TripPoll>? _polls;
  String? _error;
  StreamSubscription<List<TripPoll>>? _subscription;
  var _disposed = false;

  // Binding

  /// Listens to the polls of [tripId], and stops listening to the previous
  /// trip.
  void bindTrip(String tripId) {
    if (_tripId == tripId) return;
    _subscription?.cancel();
    _tripId = tripId;
    _polls = null;
    _error = null;
    _subscription = _service
        .watchPolls(tripId)
        .listen(
          (polls) {
            _polls = _sorted(polls);
            _error = null;
            _notify();
          },
          onError: (Object error) {
            _error = error is DataServiceException
                ? error.message
                : 'Could not load the polls.';
            _notify();
          },
        );
  }

  /// Listens to the trip again after a loading error.
  void retry() {
    final tripId = _tripId;
    if (tripId == null) return;
    _tripId = null;
    bindTrip(tripId);
    _notify();
  }

  // State

  /// True until the first list has arrived.
  bool get isLoading => _polls == null && _error == null;

  /// Message to show when the polls could not be loaded.
  String? get errorMessage => _error;

  /// Open polls first, then closed ones; each group newest first.
  List<TripPoll> get polls => List.unmodifiable(_polls ?? const <TripPoll>[]);

  TripPoll? byId(String id) {
    for (final poll in polls) {
      if (poll.id == id) return poll;
    }
    return null;
  }

  // Writes

  /// Saves a new poll and returns its ID.
  ///
  /// Throws [ArgumentError] when the question is empty, when there are fewer
  /// than 2 or more than [maxOptions] options, or when two options are the
  /// same; throws a [DataServiceException] when it could not be saved.
  Future<String> createPoll({
    required String tripId,
    required String question,
    required List<String> options,
    required String createdBy,
  }) async {
    final draft = TripPoll(
      id: '',
      tripId: tripId,
      question: _validQuestion(question),
      options: validOptions(options),
      createdBy: createdBy,
      createdAt: DateTime.now().toUtc(),
    );
    final id = await _service.addPoll(draft);
    _put(draft.copyWith(id: id));
    return id;
  }

  /// Votes for the option at [index] as [userId]. Voting again for the same
  /// option takes the vote back. Throws [StateError] for a closed poll.
  Future<void> vote(TripPoll poll, String userId, int index) async {
    if (poll.closed) throw StateError('The poll is closed');
    if (index < 0 || index >= poll.options.length) {
      throw RangeError.index(index, poll.options, 'index');
    }
    final next = poll.voteOf(userId) == index ? null : index;
    await _service.setVote(poll.tripId, poll.id, userId, next);
    _put(poll.withVote(userId, next));
  }

  /// Closes or reopens [poll].
  Future<void> setClosed(TripPoll poll, bool closed) async {
    if (poll.closed == closed) return;
    await _service.setClosed(poll.tripId, poll.id, closed);
    _put(poll.copyWith(closed: closed));
  }

  /// Deletes the poll with [id]. Returns false when it is not in the list.
  Future<bool> removePoll(String id) async {
    final poll = byId(id);
    if (poll == null) return false;
    await _service.deletePoll(poll.tripId, id);
    _polls = [
      for (final p in _polls ?? const <TripPoll>[])
        if (p.id != id) p,
    ];
    _notify();
    return true;
  }

  // Validation

  static String _validQuestion(String question) {
    final text = question.trim();
    if (text.isEmpty) {
      throw ArgumentError.value(question, 'question', 'is empty');
    }
    if (text.length > 160) {
      throw ArgumentError.value(question, 'question', 'is longer than 160');
    }
    return text;
  }

  /// Trimmed [options] without empty ones. Throws [ArgumentError] when
  /// fewer than 2 or more than [maxOptions] are left, when one is longer
  /// than 80 characters or when two are the same (ignoring case).
  static List<String> validOptions(List<String> options) {
    final list = [
      for (final option in options)
        if (option.trim().isNotEmpty) option.trim(),
    ];
    if (list.length < 2 || list.length > maxOptions) {
      throw ArgumentError.value(options, 'options', 'needs 2 to $maxOptions');
    }
    if (list.any((option) => option.length > 80)) {
      throw ArgumentError.value(options, 'options', 'one is too long');
    }
    final seen = {for (final option in list) option.toLowerCase()};
    if (seen.length != list.length) {
      throw ArgumentError.value(options, 'options', 'are not all different');
    }
    return list;
  }

  // Helpers

  void _put(TripPoll poll) {
    if (poll.tripId != _tripId) return;
    final list = List.of(_polls ?? const <TripPoll>[]);
    final index = list.indexWhere((p) => p.id == poll.id);
    if (index == -1) {
      list.add(poll);
    } else {
      list[index] = poll;
    }
    _polls = _sorted(list);
    _notify();
  }

  static List<TripPoll> _sorted(List<TripPoll> polls) {
    final indexed = [for (var i = 0; i < polls.length; i++) (i, polls[i])];
    indexed.sort((a, b) {
      if (a.$2.closed != b.$2.closed) return a.$2.closed ? 1 : -1;
      final timeA = a.$2.createdAt;
      final timeB = b.$2.createdAt;
      if (timeA != null && timeB != null) {
        final byTime = timeB.compareTo(timeA);
        if (byTime != 0) return byTime;
      } else if (timeA != null || timeB != null) {
        return timeA == null ? 1 : -1;
      }
      return a.$1.compareTo(b.$1);
    });
    return [for (final entry in indexed) entry.$2];
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _subscription?.cancel();
    super.dispose();
  }
}
