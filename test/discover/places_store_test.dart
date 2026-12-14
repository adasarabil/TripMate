import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/places_store.dart';
import 'package:tripmate/data/user_store.dart';
import 'package:tripmate/services/service_exception.dart';

import '../helpers/fake_places_service.dart';
import '../helpers/fake_user_service.dart';

const _trip = 'interrail-summer';

/// Lets the first lists from the fake service arrive.
Future<void> _flush() => Future<void>.delayed(Duration.zero);

/// A store bound to the logs and activities of [_trip], with data loaded.
Future<PlacesStore> _boundStore([FakePlacesService? service]) async {
  final store = PlacesStore(service: service ?? FakePlacesService.seeded());
  store
    ..bindTripLogs([_trip])
    ..bindTripActivities(_trip);
  await _flush();
  return store;
}

void main() {
  test('a trip is loading until its lists arrive', () async {
    final store = PlacesStore(service: FakePlacesService.seeded());
    expect(store.isActivitiesLoading(_trip), isTrue);
    expect(store.isLogsLoading(_trip), isTrue);

    store
      ..bindTripActivities(_trip)
      ..bindTripLogs([_trip]);
    await _flush();

    expect(store.isActivitiesLoading(_trip), isFalse);
    expect(store.isLogsLoading(_trip), isFalse);
    expect(store.activitiesError(_trip), isNull);
    expect(store.logsError(_trip), isNull);
  });

  test('Rome day 1 activities are ordered by time', () async {
    final store = await _boundStore();
    final titles = store
        .activitiesFor(_trip, 'rome', DateTime(2027, 7, 12))
        .map((a) => a.title);
    expect(titles, [
      'Colosseum tour',
      'Lunch in Trastevere',
      'Trevi Fountain walk',
    ]);
  });

  test('adding, editing and removing an activity is scoped by ID', () async {
    final store = await _boundStore();
    final day = DateTime(2027, 7, 12);
    final id = await store.addActivity(
      tripId: _trip,
      stopId: 'rome',
      start: DateTime(2027, 7, 12, 8, 30),
      title: '  Breakfast  ',
      location: '   ',
    );
    final other = await store.addActivity(
      tripId: _trip,
      stopId: 'rome',
      start: DateTime(2027, 7, 12, 8, 30),
      title: 'Coffee',
    );
    expect(id, isNot(other));

    final added = store.activitiesFor(_trip, 'rome', day).first;
    expect(added.id, id);
    expect(added.title, 'Breakfast');
    expect(added.location, isNull);
    expect(store.activitiesFor(_trip, 'florence', day), isEmpty);

    await store.updateActivity(added.copyWith(title: 'Late breakfast'));
    expect(
      store.activitiesFor(_trip, 'rome', day).first.title,
      'Late breakfast',
    );

    expect(await store.removeActivity(id), isTrue);
    expect(await store.removeActivity(id), isFalse);
    expect(
      store.activitiesFor(_trip, 'rome', day).map((a) => a.id),
      isNot(contains(id)),
    );
  });

  test('bindTripLogs counts logs of every bound trip', () async {
    final service = FakePlacesService.seeded();
    await service.addPlaceLog(
      const PlaceLog(
        id: '',
        tripId: 'balkan-tour',
        stopId: 'sarajevo',
        name: 'Baščaršija',
        type: PlaceType.activity,
        rating: 5,
        authorId: 'naz',
      ),
    );
    final store = PlacesStore(service: service);
    expect(store.logCountForTrips({_trip, 'balkan-tour'}), 0);

    store.bindTripLogs([_trip, 'balkan-tour']);
    await _flush();
    expect(store.logCountForTrips({_trip}), 6);
    expect(store.logCountForTrips({_trip, 'balkan-tour'}), 7);

    store.bindTripLogs([_trip]);
    expect(store.logCountForTrips({_trip, 'balkan-tour'}), 6);
  });

  test('log count follows added and removed logs', () async {
    final store = await _boundStore();
    final before = store.logCountForTrips({_trip});

    var notified = 0;
    store.addListener(() => notified++);
    final id = await store.addLog(
      tripId: _trip,
      stopId: 'rome',
      name: 'Pantheon',
      type: PlaceType.activity,
      rating: 5,
      authorId: 'naz',
    );
    expect(store.logCountForTrips({_trip}), before + 1);
    expect(store.logsFor(_trip, 'rome').first.id, id);
    expect(
      store.logsFor(_trip, 'rome', type: PlaceType.food).map((log) => log.id),
      isNot(contains(id)),
    );

    await store.removeLog(id);
    expect(store.logCountForTrips({_trip}), before);
    expect(notified, greaterThan(0));
  });

  test('editing a log keeps its author and nearby place', () async {
    final store = await _boundStore();
    final log = store.logForPlace(_trip, 'rome-da-enzo')!;

    await store.updateLog(
      log,
      stopId: 'rome',
      name: '  Da Enzo  ',
      type: PlaceType.food,
      rating: 3,
      note: '  ',
    );

    final edited = store.logForPlace(_trip, 'rome-da-enzo')!;
    expect(edited.id, log.id);
    expect(edited.name, 'Da Enzo');
    expect(edited.rating, 3);
    expect(edited.note, isNull);
    expect(edited.authorId, log.authorId);
    expect(edited.imageUrl, log.imageUrl);
    expect(store.logCountForTrips({_trip}), 6);
  });

  test('nearby places are sorted by distance and filtered by type', () async {
    final store = PlacesStore(service: FakePlacesService.seeded());
    expect(store.isNearbyLoading('Rome'), isTrue);
    await store.loadNearby('Rome');
    await store.loadNearby('Nowhere');

    expect(store.isNearbyLoading('Rome'), isFalse);
    expect(store.nearbyForCity('Rome').map((p) => p.distanceMeters), [
      350,
      900,
      1400,
      2800,
      3100,
    ]);
    expect(
      store.nearbyForCity('Rome', type: PlaceType.food).map((p) => p.name),
      ['Gelateria del Teatro', 'Da Enzo al 29'],
    );
    expect(store.nearbyForCity('Nowhere'), isEmpty);
  });

  test('nearby places are sorted by real distance from a point', () async {
    final store = PlacesStore(service: FakePlacesService.seeded());
    await store.loadNearby('Rome');

    // Next to St. Peter's Square.
    const hotel = (latitude: 41.9022, longitude: 12.4539);
    final places = store.nearbyForCity('Rome', from: hotel);
    expect(places.first.id, 'rome-vatican');
    expect(places.last.id, 'rome-colosseum');
    expect(PlacesStore.distanceOf(places.first, from: hotel), 479);
    expect(PlacesStore.distanceOf(places.first), places.first.distanceMeters);
  });

  test('a Turkish city name finds its normalized catalog key', () async {
    final service = FakePlacesService(
      nearby: const [
        NearbyPlace(
          id: 'cesme-castle',
          cityKey: 'cesme',
          name: 'Çeşme Castle',
          type: PlaceType.activity,
          distanceMeters: 400,
          description: 'Ottoman castle by the harbour.',
        ),
      ],
    );
    final store = PlacesStore(service: service);
    await store.loadNearby('Çeşme');
    expect(store.nearbyForCity('Çeşme').map((p) => p.id), ['cesme-castle']);
    expect(store.nearbyForCity('cesme').map((p) => p.id), ['cesme-castle']);
  });

  test('a removed log no longer marks its nearby place', () async {
    final store = await _boundStore();
    final log = store.logForPlace(_trip, 'rome-da-enzo');
    expect(log, isNotNull);
    await store.removeLog(log!.id);
    expect(store.logForPlace(_trip, 'rome-da-enzo'), isNull);
  });

  test('a log added for a nearby place marks that place', () async {
    final store = await _boundStore();
    expect(store.logForPlace(_trip, 'rome-trevi'), isNull);
    final id = await store.addLog(
      tripId: _trip,
      stopId: 'rome',
      name: 'Trevi Fountain',
      type: PlaceType.activity,
      rating: 4,
      authorId: 'naz',
      placeId: 'rome-trevi',
    );
    expect(store.logForPlace(_trip, 'rome-trevi')?.id, id);
    expect(store.logForPlace('balkan-tour', 'rome-trevi'), isNull);
  });

  test('failed loads show their message and retry loads again', () async {
    final service = FakePlacesService.seeded()
      ..readError = const DataServiceException('Service is down.');
    final store = await _boundStore(service);
    await store.loadNearby('Rome');

    expect(store.activitiesError(_trip), 'Service is down.');
    expect(store.logsError(_trip), 'Service is down.');
    expect(store.nearbyError('Rome'), 'Service is down.');
    expect(store.isLogsLoading(_trip), isFalse);

    service.readError = null;
    store
      ..retryActivities(_trip)
      ..retryLogs(_trip);
    await store.retryNearby('Rome');
    await _flush();

    expect(store.activitiesError(_trip), isNull);
    expect(store.logsError(_trip), isNull);
    expect(store.nearbyError('Rome'), isNull);
    expect(store.logCountForTrips({_trip}), 6);
    expect(store.nearbyForCity('Rome'), hasLength(5));
  });

  test('clear forgets all data', () async {
    final store = await _boundStore();
    store.clear();
    expect(store.logCountForTrips({_trip}), 0);
    expect(store.isLogsLoading(_trip), isTrue);
  });

  test(
    'default store loads demo trip logs and seeded catalog cities',
    () async {
      final store = PlacesStore();
      await _flush();
      expect(store.logCountForTrips({_trip}), 6);

      await store.loadNearby('Çeşme');
      expect(store.nearbyForCity('Çeşme'), isNotEmpty);
      expect(
        store.nearbyForCity('Çeşme').map((p) => p.id),
        contains('cesme-castle'),
      );
    },
  );

  test('binding trip logs loads log authors into UserStore', () async {
    final users = UserStore(FakeUserService.seeded());
    final store = PlacesStore(
      service: FakePlacesService.seeded(),
      userStore: users,
    )..bindTripLogs([_trip]);
    addTearDown(store.dispose);
    await _flush();

    expect(users.firstNameOf('naz'), 'Naz');
    expect(users.firstNameOf('ata'), 'Ata');
    expect(users.firstNameOf('emre'), 'Emre');
  });

  test(
    'failed writes throw DataServiceException and keep local cache',
    () async {
      final service = FakePlacesService.seeded();
      final store = await _boundStore(service);
      final beforeLogs = store.logCountForTrips({_trip});
      final existingLog = store.logForPlace(_trip, 'rome-da-enzo')!;
      final existingActivity = store
          .activitiesFor(_trip, 'rome', DateTime(2027, 7, 12))
          .first;

      service.writeError = const DataServiceException('Write failed.');

      await expectLater(
        store.addActivity(
          tripId: _trip,
          stopId: 'rome',
          start: DateTime(2027, 7, 12, 8),
          title: 'Breakfast',
        ),
        throwsA(isA<DataServiceException>()),
      );
      await expectLater(
        store.updateActivity(existingActivity.copyWith(title: 'Edited')),
        throwsA(isA<DataServiceException>()),
      );
      await expectLater(
        store.removeActivity(existingActivity.id),
        throwsA(isA<DataServiceException>()),
      );
      await expectLater(
        store.addLog(
          tripId: _trip,
          stopId: 'rome',
          name: 'Pantheon',
          type: PlaceType.activity,
          rating: 5,
          authorId: 'naz',
        ),
        throwsA(isA<DataServiceException>()),
      );
      await expectLater(
        store.updateLog(
          existingLog,
          stopId: 'rome',
          name: 'Edited',
          type: PlaceType.food,
          rating: 1,
        ),
        throwsA(isA<DataServiceException>()),
      );
      await expectLater(
        store.removeLog(existingLog.id),
        throwsA(isA<DataServiceException>()),
      );

      expect(store.logCountForTrips({_trip}), beforeLogs);
      expect(store.logForPlace(_trip, 'rome-da-enzo')?.name, 'Da Enzo al 29');
      expect(
        store.activitiesFor(_trip, 'rome', DateTime(2027, 7, 12)).first.title,
        existingActivity.title,
      );
    },
  );

  test('updateActivity trims title and clears blank optional fields', () async {
    final store = await _boundStore();
    final day = DateTime(2027, 7, 12);
    final original = store.activitiesFor(_trip, 'rome', day).first;

    await store.updateActivity(
      original.copyWith(title: '  Morning tour  ', location: '   ', note: '  '),
    );

    final updated = store
        .activitiesFor(_trip, 'rome', day)
        .firstWhere((a) => a.id == original.id);
    expect(updated.title, 'Morning tour');
    expect(updated.location, isNull);
    expect(updated.note, isNull);
  });
}
