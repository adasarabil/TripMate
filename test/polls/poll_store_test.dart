import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/poll_store.dart';
import 'package:tripmate/services/service_exception.dart';

import '../helpers/fake_poll_service.dart';

const _trip = 'interrail-summer';
const _hostel = 'poll-florence-hostel';
const _dayTrip = 'poll-venice-day-trip';
const _offline = DataServiceException('Service is temporarily unavailable.');

Future<PollStore> _boundStore(FakePollService service) async {
  final store = PollStore(service: service);
  addTearDown(store.dispose);
  store.bindTrip(_trip);
  await pumpEventQueue();
  return store;
}

TripPoll _stored(FakePollService service, String id) =>
    service.pollsOf(_trip).firstWhere((poll) => poll.id == id);

void main() {
  late FakePollService service;

  setUp(() => service = FakePollService.seeded());

  test('is loading until the first list arrives, and binds only once', () {
    final store = PollStore(service: service);
    addTearDown(store.dispose);
    expect(store.isLoading, isTrue);
    store.bindTrip(_trip);
    store.bindTrip(_trip);
    expect(store.isLoading, isTrue);
  });

  test('open polls come before closed ones', () async {
    final store = await _boundStore(service);
    expect(store.polls.map((poll) => poll.id), [_hostel, _dayTrip]);
  });

  test('creates a poll with trimmed, checked options', () async {
    final store = await _boundStore(service);
    final id = await store.createPoll(
      tripId: _trip,
      question: '  Dinner on the last night? ',
      options: [' Pizza ', '', 'Sushi', '  '],
      createdBy: 'ata',
    );
    final poll = store.byId(id)!;
    expect(poll.question, 'Dinner on the last night?');
    expect(poll.options, ['Pizza', 'Sushi']);
    expect(poll.totalVotes, 0);
    expect(poll.closed, isFalse);
    expect(store.polls.first.id, id, reason: 'newest open poll first');
    expect(_stored(service, id).createdBy, 'ata');
  });

  test('rejects polls with too few, too many or repeated options', () async {
    final store = await _boundStore(service);
    Future<String> create(List<String> options) => store.createPoll(
      tripId: _trip,
      question: 'Where?',
      options: options,
      createdBy: 'ata',
    );
    await expectLater(create(['Only one', ' ']), throwsArgumentError);
    await expectLater(
      create([for (var i = 0; i < 7; i++) 'Option $i']),
      throwsArgumentError,
    );
    await expectLater(create(['Rome', 'rome ']), throwsArgumentError);
    await expectLater(
      store.createPoll(
        tripId: _trip,
        question: '  ',
        options: ['A', 'B'],
        createdBy: 'ata',
      ),
      throwsArgumentError,
    );
    expect(service.writeCount, 0);
  });

  test('a vote is saved and can be changed and taken back', () async {
    final store = await _boundStore(service);

    await store.vote(store.byId(_hostel)!, 'arda', 2);
    expect(store.byId(_hostel)!.voteOf('arda'), 2);
    expect(_stored(service, _hostel).voteOf('arda'), 2);

    await store.vote(store.byId(_hostel)!, 'arda', 0);
    expect(store.byId(_hostel)!.voteCounts, [2, 3, 0]);

    await store.vote(store.byId(_hostel)!, 'arda', 0);
    expect(store.byId(_hostel)!.voteOf('arda'), isNull);
    expect(_stored(service, _hostel).voteOf('arda'), isNull);
    expect(_stored(service, _hostel).votesByUserId, hasLength(4));
  });

  test('a closed poll takes no votes', () async {
    final store = await _boundStore(service);
    expect(
      () => store.vote(store.byId(_dayTrip)!, 'emre', 0),
      throwsStateError,
    );
    expect(service.writeCount, 0);
  });

  test('closing and reopening is saved and reorders the list', () async {
    final store = await _boundStore(service);
    await store.setClosed(store.byId(_hostel)!, true);
    expect(store.byId(_hostel)!.closed, isTrue);
    expect(_stored(service, _hostel).closed, isTrue);

    await store.setClosed(store.byId(_dayTrip)!, false);
    expect(store.polls.first.id, _dayTrip);
    expect(_stored(service, _dayTrip).closed, isFalse);
  });

  test('deleting a poll by ID', () async {
    final store = await _boundStore(service);
    expect(await store.removePoll(_dayTrip), isTrue);
    expect(await store.removePoll(_dayTrip), isFalse);
    expect(store.byId(_dayTrip), isNull);
    expect(service.pollsOf(_trip), hasLength(1));
  });

  test('a read error shows a message and retry loads the polls', () async {
    service.readError = _offline;
    final store = await _boundStore(service);
    expect(store.errorMessage, _offline.message);
    expect(store.isLoading, isFalse);

    service.readError = null;
    store.retry();
    await pumpEventQueue();
    expect(store.errorMessage, isNull);
    expect(store.polls, hasLength(2));
  });

  test('a failed vote throws and keeps the old votes', () async {
    final store = await _boundStore(service);
    service.writeError = _offline;
    await expectLater(
      store.vote(store.byId(_hostel)!, 'ada', 0),
      throwsA(isA<DataServiceException>()),
    );
    expect(store.byId(_hostel)!.voteOf('ada'), 1);
  });
}
