import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/demo_fixtures.dart';
import 'package:tripmate/data/demo_models.dart' as demo;
import 'package:tripmate/data/demo_seed_data.dart';
import 'package:tripmate/data/trip_store.dart';
import 'package:tripmate/models/models.dart';

void main() {
  group('models barrel', () {
    test('exposes all typed domain models and enums from a single import', () {
      const prefs = UserPreferences.defaults();
      expect(UserPreferences.fromJson(prefs.toJson()), prefs);

      expect(InviteResult.values, isNotEmpty);
      expect(JoinResult.values, isNotEmpty);
      expect(TransportMode.values, isNotEmpty);
      expect(PlaceType.values, isNotEmpty);
      expect(SplitType.values, isNotEmpty);

      const settlement = Settlement(
        fromUserId: 'arda',
        toUserId: 'ata',
        amountMinor: 2100,
      );
      expect(Settlement.fromJson(settlement.toJson()), settlement);
      expect(parseString('  ok  '), 'ok');
    });

    test('demo_models re-exports canonical model classes used by fixtures', () {
      expect(demo.demoUsers['ada'], isA<AppUser>());
      expect(DemoFixtures.groups, everyElement(isA<Group>()));
      expect(DemoFixtures.trips, everyElement(isA<Trip>()));
      for (final trip in DemoFixtures.trips) {
        expect(trip.stops, everyElement(isA<CityStop>()));
        expect(Trip.fromJson(trip.toJson()), trip);
      }
      for (final group in DemoFixtures.groups) {
        expect(Group.fromJson(group.toJson()), group);
      }
    });

    test(
      'TripStore route legs reference the trip CityStop instances directly',
      () async {
        final store = TripStore();
        await pumpEventQueue(); // the sample trips arrive
        final trip = store.byId('interrail-summer')!;
        final legs = store.legsOf(trip.id);

        expect(legs, hasLength(trip.stops.length - 1));
        for (var i = 0; i < legs.length; i++) {
          expect(identical(legs[i].from, trip.stops[i]), isTrue);
          expect(identical(legs[i].to, trip.stops[i + 1]), isTrue);
        }

        final summary = store.routeSummary(trip.id);
        expect(summary, isA<RouteCostSummary>());
        expect(summary.legCount, legs.length);
      },
    );

    test(
      'parses and round-trips every DemoSeedData record via barrel models',
      () {
        final users = [
          for (final raw in DemoSeedData.demoUsers) AppUser.fromJson(raw),
        ];
        expect(users, hasLength(DemoSeedData.demoUsers.length));
        for (final user in users) {
          expect(AppUser.fromJson(user.toJson()), user);
        }

        final groups = [
          for (final raw in DemoSeedData.groups) Group.fromJson(raw),
        ];
        expect(groups, hasLength(DemoSeedData.groups.length));
        for (final group in groups) {
          expect(Group.fromJson(group.toJson()), group);
        }

        final trips = [
          for (final raw in DemoSeedData.trips) Trip.fromJson(raw),
        ];
        expect(trips, hasLength(DemoSeedData.trips.length));
        for (final trip in trips) {
          expect(trip.stops, isNotEmpty);
          expect(Trip.fromJson(trip.toJson()), trip);
        }

        final options = [
          for (final raw in DemoSeedData.transportOptions)
            TransportOption.fromJson(raw),
        ];
        expect(options, hasLength(DemoSeedData.transportOptions.length));
        for (final option in options) {
          expect(TransportOption.fromJson(option.toJson()), option);
        }

        final activities = [
          for (final raw in DemoSeedData.activities) Activity.fromJson(raw),
        ];
        expect(activities, hasLength(DemoSeedData.activities.length));
        for (final activity in activities) {
          expect(Activity.fromJson(activity.toJson()), activity);
        }

        final logs = [
          for (final raw in DemoSeedData.placeLogs) PlaceLog.fromJson(raw),
        ];
        expect(logs, hasLength(DemoSeedData.placeLogs.length));
        for (final log in logs) {
          expect(PlaceLog.fromJson(log.toJson()), log);
        }

        final expenses = [
          for (final raw in DemoSeedData.expenses) Expense.fromJson(raw),
        ];
        expect(expenses, hasLength(DemoSeedData.expenses.length));
        for (final expense in expenses) {
          expect(Expense.fromJson(expense.toJson()), expense);
        }

        final nearby = [
          for (final raw in DemoSeedData.nearbyPlaces)
            NearbyPlace.fromJson(raw),
        ];
        expect(nearby, hasLength(DemoSeedData.nearbyPlaces.length));
        for (final place in nearby) {
          expect(NearbyPlace.fromJson(place.toJson()), place);
        }
      },
    );
  });
}
