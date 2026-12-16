import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/demo_seed_data.dart';
import 'package:tripmate/models/trip_poll.dart';

TripPoll _poll({Map<String, int> votes = const {}, bool closed = false}) =>
    TripPoll(
      id: 'p',
      tripId: 't',
      question: 'Which hostel?',
      options: const ['A', 'B', 'C'],
      createdBy: 'naz',
      votesByUserId: votes,
      closed: closed,
    );

void main() {
  test('round-trips through a map', () {
    final poll = TripPoll(
      id: 'poll-1',
      tripId: 'interrail-summer',
      question: 'Day trip?',
      options: const ['Murano', 'Lido'],
      createdBy: 'ata',
      votesByUserId: const {'ada': 0, 'naz': 1},
      closed: true,
      createdAt: DateTime.utc(2026, 12, 1, 12).toLocal(),
    );
    expect(TripPoll.fromMap(poll.toMap()), poll);
  });

  test('broken votes and empty options are dropped', () {
    final poll = TripPoll.fromMap({
      'question': 'Where?',
      'options': ['Rome', '  ', 'Milan', 42],
      'votesByUserId': {'ada': 1, 'naz': 5, 'ata': -1, 'emre': '0'},
    }, id: 'doc');
    expect(poll.id, 'doc');
    expect(poll.options, ['Rome', 'Milan']);
    expect(poll.votesByUserId, {'ada': 1, 'emre': 0});
    expect(poll.closed, isFalse);
  });

  test('counts votes, voters and the leading options', () {
    final poll = _poll(votes: const {'ada': 1, 'naz': 1, 'ata': 0});
    expect(poll.totalVotes, 3);
    expect(poll.voteCounts, [1, 2, 0]);
    expect(poll.votersFor(1), ['ada', 'naz']);
    expect(poll.voteOf('ata'), 0);
    expect(poll.voteOf('emre'), isNull);
    expect(poll.leadingOptions, [1]);
  });

  test('a tie has more than one leading option, no votes has none', () {
    expect(_poll(votes: const {'ada': 0, 'naz': 2}).leadingOptions, [0, 2]);
    expect(_poll().leadingOptions, isEmpty);
  });

  test('withVote sets, changes and removes one vote only', () {
    final poll = _poll(votes: const {'ada': 1, 'naz': 1});
    expect(poll.withVote('ada', 2).votesByUserId, {'ada': 2, 'naz': 1});
    expect(poll.withVote('ada', null).votesByUserId, {'naz': 1});
    expect(poll.votesByUserId, {'ada': 1, 'naz': 1});
  });

  test('sample polls belong to the Interrail trip and its members', () {
    final trip = DemoSeedData.trips.firstWhere(
      (t) => t['id'] == 'interrail-summer',
    );
    final members = List<String>.from(trip['memberIds'] as List);
    final polls = DemoSeedData.polls.map(TripPoll.fromJson).toList();
    expect(polls, isNotEmpty);
    for (final poll in polls) {
      expect(poll.tripId, 'interrail-summer');
      expect(poll.options.length, inInclusiveRange(2, 6));
      expect(members, contains(poll.createdBy));
      expect(members, containsAll(poll.votesByUserId.keys));
      final raw = DemoSeedData.polls.firstWhere((p) => p['id'] == poll.id);
      expect(
        poll.votesByUserId.length,
        (raw['votesByUserId'] as Map).length,
        reason: 'every sample vote points at an option',
      );
    }
  });
}
