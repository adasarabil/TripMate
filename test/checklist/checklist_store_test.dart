import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/checklist_store.dart';
import 'package:tripmate/services/service_exception.dart';

import '../helpers/fake_checklist_service.dart';

const _trip = 'interrail-summer';
const _offline = DataServiceException('Service is temporarily unavailable.');

Future<ChecklistStore> _boundStore(FakeChecklistService service) async {
  final store = ChecklistStore(service: service);
  addTearDown(store.dispose);
  store.bindTrip(_trip);
  await pumpEventQueue();
  return store;
}

void main() {
  late FakeChecklistService service;

  setUp(() => service = FakeChecklistService.seeded());

  test('is loading until the first list arrives, and binds only once', () {
    final store = ChecklistStore(service: service);
    addTearDown(store.dispose);
    expect(store.isLoading, isTrue);
    store.bindTrip(_trip);
    store.bindTrip(_trip);
    expect(store.isLoading, isTrue);
    expect(store.items, isEmpty);
  });

  test('loads the sample list with open items first', () async {
    final store = await _boundStore(service);
    expect(store.isLoading, isFalse);
    expect(store.items, hasLength(6));
    expect(store.doneCount, 2);
    final firstDone = store.items.indexWhere((item) => item.done);
    expect(store.items.skip(firstDone).every((item) => item.done), isTrue);
  });

  test('items for a member include the ones for everyone', () async {
    final store = await _boundStore(service);
    final titles = store.itemsFor('ata').map((item) => item.title);
    expect(titles, contains('EU plug adapter'));
    expect(titles, contains('Passport or ID card'));
    expect(titles, isNot(contains('Travel insurance')));
  });

  test('a new item is saved with a new ID and a trimmed title', () async {
    final store = await _boundStore(service);
    final id = await store.addItem(
      tripId: _trip,
      title: '  Sunscreen  ',
      createdBy: 'ata',
    );
    expect(store.byId(id)?.title, 'Sunscreen');
    expect(store.byId(id)?.isForEveryone, isTrue);
    expect(service.itemsOf(_trip).map((item) => item.id), contains(id));

    final other = await _boundStore(service);
    expect(other.items, hasLength(7));
  });

  test('an empty title is rejected and nothing is saved', () async {
    final store = await _boundStore(service);
    await expectLater(
      store.addItem(tripId: _trip, title: '   ', createdBy: 'ata'),
      throwsArgumentError,
    );
    expect(service.writeCount, 0);
    expect(store.items, hasLength(6));
  });

  test('editing changes the title and can clear the assignee', () async {
    final store = await _boundStore(service);
    final adapter = store.byId('check-plug-adapter')!;
    await store.updateItem(adapter, title: 'UK plug adapter', assigneeId: null);
    final saved = store.byId('check-plug-adapter')!;
    expect(saved.title, 'UK plug adapter');
    expect(saved.assigneeId, isNull);
    expect(saved.createdBy, adapter.createdBy);

    final other = await _boundStore(service);
    expect(other.byId('check-plug-adapter')?.title, 'UK plug adapter');
  });

  test('ticking an item is saved and moves it down the list', () async {
    final store = await _boundStore(service);
    final passport = store.byId('check-passport')!;
    await store.setDone(passport, true);
    expect(store.doneCount, 3);
    final firstDone = store.items.indexWhere((item) => item.done);
    final passportAt = store.items.indexWhere((i) => i.id == 'check-passport');
    expect(passportAt, greaterThanOrEqualTo(firstDone));

    await store.setDone(store.byId('check-passport')!, true);
    expect(service.writeCount, 1);

    final other = await _boundStore(service);
    expect(other.byId('check-passport')?.done, isTrue);
  });

  test('removing an item by ID', () async {
    final store = await _boundStore(service);
    expect(await store.removeItem('check-padlock'), isTrue);
    expect(await store.removeItem('check-padlock'), isFalse);
    expect(store.byId('check-padlock'), isNull);
    expect(service.itemsOf(_trip), hasLength(5));
  });

  test('a read error shows a message and retry loads the list', () async {
    service.readError = _offline;
    final store = await _boundStore(service);
    expect(store.isLoading, isFalse);
    expect(store.errorMessage, _offline.message);

    service.readError = null;
    store.retry();
    await pumpEventQueue();
    expect(store.errorMessage, isNull);
    expect(store.items, hasLength(6));
  });

  test('a failed write throws and changes nothing', () async {
    final store = await _boundStore(service);
    service.writeError = _offline;
    await expectLater(
      store.setDone(store.byId('check-passport')!, true),
      throwsA(isA<DataServiceException>()),
    );
    await expectLater(
      store.removeItem('check-padlock'),
      throwsA(isA<DataServiceException>()),
    );
    expect(store.byId('check-passport')?.done, isFalse);
    expect(store.items, hasLength(6));
  });
}
