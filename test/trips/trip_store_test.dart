import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/trip_store.dart';
import 'package:tripmate/features/trips/trip_format.dart';
import 'package:tripmate/services/service_exception.dart';

import '../helpers/fake_trip_service.dart';

const _trip = 'interrail-summer';
const _failure = DataServiceException('Service is down.');

/// A store bound to Ada's trips and the Interrail transport options, after
/// the first lists have arrived.
Future<TripStore> _bound(FakeTripService service, {String uid = 'ada'}) async {
  final store = TripStore(service: service, now: () => DateTime(2027, 7, 1));
  addTearDown(store.dispose);
  store
    ..bindUser(uid)
    ..bindTripTransport(_trip);
  await pumpEventQueue();
  return store;
}

void main() {
  late FakeTripService service;

  setUp(() => service = FakeTripService.seeded());
  tearDown(() => service.dispose());

  group('route cost', () {
    test('seed legs use their cheapest option and total €31', () async {
      final store = await _bound(service);
      final legs = store.legsOf(_trip);
      expect(legs.map((leg) => '${leg.from.id}>${leg.to.id}'), [
        'rome>florence',
        'florence>venice',
      ]);
      expect(legs[0].cheapest?.priceMinor, 1900);
      expect(legs[1].cheapest?.priceMinor, 1200);

      final summary = store.routeSummary(_trip);
      expect(summary.totalMinor, 3100);
      expect(summary.isComplete, isTrue);
      expect(TripFormat.money(summary.totalMinor, 'EUR'), '€31');
    });

    test(
      'reorder recomputes directed adjacency and flags missing legs',
      () async {
        final store = await _bound(service);
        // Rome, Florence, Venice → Venice, Rome, Florence
        await store.moveStop(_trip, 2, 0);
        final trip = store.byId(_trip)!;
        expect(trip.stops.map((s) => s.id), ['venice', 'rome', 'florence']);
        // Dates are not rewritten by a reorder.
        expect(trip.stops.first.arrival, DateTime(2027, 7, 16));

        final summary = store.routeSummary(_trip);
        expect(summary.legCount, 2);
        expect(summary.missingLegCount, 1); // venice → rome has no options
        expect(summary.totalMinor, 1900); // only rome → florence counts
        expect(store.legFor(_trip, 'florence', 'venice'), isNull);
      },
    );

    test(
      'cheaper option changes the cheapest and removal restores it',
      () async {
        final store = await _bound(service);
        final id = await store.addTransportOption(
          tripId: _trip,
          fromStopId: 'rome',
          toStopId: 'florence',
          mode: TransportMode.train,
          company: 'Regional',
          priceMinor: 1500,
          durationMinutes: 210,
          departure: DateTime(2027, 7, 14, 6),
        );
        expect(id, isNotNull);
        expect(store.cheapestForLeg(_trip, 'rome', 'florence')?.id, id);
        expect(store.routeSummary(_trip).totalMinor, 2700);

        expect(await store.removeTransportOption(id!), isTrue);
        expect(
          store.cheapestForLeg(_trip, 'rome', 'florence')?.id,
          'rome-florence-bus',
        );
        expect(store.routeSummary(_trip).totalMinor, 3100);
        expect(await store.removeTransportOption(id), isFalse);
      },
    );

    test('a price tie keeps the earlier option as cheapest', () async {
      final store = await _bound(service);
      await store.addTransportOption(
        tripId: _trip,
        fromStopId: 'rome',
        toStopId: 'florence',
        mode: TransportMode.train,
        company: 'Same price',
        priceMinor: 1900,
        durationMinutes: 100,
        departure: DateTime(2027, 7, 14, 7),
      );
      expect(
        store.cheapestForLeg(_trip, 'rome', 'florence')?.id,
        'rome-florence-bus',
      );
    });

    test('options are rejected for non-adjacent legs or bad values', () async {
      final store = await _bound(service);
      Future<String?> add(
        String from,
        String to, {
        int price = 100,
        int min = 10,
      }) => store.addTransportOption(
        tripId: _trip,
        fromStopId: from,
        toStopId: to,
        mode: TransportMode.bus,
        company: 'X',
        priceMinor: price,
        durationMinutes: min,
        departure: DateTime(2027, 7, 14),
      );
      expect(await add('rome', 'venice'), isNull);
      expect(await add('florence', 'rome'), isNull);
      expect(await add('rome', 'florence', price: 0), isNull);
      expect(await add('rome', 'florence', min: 0), isNull);
      expect(service.writeCount, 0);
    });
  });

  group('stops and trips', () {
    test('removing a stop drops its options from the total', () async {
      final store = await _bound(service);
      expect(await store.removeStop(_trip, 'florence'), isTrue);
      expect(store.optionsForLeg(_trip, 'rome', 'florence'), isEmpty);
      final summary = store.routeSummary(_trip);
      expect(summary.legCount, 1); // rome → venice
      expect(summary.missingLegCount, 1);
      expect(summary.totalMinor, 0);
      // The options of the removed stop are deleted from the service too.
      expect(service.storedOptionCount, 2);
      expect(await store.removeStop(_trip, 'florence'), isFalse);
    });

    test('saveStop adds with a fresh ID and updates in place', () async {
      final store = await _bound(service);
      final id = await store.saveStop(
        _trip,
        name: ' Milan ',
        arrival: DateTime(2027, 7, 18),
        departure: DateTime(2027, 7, 19),
        hotelName: 'Milano Inn',
        hotelAddress: 'Milan, Italy',
      );
      expect(id, isNotNull);
      expect(store.byId(_trip)!.stops.last.name, 'Milan');

      await store.saveStop(
        _trip,
        stopId: 'rome',
        name: 'Roma',
        arrival: DateTime(2027, 7, 12),
        departure: DateTime(2027, 7, 13),
        hotelName: 'Hotel Roma',
        hotelAddress: 'Rome, Italy',
      );
      final stops = store.byId(_trip)!.stops;
      expect(stops.first.id, 'rome');
      expect(stops.first.name, 'Roma');
      expect(stops.length, 4);
      // Rome kept its ID, so its leg options are still attached.
      expect(store.cheapestForLeg(_trip, 'rome', 'florence'), isNotNull);

      expect(
        await store.saveStop(
          _trip,
          stopId: 'nowhere',
          name: 'X',
          arrival: DateTime(2027, 7, 12),
          departure: DateTime(2027, 7, 13),
          hotelName: '',
          hotelAddress: '',
        ),
        isNull,
      );
    });

    test('addTrip stores the chosen values under a unique ID', () async {
      final store = await _bound(service);
      final a = await store.addTrip(
        title: '  Lisbon  ',
        groupId: 'interrail-gang',
        memberIds: const ['naz', 'ata'],
        start: DateTime(2027, 8, 1),
        end: DateTime(2027, 8, 5),
        currencyCode: 'USD',
      );
      final b = await store.addTrip(
        title: 'Lisbon',
        groupId: 'interrail-gang',
        start: DateTime(2027, 8, 1),
        end: DateTime(2027, 8, 5),
        currencyCode: 'EUR',
      );
      expect(a, isNot(b));
      final trip = store.byId(a)!;
      expect(trip.title, 'Lisbon');
      expect(trip.currencyCode, 'USD');
      expect(trip.ownerId, 'ada');
      expect(trip.memberIds, ['ada', 'naz', 'ata']);
      expect(trip.stops, isEmpty);
      expect(store.routeSummary(a).legCount, 0);
    });

    test('trips are sorted by start day', () async {
      final store = await _bound(service);
      expect(store.trips.map((t) => t.id), [
        'balkan-tour',
        'interrail-summer',
        'weekend-in-izmir',
      ]);
      await store.addTrip(
        title: 'Lisbon',
        groupId: 'interrail-gang',
        start: DateTime(2027, 8, 1),
        end: DateTime(2027, 8, 5),
        currencyCode: 'EUR',
      );
      expect(store.trips[2].title, 'Lisbon');
    });

    test('removeTrip deletes the trip and its transport options', () async {
      final store = await _bound(service);
      expect(await store.removeTrip(_trip), isTrue);
      expect(store.byId(_trip), isNull);
      expect(store.optionsForLeg(_trip, 'rome', 'florence'), isEmpty);
      expect(service.storedTripCount, 2);
      expect(service.storedOptionCount, 2);
      expect(await store.removeTrip(_trip), isFalse);
    });

    test('today is the injected clock without the time', () async {
      final store = TripStore(
        service: service,
        now: () => DateTime(2027, 3, 4, 17, 30),
      );
      addTearDown(store.dispose);
      expect(store.today, DateTime(2027, 3, 4));
    });
  });

  group('binding and persistence', () {
    test('lists only the trips the user is a member of', () async {
      final store = await _bound(service, uid: 'emre');
      expect(store.trips.map((t) => t.id), [
        'interrail-summer',
        'weekend-in-izmir',
      ]);
    });

    test('shows loading until the first list arrives', () async {
      final store = TripStore(service: service);
      addTearDown(store.dispose);
      expect(store.isLoading, isFalse);
      store
        ..bindUser('ada')
        ..bindTripTransport(_trip);
      expect(store.isLoading, isTrue);
      expect(store.isTransportLoading(_trip), isTrue);
      await pumpEventQueue();
      expect(store.isLoading, isFalse);
      expect(store.isTransportLoading(_trip), isFalse);
      expect(store.trips, hasLength(3));
    });

    test('binding the same user again keeps the loaded trips', () async {
      final store = await _bound(service);
      var notified = 0;
      store.addListener(() => notified++);
      store.bindUser('ada');
      store.bindTripTransport(_trip);
      expect(notified, 0);
      expect(store.trips, hasLength(3));
    });

    test('changes survive a restart with a new store', () async {
      final first = await _bound(service);
      final tripId = await first.addTrip(
        title: 'Lisbon',
        groupId: 'interrail-gang',
        start: DateTime(2027, 8, 1),
        end: DateTime(2027, 8, 5),
        currencyCode: 'EUR',
      );
      await first.saveStop(
        tripId,
        name: 'Lisbon',
        arrival: DateTime(2027, 8, 1),
        departure: DateTime(2027, 8, 3),
        hotelName: 'Lisboa Inn',
        hotelAddress: 'Lisbon, Portugal',
      );
      await first.saveStop(
        tripId,
        name: 'Porto',
        arrival: DateTime(2027, 8, 3),
        departure: DateTime(2027, 8, 5),
        hotelName: 'Porto Inn',
        hotelAddress: 'Porto, Portugal',
      );
      await first.moveStop(tripId, 1, 0);
      final stops = first.byId(tripId)!.stops;
      final optionId = await first.addTransportOption(
        tripId: tripId,
        fromStopId: stops[0].id,
        toStopId: stops[1].id,
        mode: TransportMode.train,
        company: 'CP',
        priceMinor: 2500,
        durationMinutes: 170,
        departure: DateTime(2027, 8, 3, 9),
      );
      await first.removeTrip('balkan-tour');
      first.clear(); // the app is closed

      final second = TripStore(service: service);
      addTearDown(second.dispose);
      second
        ..bindUser('ada')
        ..bindTripTransport(tripId);
      await pumpEventQueue();
      expect(second.byId('balkan-tour'), isNull);
      final trip = second.byId(tripId)!;
      expect(trip.stops.map((s) => s.name), ['Porto', 'Lisbon']);
      expect(
        second.cheapestForLeg(tripId, stops[0].id, stops[1].id)?.id,
        optionId,
      );
    });

    test('clear forgets the user and their trips', () async {
      final store = await _bound(service);
      store.clear();
      expect(store.currentUserId, isNull);
      expect(store.trips, isEmpty);
      expect(store.legsOf(_trip), isEmpty);
      store.bindUser(null);
      expect(store.trips, isEmpty);
    });

    test('a new user replaces the trips of the previous one', () async {
      final store = await _bound(service);
      store.bindUser('emre');
      expect(store.trips, isEmpty);
      await pumpEventQueue();
      expect(store.currentUserId, 'emre');
      expect(store.trips, hasLength(2));
    });
  });

  group('errors', () {
    test('a failed load shows its message and retry recovers', () async {
      service.readError = _failure;
      final store = await _bound(service);
      expect(store.isLoading, isFalse);
      expect(store.errorMessage, 'Service is down.');
      expect(store.transportError(_trip), 'Service is down.');
      expect(store.trips, isEmpty);

      service.readError = null;
      store
        ..retryTrips()
        ..retryTransport(_trip);
      expect(store.isLoading, isTrue);
      await pumpEventQueue();
      expect(store.errorMessage, isNull);
      expect(store.transportError(_trip), isNull);
      expect(store.trips, hasLength(3));
      expect(store.routeSummary(_trip).totalMinor, 3100);
    });

    test('failed writes throw and leave the data as it was', () async {
      final store = await _bound(service);
      final before = store.byId(_trip);
      service.writeError = _failure;

      await expectLater(
        store.addTrip(
          title: 'Lisbon',
          groupId: 'interrail-gang',
          start: DateTime(2027, 8, 1),
          end: DateTime(2027, 8, 5),
          currencyCode: 'EUR',
        ),
        throwsA(same(_failure)),
      );
      await expectLater(
        store.saveStop(
          _trip,
          name: 'Milan',
          arrival: DateTime(2027, 7, 18),
          departure: DateTime(2027, 7, 19),
          hotelName: '',
          hotelAddress: '',
        ),
        throwsA(same(_failure)),
      );
      await expectLater(
        store.removeStop(_trip, 'rome'),
        throwsA(same(_failure)),
      );
      await expectLater(
        store.removeTransportOption('rome-florence-bus'),
        throwsA(same(_failure)),
      );
      await expectLater(store.removeTrip(_trip), throwsA(same(_failure)));

      expect(store.trips, hasLength(3));
      expect(store.byId(_trip), before);
      expect(store.routeSummary(_trip).totalMinor, 3100);
    });

    test('a failed reorder puts the old order back', () async {
      final store = await _bound(service);
      service.writeError = _failure;
      final future = store.moveStop(_trip, 2, 0);
      // The new order shows while saving.
      expect(store.byId(_trip)!.stops.first.id, 'venice');
      await expectLater(future, throwsA(same(_failure)));
      expect(store.byId(_trip)!.stops.map((s) => s.id), [
        'rome',
        'florence',
        'venice',
      ]);
    });
  });

  group('map locations', () {
    test(
      'editing dates keeps the location, a new city or address drops it',
      () async {
        final store = await _bound(service);
        expect(store.stopById(_trip, 'rome')!.hasLocation, isTrue);

        Future<void> save({
          String name = 'Rome',
          String address = 'Rome, Italy',
        }) => store.saveStop(
          _trip,
          stopId: 'rome',
          name: name,
          arrival: DateTime(2027, 7, 12),
          departure: DateTime(2027, 7, 13),
          hotelName: 'Hotel Roma',
          hotelAddress: address,
        );
        await save();
        expect(store.stopById(_trip, 'rome')!.latitude, 41.9028);
        await save(address: 'Via Nazionale 7, Rome');
        expect(store.stopById(_trip, 'rome')!.hasLocation, isFalse);
      },
    );

    test('found locations are saved only for stops without one', () async {
      final store = await _bound(service);
      await store.saveStop(
        _trip,
        stopId: 'rome',
        name: 'Roma',
        arrival: DateTime(2027, 7, 12),
        departure: DateTime(2027, 7, 14),
        hotelName: 'Hotel Roma',
        hotelAddress: 'Rome, Italy',
      );
      final writes = service.writeCount;
      await store.saveStopLocations(_trip, {
        'rome': (latitude: 41.9, longitude: 12.5),
        'florence': (latitude: 0, longitude: 0),
        'gone': (latitude: 1, longitude: 1),
      });
      expect(service.writeCount, writes + 1);
      expect(store.stopById(_trip, 'rome')!.latitude, 41.9);
      expect(store.stopById(_trip, 'florence')!.latitude, 43.7696);

      await store.saveStopLocations(_trip, {
        'rome': (latitude: 1, longitude: 1),
      });
      expect(service.writeCount, writes + 1);
    });
  });

  group('input parsing', () {
    test('money accepts dot decimals only', () {
      expect(parseMoneyMinor('19'), 1900);
      expect(parseMoneyMinor('19.5'), 1950);
      expect(parseMoneyMinor('19.05'), 1905);
      expect(parseMoneyMinor('19,50'), isNull);
      expect(parseMoneyMinor('-3'), isNull);
      expect(parseMoneyMinor('abc'), isNull);
      expect(parseMoneyMinor('1.234'), isNull);
    });

    test('duration accepts minutes, h/m and clock forms', () {
      expect(parseDurationMinutes('95'), 95);
      expect(parseDurationMinutes('1h 35m'), 95);
      expect(parseDurationMinutes('2h'), 120);
      expect(parseDurationMinutes('45m'), 45);
      expect(parseDurationMinutes('1:35'), 95);
      expect(parseDurationMinutes('soon'), isNull);
      expect(TripFormat.duration(95), '1h 35m');
    });
  });
}
