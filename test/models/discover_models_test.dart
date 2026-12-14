import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/demo_seed_data.dart';
import 'package:tripmate/models/activity.dart';
import 'package:tripmate/models/geo_distance.dart';
import 'package:tripmate/models/nearby_place.dart';
import 'package:tripmate/models/place_log.dart';
import 'package:tripmate/models/place_type.dart';

void main() {
  group('PlaceType', () {
    test('parses known values regardless of case and spaces', () {
      expect(PlaceType.fromString('food'), PlaceType.food);
      expect(PlaceType.fromString(' Food '), PlaceType.food);
      expect(PlaceType.fromString('ACTIVITY'), PlaceType.activity);
    });

    test('falls back to activity for unknown or missing values', () {
      expect(PlaceType.fromString(null), PlaceType.activity);
      expect(PlaceType.fromString(''), PlaceType.activity);
      expect(PlaceType.fromString('museum'), PlaceType.activity);
      expect(PlaceType.fromString(7), PlaceType.activity);
    });

    test('keeps the labels shown in the UI', () {
      expect(PlaceType.food.label, 'Food');
      expect(PlaceType.activity.label, 'Activity');
    });
  });

  group('Activity', () {
    final activity = Activity(
      id: 'a1',
      tripId: 'trip-1',
      stopId: 'rome',
      start: DateTime.utc(2027, 7, 12, 6).toLocal(),
      title: 'Colosseum tour',
      location: 'Piazza del Colosseo',
      note: 'Bring water',
    );

    test('an empty map does not crash and uses safe defaults', () {
      final parsed = Activity.fromMap(const {});
      expect(parsed.id, '');
      expect(parsed.tripId, '');
      expect(parsed.stopId, '');
      expect(parsed.title, '');
      expect(parsed.start, DateTime.fromMillisecondsSinceEpoch(0));
      expect(parsed.location, isNull);
      expect(parsed.note, isNull);
    });

    test('null and wrongly typed fields fall back instead of throwing', () {
      final parsed = Activity.fromMap(const {
        'id': 5,
        'tripId': null,
        'start': 'not a date',
        'title': ['x'],
        'location': '   ',
        'note': 12,
      });
      expect(parsed.id, '');
      expect(parsed.tripId, '');
      expect(parsed.start, DateTime.fromMillisecondsSinceEpoch(0));
      expect(parsed.title, '');
      expect(parsed.location, isNull);
      expect(parsed.note, isNull);
    });

    test('the document id argument wins over the map id', () {
      final parsed = Activity.fromMap(const {'id': 'old'}, id: 'doc-id');
      expect(parsed.id, 'doc-id');
    });

    test('toMap includes the id and stores start as UTC ISO text', () {
      final map = activity.toMap();
      expect(map['id'], 'a1');
      expect(map['start'], '2027-07-12T06:00:00.000Z');
    });

    test('survives a map and json round trip', () {
      expect(Activity.fromMap(activity.toMap()), activity);
      expect(Activity.fromJson(activity.toJson()), activity);
    });

    test('copyWith changes and clears fields', () {
      final changed = activity.copyWith(title: 'Night tour', clearNote: true);
      expect(changed.title, 'Night tour');
      expect(changed.note, isNull);
      expect(changed.location, activity.location);
      expect(activity.copyWith(), activity);
    });

    test('equal activities have equal hash codes', () {
      final copy = Activity.fromMap(activity.toMap());
      expect(copy == activity, isTrue);
      expect(copy.hashCode, activity.hashCode);
      expect(activity.copyWith(stopId: 'florence') == activity, isFalse);
    });
  });

  group('PlaceLog', () {
    const log = PlaceLog(
      id: 'log-1',
      tripId: 'trip-1',
      stopId: 'rome',
      name: 'Da Enzo al 29',
      type: PlaceType.food,
      rating: 5,
      authorId: 'naz',
      placeId: 'rome-da-enzo',
      note: 'Best cacio e pepe.',
      location: 'Trastevere',
      imageUrl: 'https://example.com/enzo.jpg',
    );

    test('an empty map does not crash and uses safe defaults', () {
      final parsed = PlaceLog.fromMap(const {});
      expect(parsed.id, '');
      expect(parsed.name, '');
      expect(parsed.type, PlaceType.activity);
      expect(parsed.rating, 1);
      expect(parsed.authorId, '');
      expect(parsed.placeId, isNull);
      expect(parsed.note, isNull);
      expect(parsed.location, isNull);
      expect(parsed.imageUrl, isNull);
    });

    test('keeps the rating between 1 and 5', () {
      expect(PlaceLog.fromMap(const {'rating': 0}).rating, 1);
      expect(PlaceLog.fromMap(const {'rating': null}).rating, 1);
      expect(PlaceLog.fromMap(const {'rating': 99}).rating, 5);
      expect(PlaceLog.fromMap(const {'rating': -3}).rating, 1);
      expect(PlaceLog.fromMap(const {'rating': '4'}).rating, 4);
      expect(PlaceLog.fromMap(const {'rating': 'great'}).rating, 1);
    });

    test('null and wrongly typed fields fall back instead of throwing', () {
      final parsed = PlaceLog.fromMap(const {
        'name': 3,
        'type': true,
        'authorId': null,
        'placeId': '',
        'imageUrl': {'url': 'x'},
      });
      expect(parsed.name, '');
      expect(parsed.type, PlaceType.activity);
      expect(parsed.authorId, '');
      expect(parsed.placeId, isNull);
      expect(parsed.imageUrl, isNull);
    });

    test('toMap includes the id and stores the type name', () {
      final map = log.toMap();
      expect(map['id'], 'log-1');
      expect(map['type'], 'food');
      expect(map['rating'], 5);
    });

    test('survives a map and json round trip', () {
      expect(PlaceLog.fromMap(log.toMap()), log);
      expect(PlaceLog.fromJson(log.toJson()), log);
    });

    test('copyWith changes, clamps and clears fields', () {
      final changed = log.copyWith(rating: 9, clearImageUrl: true);
      expect(changed.rating, 5);
      expect(changed.imageUrl, isNull);
      expect(changed.name, log.name);
      expect(log.copyWith(), log);
    });

    test('equal logs have equal hash codes', () {
      final copy = PlaceLog.fromMap(log.toMap());
      expect(copy == log, isTrue);
      expect(copy.hashCode, log.hashCode);
      expect(log.copyWith(rating: 3) == log, isFalse);
    });
  });

  group('NearbyPlace', () {
    const place = NearbyPlace(
      id: 'cesme-kumru',
      cityKey: 'cesme',
      stopId: 'cesme',
      name: 'Kumru by the harbour',
      type: PlaceType.food,
      distanceMeters: 300,
      description: 'The local sausage-and-cheese sandwich.',
    );

    test('normalizeCityKey turns Turkish city names into ASCII keys', () {
      expect(NearbyPlace.normalizeCityKey('Çeşme'), 'cesme');
      expect(NearbyPlace.normalizeCityKey('İstanbul'), 'istanbul');
      expect(NearbyPlace.normalizeCityKey('I\u0307stanbul'), 'istanbul');
      expect(NearbyPlace.normalizeCityKey('IĞDIR'), 'igdir');
      expect(
        NearbyPlace.normalizeCityKey('Muğla Ödemiş Üsküdar'),
        'mugla odemis uskudar',
      );
      expect(
        NearbyPlace.normalizeCityKey('  Ayvalık   Merkez  '),
        'ayvalik merkez',
      );
      expect(NearbyPlace.normalizeCityKey('Rome'), 'rome');
      expect(NearbyPlace.normalizeCityKey(''), '');
    });

    test('tripId and stopId may be null', () {
      expect(place.tripId, isNull);
      final parsed = NearbyPlace.fromMap(const {
        'id': 'p1',
        'cityKey': 'rome',
        'tripId': null,
        'stopId': null,
      });
      expect(parsed.tripId, isNull);
      expect(parsed.stopId, isNull);
    });

    test('a negative distance becomes 0', () {
      final parsed = NearbyPlace.fromMap(const {'distanceMeters': -50});
      expect(parsed.distanceMeters, 0);
      expect(place.copyWith(distanceMeters: -1).distanceMeters, 0);
    });

    test('an empty map does not crash and uses safe defaults', () {
      final parsed = NearbyPlace.fromMap(const {});
      expect(parsed.id, '');
      expect(parsed.cityKey, '');
      expect(parsed.tripId, isNull);
      expect(parsed.stopId, isNull);
      expect(parsed.name, '');
      expect(parsed.type, PlaceType.activity);
      expect(parsed.distanceMeters, 0);
      expect(parsed.description, '');
    });

    test('null and wrongly typed fields fall back instead of throwing', () {
      final parsed = NearbyPlace.fromMap(const {
        'cityKey': 42,
        'tripId': 3,
        'name': null,
        'distanceMeters': 'far',
        'description': false,
      });
      expect(parsed.cityKey, '');
      expect(parsed.tripId, isNull);
      expect(parsed.name, '');
      expect(parsed.distanceMeters, 0);
      expect(parsed.description, '');
    });

    test('fromMap normalizes the stored city key', () {
      final parsed = NearbyPlace.fromMap(const {'cityKey': ' Çeşme '});
      expect(parsed.cityKey, 'cesme');
    });

    test('toMap includes the id and city key', () {
      final map = place.toMap();
      expect(map['id'], 'cesme-kumru');
      expect(map['cityKey'], 'cesme');
      expect(map['tripId'], isNull);
      expect(map['type'], 'food');
    });

    test('survives a map and json round trip', () {
      expect(NearbyPlace.fromMap(place.toMap()), place);
      expect(NearbyPlace.fromJson(place.toJson()), place);
    });

    test('copyWith changes and clears fields', () {
      final withTrip = place.copyWith(tripId: 'izmir-weekend');
      expect(withTrip.tripId, 'izmir-weekend');
      expect(withTrip.copyWith(clearTripId: true), place);
      expect(place.copyWith(clearStopId: true).stopId, isNull);
      expect(place.copyWith(), place);
    });

    test('equal places have equal hash codes', () {
      final copy = NearbyPlace.fromMap(place.toMap());
      expect(copy == place, isTrue);
      expect(copy.hashCode, place.hashCode);
      expect(place.copyWith(name: 'Other') == place, isFalse);
    });
  });

  group('demo seed data', () {
    test('every activity parses and round-trips', () {
      expect(DemoSeedData.activities, isNotEmpty);
      for (final map in DemoSeedData.activities) {
        final activity = Activity.fromMap(map);
        expect(activity.id, isNotEmpty);
        expect(activity.tripId, isNotEmpty);
        expect(activity.stopId, isNotEmpty);
        expect(activity.title, isNotEmpty);
        expect(activity.toMap()['start'], map['start']);
        expect(Activity.fromMap(activity.toMap()), activity);
      }
    });

    test('every place log parses with a valid rating', () {
      expect(DemoSeedData.placeLogs, isNotEmpty);
      for (final map in DemoSeedData.placeLogs) {
        final log = PlaceLog.fromMap(map);
        expect(log.id, isNotEmpty);
        expect(log.name, isNotEmpty);
        expect(log.authorId, isNotEmpty);
        expect(log.rating, inInclusiveRange(1, 5));
        expect(log.type.name, map['type']);
        expect(PlaceLog.fromMap(log.toMap()), log);
      }
    });

    test('every nearby place parses with a normalized city key', () {
      expect(DemoSeedData.nearbyPlaces, isNotEmpty);
      for (final map in DemoSeedData.nearbyPlaces) {
        final place = NearbyPlace.fromMap(map);
        expect(place.id, isNotEmpty);
        expect(place.cityKey, isNotEmpty);
        expect(place.cityKey, NearbyPlace.normalizeCityKey(place.cityKey));
        expect(place.tripId, isNull);
        expect(place.distanceMeters, greaterThanOrEqualTo(0));
        expect(place.type.name, map['type']);
        expect(NearbyPlace.fromMap(place.toMap()), place);
      }
    });

    test('every nearby place has a location in its own city', () {
      for (final map in DemoSeedData.nearbyPlaces) {
        final place = NearbyPlace.fromMap(map);
        expect(place.hasLocation, isTrue, reason: place.id);
        final sameCity = DemoSeedData.nearbyPlaces
            .map(NearbyPlace.fromMap)
            .where((other) => other.cityKey == place.cityKey);
        for (final other in sameCity) {
          // Places of one city are a short trip apart, never in another city.
          expect(
            haversineMeters(
              place.latitude!,
              place.longitude!,
              other.latitude!,
              other.longitude!,
            ),
            lessThan(15000),
            reason: '${place.id} to ${other.id}',
          );
        }
      }
    });

    test('the Çeşme catalog is found by its normalized key', () {
      final key = NearbyPlace.normalizeCityKey('Çeşme');
      final places = DemoSeedData.nearbyPlaces
          .map(NearbyPlace.fromMap)
          .where((place) => place.cityKey == key);
      expect(places, isNotEmpty);
    });
  });

  group('NearbyPlace location', () {
    const located = NearbyPlace(
      id: 'rome-pantheon',
      cityKey: 'rome',
      name: 'Pantheon',
      type: PlaceType.activity,
      distanceMeters: 999,
      description: 'Roman temple with the open dome.',
      latitude: 41.8986,
      longitude: 12.4769,
    );

    test('haversine gives 0 for the same point', () {
      expect(haversineMeters(41.9, 12.5, 41.9, 12.5), 0);
    });

    test('haversine matches known distances', () {
      // One degree of latitude is about 111.2 km everywhere.
      expect(haversineMeters(0, 0, 1, 0), closeTo(111195, 10));
      // Colosseum to Trevi Fountain is about 1.4 km.
      expect(
        haversineMeters(41.8902, 12.4922, 41.9009, 12.4833),
        closeTo(1400, 100),
      );
    });

    test('haversine is the same in both directions', () {
      expect(
        haversineMeters(41.89, 12.49, 43.77, 11.25),
        closeTo(haversineMeters(43.77, 11.25, 41.89, 12.49), 0.001),
      );
    });

    test('distanceFrom measures from the given point', () {
      // Colosseum to Pantheon is about 1.6 km.
      expect(located.distanceFrom(41.8902, 12.4922), closeTo(1575, 50));
    });

    test('distanceFrom falls back to the stored distance without location', () {
      final unlocated = located.copyWith(clearLocation: true);
      expect(unlocated.hasLocation, isFalse);
      expect(unlocated.distanceFrom(41.8902, 12.4922), 999);
    });

    test('coordinates survive a map round trip', () {
      final map = located.toMap();
      expect(map['latitude'], 41.8986);
      expect(map['longitude'], 12.4769);
      expect(NearbyPlace.fromMap(map), located);
    });

    test('a place without coordinates leaves them out of the map', () {
      final map = located.copyWith(clearLocation: true).toMap();
      expect(map.containsKey('latitude'), isFalse);
      expect(map.containsKey('longitude'), isFalse);
    });

    test('invalid or half coordinates are dropped', () {
      expect(
        NearbyPlace.fromMap(const {'latitude': 95, 'longitude': 12}).hasLocation,
        isFalse,
      );
      expect(NearbyPlace.fromMap(const {'latitude': 41.9}).hasLocation, isFalse);
      expect(
        NearbyPlace.fromMap(const {
          'latitude': '41.9',
          'longitude': '12.5',
        }).hasLocation,
        isTrue,
      );
    });
  });
}
