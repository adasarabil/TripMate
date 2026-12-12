import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/places_store.dart';
import 'package:tripmate/services/places_service.dart';
import 'package:tripmate/services/service_exception.dart';

const _trip = 'interrail-summer';

/// Lets the first lists from the in-memory service arrive.
Future<void> _flush() => Future<void>.delayed(Duration.zero);

/// Starts listening to [_trip] and waits for its data.
Future<PlacesStore> _loadedStore() async {
  final store = PlacesStore();
  store.statusFor(_trip);
  await _flush();
  return store;
}

void main() {
  test('a trip is loading first and ready after its data arrives', () async {
    final store = PlacesStore();
    expect(store.statusFor(_trip), LoadStatus.loading);
    expect(store.activitiesFor(_trip, 'rome', DateTime(2026, 7, 12)), isEmpty);

    await _flush();
    expect(store.statusFor(_trip), LoadStatus.ready);
    expect(store.errorFor(_trip), isNull);
  });

  test('Rome day 1 activities are ordered by time', () async {
    final store = await _loadedStore();
    final titles = store
        .activitiesFor(_trip, 'rome', DateTime(2026, 7, 12))
        .map((a) => a.title);
    expect(titles, [
      'Colosseum tour',
      'Lunch in Trastevere',
      'Trevi Fountain walk',
    ]);
  });

  test('adding and removing an activity is scoped by ID', () async {
    final store = await _loadedStore();
    final day = DateTime(2026, 7, 12);
    final id = await store.addActivity(
      tripId: _trip,
      stopId: 'rome',
      start: DateTime(2026, 7, 12, 8, 30),
      title: '  Breakfast  ',
      location: '   ',
    );
    final other = await store.addActivity(
      tripId: _trip,
      stopId: 'rome',
      start: DateTime(2026, 7, 12, 8, 30),
      title: 'Coffee',
    );
    expect(id, isNot(other));

    final added = store.activitiesFor(_trip, 'rome', day).first;
    expect(added.id, id);
    expect(added.title, 'Breakfast');
    expect(added.location, isNull);
    expect(store.activitiesFor(_trip, 'florence', day), isEmpty);

    expect(await store.removeActivity(id), isTrue);
    expect(await store.removeActivity(id), isFalse);
    expect(
      store.activitiesFor(_trip, 'rome', day).map((a) => a.id),
      isNot(contains(id)),
    );
  });

  test('log count follows added and removed logs', () async {
    final store = await _loadedStore();
    final before = store.logCountForTrips({_trip});
    expect(before, greaterThan(0));
    store.logCountForTrips({'balkan-tour'});
    await _flush();
    expect(store.logCountForTrips({'balkan-tour'}), 0);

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
    expect(notified, 2);
  });

  test('editing a log keeps its author and nearby place', () async {
    final store = await _loadedStore();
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
    final store = PlacesStore();
    expect(store.nearbyStatusFor('rome'), LoadStatus.loading);
    store.nearbyFor('unknown');
    await _flush();

    expect(store.nearbyStatusFor('rome'), LoadStatus.ready);
    expect(store.nearbyFor('rome').map((p) => p.distanceMeters), [
      350,
      900,
      1400,
      2800,
      3100,
    ]);
    expect(
      store.nearbyFor('rome', type: PlaceType.food).map((p) => p.name),
      ['Gelateria del Teatro', 'Da Enzo al 29'],
    );
    expect(store.nearbyFor('unknown'), isEmpty);
  });

  test('a removed log no longer marks its nearby place', () async {
    final store = await _loadedStore();
    final log = store.logForPlace(_trip, 'rome-da-enzo');
    expect(log, isNotNull);
    await store.removeLog(log!.id);
    expect(store.logForPlace(_trip, 'rome-da-enzo'), isNull);
  });

  test('a log added for a nearby place marks that place', () async {
    final store = await _loadedStore();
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
    store.logForPlace('balkan-tour', 'rome-trevi');
    await _flush();
    expect(store.logForPlace('balkan-tour', 'rome-trevi'), isNull);
  });

  test('a failed load shows its message and retry listens again', () async {
    final service = _FailingPlacesService();
    final store = PlacesStore(service: service);
    store.statusFor(_trip);
    await _flush();

    expect(store.statusFor(_trip), LoadStatus.error);
    expect(store.errorFor(_trip), 'Service is down.');

    service.failing = false;
    store.retry(_trip);
    expect(store.statusFor(_trip), LoadStatus.loading);
    await _flush();
    expect(store.statusFor(_trip), LoadStatus.ready);
  });
}

/// Fails every read while [failing] is true and returns empty lists after.
class _FailingPlacesService implements PlacesService {
  var failing = true;

  static const _error = DataServiceException('Service is down.');

  Stream<List<T>> _list<T>() =>
      failing ? Stream.error(_error) : Stream.value(<T>[]);

  @override
  Stream<List<Activity>> watchActivities(String tripId) => _list();

  @override
  Stream<List<PlaceLog>> watchLogs(String tripId) => _list();

  @override
  Future<List<NearbyPlace>> nearbyPlaces(String cityKey) async =>
      failing ? throw _error : const [];

  @override
  Future<String> addActivity(Activity activity) => throw _error;

  @override
  Future<void> deleteActivity(String tripId, String activityId) =>
      throw _error;

  @override
  Future<String> addLog(PlaceLog log) => throw _error;

  @override
  Future<void> updateLog(PlaceLog log) => throw _error;

  @override
  Future<void> deleteLog(String tripId, String logId) => throw _error;
}
