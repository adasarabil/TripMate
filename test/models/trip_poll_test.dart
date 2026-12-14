import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/models/trip_poll.dart';

void main() {
  final poll = TripPoll(
    id: 'poll-1',
    tripId: 'interrail-summer',
    question: 'Which hotel in Florence?',
    options: const ['Ostello Bello', 'Hotel Dante', 'Airbnb near Duomo'],
    votes: const {'ada': 0, 'ata': 1, 'emre': 0},
    createdBy: 'ada',
    createdAt: DateTime.utc(2027, 6, 1, 9).toLocal(),
  );

  group('TripPoll', () {
    test('counts votes per option', () {
      expect(poll.totalVotes, 3);
      expect(poll.votesFor(0), 2);
      expect(poll.votesFor(1), 1);
      expect(poll.votesFor(2), 0);
    });

    test('voteOf returns the chosen option or null', () {
      expect(poll.voteOf('ata'), 1);
      expect(poll.voteOf('arda'), isNull);
    });

    test('leadingOptions finds the winner, ties and no votes', () {
      expect(poll.leadingOptions, [0]);
      expect(poll.withVote('arda', 1).leadingOptions, [0, 1]);
      expect(poll.copyWith(votes: const {}).leadingOptions, isEmpty);
    });

    test('withVote adds, changes and removes only one member\'s vote', () {
      final added = poll.withVote('arda', 2);
      expect(added.voteOf('arda'), 2);
      expect(added.totalVotes, 4);

      final changed = poll.withVote('ata', 0);
      expect(changed.votesFor(0), 3);
      expect(changed.votesFor(1), 0);

      final removed = poll.withVote('ada', null);
      expect(removed.voteOf('ada'), isNull);
      expect(removed.totalVotes, 2);

      // The original poll is unchanged.
      expect(poll.totalVotes, 3);
    });

    test('survives a map and json round trip', () {
      expect(TripPoll.fromMap(poll.toMap()), poll);
      expect(TripPoll.fromJson(poll.toJson()), poll);
      expect(TripPoll.fromMap(poll.toMap()).hashCode, poll.hashCode);
    });

    test('the document id wins over the id field', () {
      expect(TripPoll.fromMap(poll.toMap(), id: 'doc-id').id, 'doc-id');
    });

    test('an empty map does not crash and uses safe defaults', () {
      final parsed = TripPoll.fromMap(const {});
      expect(parsed.id, '');
      expect(parsed.question, '');
      expect(parsed.options, isEmpty);
      expect(parsed.votes, isEmpty);
      expect(parsed.createdBy, '');
      expect(parsed.closed, isFalse);
      expect(parsed.createdAt, isNull);
    });

    test('votes for missing options or with wrong types are dropped', () {
      final parsed = TripPoll.fromMap(const {
        'options': ['Rome', 'Naples'],
        'votes': {'ada': 1, 'ata': 5, 'emre': -1, 'arda': 'Rome'},
      });
      expect(parsed.votes, {'ada': 1});
    });

    test('closed is read from the map', () {
      final closed = poll.copyWith(closed: true);
      expect(TripPoll.fromMap(closed.toMap()).closed, isTrue);
      expect(closed == poll, isFalse);
    });
  });
}
