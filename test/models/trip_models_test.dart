import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/demo_seed_data.dart';
import 'package:tripmate/models/city_stop.dart';
import 'package:tripmate/models/transport_option.dart';
import 'package:tripmate/models/trip.dart';

void main() {
  group('CityStop', () {
    final rome = CityStop(
      id: 'rome',
      name: 'Rome',
      arrival: DateTime(2027, 7, 12),
      departure: DateTime(2027, 7, 14),
      hotelName: 'Hotel Roma',
      hotelAddress: 'Rome, Italy',
    );

    test('an empty map does not crash and uses safe defaults', () {
      final stop = CityStop.fromMap({});
      expect(stop.id, '');
      expect(stop.name, 'Unnamed city');
      expect(stop.arrival, DateTime(2000, 1, 1));
      expect(stop.departure, stop.arrival);
      expect(stop.hotelName, '');
      expect(stop.hotelAddress, '');
    });

    test('null and wrongly typed fields fall back instead of throwing', () {
      final stop = CityStop.fromMap({
        'id': 7,
        'name': null,
        'arrival': 'soon',
        'departure': false,
        'hotelName': ['Hotel'],
        'hotelAddress': null,
      });
      expect(stop.id, '');
      expect(stop.name, 'Unnamed city');
      expect(stop.arrival, DateTime(2000, 1, 1));
      expect(stop.departure, DateTime(2000, 1, 1));
      expect(stop.hotelName, '');
    });

    test('a departure before the arrival is moved to the arrival', () {
      final stop = CityStop.fromMap({
        'arrival': '2027-07-14',
        'departure': '2027-07-12',
      });
      expect(stop.arrival, DateTime(2027, 7, 14));
      expect(stop.departure, DateTime(2027, 7, 14));
    });

    test('a single valid day is used for both dates', () {
      final noDeparture = CityStop.fromMap({'arrival': '2027-07-12'});
      expect(noDeparture.departure, DateTime(2027, 7, 12));

      final noArrival = CityStop.fromMap({'departure': '2027-07-14'});
      expect(noArrival.arrival, DateTime(2027, 7, 14));
      expect(noArrival.departure, DateTime(2027, 7, 14));
    });

    test('dates round-trip as calendar days', () {
      final map = rome.toMap();
      expect(map['arrival'], '2027-07-12');
      expect(map['departure'], '2027-07-14');
      expect(CityStop.fromMap(map), rome);
      expect(CityStop.fromJson(rome.toJson()).hashCode, rome.hashCode);
    });

    test('the id argument wins over the id field in the map', () {
      expect(CityStop.fromMap({'id': 'from-map'}, id: 'given').id, 'given');
    });

    test('copyWith changes only the given fields', () {
      final edited = rome.copyWith(hotelName: 'Hotel Trastevere');
      expect(edited.hotelName, 'Hotel Trastevere');
      expect(edited.name, rome.name);
      expect(edited, isNot(rome));
      expect(rome.copyWith(), rome);
    });
  });

  group('Trip', () {
    final trip = Trip(
      id: 'trip-a',
      title: 'Interrail Summer',
      groupId: 'interrail-gang',
      ownerId: 'ada',
      memberIds: const ['ada', 'naz'],
      start: DateTime(2027, 7, 12),
      end: DateTime(2027, 7, 19),
      currencyCode: 'EUR',
      stops: [
        CityStop(
          id: 'rome',
          name: 'Rome',
          arrival: DateTime(2027, 7, 12),
          departure: DateTime(2027, 7, 14),
          hotelName: 'Hotel Roma',
          hotelAddress: 'Rome, Italy',
        ),
      ],
      imageUrl: 'https://example.com/rome.jpg',
      createdAt: DateTime.utc(2026, 12, 1, 10).toLocal(),
    );

    test('an empty map does not crash and uses safe defaults', () {
      final empty = Trip.fromMap({});
      expect(empty.id, '');
      expect(empty.title, 'Untitled trip');
      expect(empty.groupId, '');
      expect(empty.ownerId, '');
      expect(empty.memberIds, isEmpty);
      expect(empty.start, DateTime(2000, 1, 1));
      expect(empty.end, empty.start);
      expect(empty.currencyCode, 'EUR');
      expect(empty.stops, isEmpty);
      expect(empty.coverAsset, isNull);
      expect(empty.imageUrl, isNull);
      expect(empty.createdAt, isNull);
    });

    test('null and wrongly typed fields fall back instead of throwing', () {
      final broken = Trip.fromMap({
        'title': 42,
        'memberIds': 'ada',
        'start': null,
        'end': {},
        'currencyCode': null,
        'stops': 'rome',
        'coverAsset': '  ',
        'createdAt': 'yesterday',
      });
      expect(broken.title, 'Untitled trip');
      expect(broken.memberIds, isEmpty);
      expect(broken.stops, isEmpty);
      expect(broken.coverAsset, isNull);
      expect(broken.createdAt, isNull);
    });

    test('broken stops are skipped and the route order is kept', () {
      final parsed = Trip.fromMap({
        'stops': [
          {'id': 'rome', 'name': 'Rome'},
          null,
          'florence',
          12,
          <Object?, Object?>{'id': 'venice', 'name': 'Venice', 3: 'x'},
        ],
      });
      expect(parsed.stops.map((stop) => stop.id), ['rome', 'venice']);
    });

    test('memberIds keeps only valid IDs', () {
      final parsed = Trip.fromMap({
        'memberIds': ['ada', null, 5, ' ', 'naz'],
      });
      expect(parsed.memberIds, ['ada', 'naz']);
    });

    test('memberIds and stops cannot be changed after parsing', () {
      final parsed = Trip.fromMap(trip.toMap());
      expect(() => parsed.memberIds.add('ata'), throwsUnsupportedError);
      expect(() => parsed.stops.clear(), throwsUnsupportedError);
    });

    test('an end before the start is moved to the start', () {
      final parsed = Trip.fromMap({'start': '2027-07-19', 'end': '2027-07-12'});
      expect(parsed.start, DateTime(2027, 7, 19));
      expect(parsed.end, DateTime(2027, 7, 19));
    });

    test('toMap and fromMap round-trip to an equal trip', () {
      final map = trip.toMap();
      expect(map['start'], '2027-07-12');
      expect(map['end'], '2027-07-19');
      expect(map['createdAt'], '2026-12-01T10:00:00.000Z');
      expect(Trip.fromMap(map), trip);
      expect(Trip.fromJson(trip.toJson()).hashCode, trip.hashCode);
    });

    test('createdAt accepts a Firestore Timestamp', () {
      final moment = DateTime.utc(2026, 12, 1, 10);
      final parsed = Trip.fromMap({'createdAt': Timestamp.fromDate(moment)});
      expect(parsed.createdAt, moment.toLocal());
    });

    test('the id argument wins over the id field in the map', () {
      expect(Trip.fromMap({'id': 'from-map'}, id: 'doc-id').id, 'doc-id');
    });

    test('copyWith changes only the given fields', () {
      final edited = trip.copyWith(title: 'Winter trip', stops: []);
      expect(edited.title, 'Winter trip');
      expect(edited.stops, isEmpty);
      expect(edited.memberIds, trip.memberIds);
      expect(edited.createdAt, trip.createdAt);
      expect(edited, isNot(trip));
      expect(trip.copyWith(), trip);
    });

    test('every seed trip survives a round trip unchanged', () {
      for (final map in DemoSeedData.trips) {
        expect(Trip.fromMap(map).toMap(), map);
      }
    });
  });

  group('TransportMode', () {
    test('parses known values regardless of case and spaces', () {
      expect(TransportMode.fromString('train'), TransportMode.train);
      expect(TransportMode.fromString(' Flight '), TransportMode.flight);
    });

    test('falls back to bus for unknown or missing values', () {
      expect(TransportMode.fromString(null), TransportMode.bus);
      expect(TransportMode.fromString('ferry'), TransportMode.bus);
      expect(TransportMode.fromString(1), TransportMode.bus);
    });
  });

  group('TransportOption', () {
    final option = TransportOption(
      id: 'rome-florence-train',
      tripId: 'interrail-summer',
      fromStopId: 'rome',
      toStopId: 'florence',
      mode: TransportMode.train,
      company: 'Italo',
      priceMinor: 2900,
      durationMinutes: 95,
      departure: DateTime.utc(2027, 7, 14, 6, 10).toLocal(),
    );

    test('missing, null and unknown fields use safe defaults', () {
      for (final map in <Map<String, dynamic>>[
        {},
        {
          'mode': 'ferry',
          'company': null,
          'priceMinor': null,
          'durationMinutes': 'long',
          'departure': 'later',
        },
      ]) {
        final parsed = TransportOption.fromMap(map);
        expect(parsed.id, '');
        expect(parsed.mode, TransportMode.bus);
        expect(parsed.company, '');
        expect(parsed.priceMinor, 0);
        expect(parsed.durationMinutes, 0);
        expect(parsed.departure.millisecondsSinceEpoch, 0);
      }
    });

    test('negative price and duration become 0', () {
      final parsed = TransportOption.fromMap({
        'priceMinor': -1900,
        'durationMinutes': -5,
      });
      expect(parsed.priceMinor, 0);
      expect(parsed.durationMinutes, 0);
    });

    test('toMap and fromMap round-trip to an equal option', () {
      final map = option.toMap();
      expect(map['mode'], 'train');
      expect(map['departure'], '2027-07-14T06:10:00.000Z');
      final parsed = TransportOption.fromMap(map);
      expect(parsed, option);
      expect(parsed.departure.isUtc, isFalse);
      expect(
        TransportOption.fromJson(option.toJson()).hashCode,
        option.hashCode,
      );
    });

    test('the id argument wins over the id field in the map', () {
      final parsed = TransportOption.fromMap({'id': 'from-map'}, id: 'doc-id');
      expect(parsed.id, 'doc-id');
    });

    test('isFor matches only the same directed leg', () {
      expect(option.isFor('interrail-summer', 'rome', 'florence'), isTrue);
      expect(option.isFor('interrail-summer', 'florence', 'rome'), isFalse);
      expect(option.isFor('balkan-tour', 'rome', 'florence'), isFalse);
    });

    test('copyWith changes only the given fields', () {
      final edited = option.copyWith(priceMinor: 3500);
      expect(edited.priceMinor, 3500);
      expect(edited.company, option.company);
      expect(edited, isNot(option));
      expect(option.copyWith(), option);
    });

    test('every seed option survives a round trip unchanged', () {
      for (final map in DemoSeedData.transportOptions) {
        expect(TransportOption.fromMap(map).toMap(), map);
      }
    });
  });
}
