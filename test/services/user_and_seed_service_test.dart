import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:tripmate/app/step22_routes.dart';
import 'package:tripmate/data/demo_seed_data.dart';
import 'package:tripmate/data/settings_provider.dart';
import 'package:tripmate/models/models.dart';
import 'package:tripmate/services/seed_service.dart';
import 'package:tripmate/services/service_exception.dart';
import 'package:tripmate/services/user_service.dart';

import '../helpers/fake_auth_service.dart';
import '../helpers/fake_preferences_service.dart';
import '../helpers/fake_user_service.dart';
import '../helpers/test_app.dart';

void main() {
  group('service_exception', () {
    test('DataServiceException and AuthFailureException format messages', () {
      const dataNoCode = DataServiceException('Sync failed.');
      const dataWithCode = DataServiceException(
        'Access denied.',
        code: 'permission-denied',
      );
      const authNoCode = AuthFailureException('Invalid login.');
      const authWithCode = AuthFailureException(
        'Wrong password.',
        code: 'wrong-password',
      );

      expect(dataNoCode.toString(), 'DataServiceException: Sync failed.');
      expect(
        dataWithCode.toString(),
        'DataServiceException(permission-denied): Access denied.',
      );
      expect(authNoCode.toString(), 'AuthFailureException: Invalid login.');
      expect(
        authWithCode.toString(),
        'AuthFailureException(wrong-password): Wrong password.',
      );
    });

    test('mapFirestoreException maps known FirebaseException codes', () {
      const codes = [
        'permission-denied',
        'unavailable',
        'deadline-exceeded',
        'not-found',
        'unauthenticated',
        'already-exists',
        'aborted',
        'resource-exhausted',
        'cancelled',
        'failed-precondition',
        'invalid-argument',
      ];

      for (final code in codes) {
        final raw = FirebaseException(
          plugin: 'cloud_firestore',
          code: code,
          message: 'raw $code',
        );
        final mapped = mapFirestoreException(raw);
        expect(mapped.code, code);
        expect(mapped.cause, same(raw));
        expect(mapped.message, isNotEmpty);
        expect(
          mapped.message,
          isNot('Could not sync with server. Please try again.'),
        );
      }
    });

    test('mapFirestoreException preserves existing DataServiceException and uses fallback for unknown errors', () {
      const existing = DataServiceException('Already mapped', code: 'custom');
      expect(mapFirestoreException(existing), same(existing));

      final unknownFirebase = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'internal',
      );
      final mappedFirebase = mapFirestoreException(
        unknownFirebase,
        fallback: 'Custom fallback.',
      );
      expect(mappedFirebase.message, 'Custom fallback.');
      expect(mappedFirebase.code, 'internal');
      expect(mappedFirebase.cause, same(unknownFirebase));

      final genericError = StateError('boom');
      final mappedGeneric = mapFirestoreException(genericError);
      expect(
        mappedGeneric.message,
        'Could not sync with server. Please try again.',
      );
      expect(mappedGeneric.code, isNull);
      expect(mappedGeneric.cause, same(genericError));
    });
  });

  group('Firestore service lazy initialization', () {
    test(
      'services instantiate without Firebase and short-circuit blank reads',
      () async {
        final userService = FirestoreUserService();
        final seedService = FirestoreSeedService();

        expect(userService, isA<UserService>());
        expect(seedService, isA<SeedService>());
        expect(await userService.getUser('   '), isNull);
        expect(await userService.watchUser('').first, isNull);
        expect(await userService.getUsersByIds(const []), isEmpty);
        expect(await userService.getUsersByIds(const [' ', '']), isEmpty);
        expect(await userService.findByUsername('  @  '), isNull);
        expect(
          () => userService.upsertUser(
            const AppUser(
              id: '  ',
              username: 'blank',
              displayName: 'Blank',
              email: 'blank@example.com',
            ),
          ),
          throwsA(isA<DataServiceException>()),
        );
        expect(
          () => userService.updateDefaultCurrency('', 'EUR'),
          throwsA(isA<DataServiceException>()),
        );
      },
    );
  });

  group('FakeUserService', () {
    late FakeUserService service;

    setUp(() {
      service = FakeUserService.seeded();
    });

    tearDown(() async {
      await service.dispose();
    });

    test('seeded factory loads all DemoSeedData users', () async {
      expect(service.users, hasLength(DemoSeedData.demoUsers.length));
      final ada = await service.getUser('ada');
      expect(ada, isNotNull);
      expect(ada!.username, 'adasarabil');
      expect(await service.getUser('missing'), isNull);
      expect(await service.getUser('   '), isNull);
    });

    test(
      'getUsersByIds deduplicates, preserves order, and handles >10 IDs',
      () async {
        final extraUsers = [
          for (var i = 0; i < 15; i++)
            AppUser(
              id: 'user-$i',
              username: 'user$i',
              displayName: 'User $i',
              email: 'user$i@example.com',
            ),
        ];
        for (final user in extraUsers) {
          await service.upsertUser(user);
        }

        expect(await service.getUsersByIds(const []), isEmpty);

        final requested = [
          'user-12',
          'ada',
          'missing',
          'user-12',
          '  ',
          for (var i = 0; i < 11; i++) 'user-$i',
        ];
        final result = await service.getUsersByIds(requested);
        expect(result.map((u) => u.id).toList(), [
          'user-12',
          'ada',
          for (var i = 0; i < 11; i++) 'user-$i',
        ]);
      },
    );

    test('findByUsername is case-insensitive and strips leading @', () async {
      final found = await service.findByUsername('  @AdaSarabil ');
      expect(found?.id, 'ada');
      expect(await service.findByUsername('nazzagli'), isNotNull);
      expect(await service.findByUsername('unknown'), isNull);
      expect(await service.findByUsername(' @ '), isNull);
    });

    test('watchUser emits initial profile and live updates', () async {
      final events = <AppUser?>[];
      final sub = service.watchUser('ada').listen(events.add);
      await Future<void>.delayed(Duration.zero);

      await service.updateDefaultCurrency('ada', 'try');
      await service.upsertUser(
        (await service.getUser('ada'))!.copyWith(displayName: 'Ada Updated'),
      );
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(events, hasLength(3));
      expect(events[0]?.defaultCurrencyCode, 'EUR');
      expect(events[1]?.defaultCurrencyCode, 'TRY');
      expect(events[2]?.displayName, 'Ada Updated');
    });

    test(
      'upsertUser and updateDefaultCurrency validate inputs and errors',
      () async {
        await service.updateDefaultCurrency('ada', 'invalid');
        expect((await service.getUser('ada'))?.defaultCurrencyCode, 'EUR');

        await expectLater(
          service.updateDefaultCurrency('missing', 'USD'),
          throwsA(
            isA<DataServiceException>().having(
              (e) => e.code,
              'code',
              'not-found',
            ),
          ),
        );

        service.readError = const DataServiceException(
          'Offline',
          code: 'unavailable',
        );
        await expectLater(
          service.getUser('ada'),
          throwsA(isA<DataServiceException>()),
        );
        await expectLater(
          service.watchUser('ada').first,
          throwsA(isA<DataServiceException>()),
        );

        service.readError = null;
        service.writeError = const DataServiceException(
          'Denied',
          code: 'permission-denied',
        );
        await expectLater(
          service.updateDefaultCurrency('ada', 'USD'),
          throwsA(isA<DataServiceException>()),
        );
      },
    );
  });

  group('FirestoreSeedService.buildDemoWorkspace', () {
    test('remaps default owner references to the target demo user UID', () {
      final demoUser = AppUser(
        id: 'uid_ta_demo',
        username: 'tademo',
        displayName: 'TA Reviewer',
        email: 'ta@example.com',
        defaultCurrencyCode: 'TRY',
        createdAt: DateTime.utc(2026, 12, 10, 9),
      );

      final workspace = FirestoreSeedService.buildDemoWorkspace(demoUser);

      expect(workspace.users.first.id, 'uid_ta_demo');
      expect(workspace.users.first.displayName, 'TA Reviewer');
      expect(workspace.users.any((u) => u.id == 'ada'), isFalse);
      expect(
        workspace.users.map((u) => u.id),
        containsAll(['uid_ta_demo', 'naz', 'ata', 'emre', 'arda', 'demo-elif']),
      );

      final interrailGroup = workspace.groups.firstWhere(
        (g) => g.id == 'interrail-gang',
      );
      expect(interrailGroup.ownerId, 'uid_ta_demo');
      expect(interrailGroup.memberIds, contains('uid_ta_demo'));
      expect(interrailGroup.memberIds, isNot(contains('ada')));
      expect(interrailGroup.tripIds, ['interrail-summer']);

      expect(workspace.inviteCodes['TRP-4K9X'], {
        'groupId': 'interrail-gang',
        'ownerId': 'uid_ta_demo',
      });
      expect(workspace.inviteCodes['TRP-7M2Q'], {
        'groupId': 'cappadocia-crew',
        'ownerId': 'naz',
      });

      final interrailTrip = workspace.trips.firstWhere(
        (t) => t.id == 'interrail-summer',
      );
      expect(interrailTrip.ownerId, 'uid_ta_demo');
      expect(interrailTrip.memberIds, contains('uid_ta_demo'));
      expect(interrailTrip.memberIds, isNot(contains('ada')));

      final remappedLog = workspace.placeLogs.firstWhere(
        (log) => log.id == 'log-florence-trattoria',
      );
      expect(remappedLog.authorId, 'uid_ta_demo');

      final trainExpense = workspace.expenses.firstWhere(
        (e) => e.id == 'expense-train-tickets',
      );
      expect(trainExpense.paidByUserId, 'uid_ta_demo');
      expect(trainExpense.sharesMinorById.containsKey('uid_ta_demo'), isTrue);
      expect(trainExpense.sharesMinorById.containsKey('ada'), isFalse);

      for (final expense in workspace.expenses) {
        final shareSum = expense.sharesMinorById.values.fold(
          0,
          (sum, share) => sum + share,
        );
        expect(shareSum, expense.amountMinor);
      }
    });

    test('throws DataServiceException when demo user ID is empty', () {
      expect(
        () => FirestoreSeedService.buildDemoWorkspace(
          const AppUser(
            id: '  ',
            username: 'ta',
            displayName: 'TA',
            email: 'ta@example.com',
          ),
        ),
        throwsA(isA<DataServiceException>()),
      );
    });
  });

  group('DemoSeedData cross-model parsing and integrity', () {
    test(
      'all DemoSeedData records parse cleanly and survive JSON round-trips',
      () {
        final users = [
          for (final raw in DemoSeedData.demoUsers) AppUser.fromJson(raw),
        ];
        final groups = [
          for (final raw in DemoSeedData.groups) Group.fromJson(raw),
        ];
        final trips = [
          for (final raw in DemoSeedData.trips) Trip.fromJson(raw),
        ];
        final transports = [
          for (final raw in DemoSeedData.transportOptions)
            TransportOption.fromJson(raw),
        ];
        final activities = [
          for (final raw in DemoSeedData.activities) Activity.fromJson(raw),
        ];
        final logs = [
          for (final raw in DemoSeedData.placeLogs) PlaceLog.fromJson(raw),
        ];
        final expenses = [
          for (final raw in DemoSeedData.expenses) Expense.fromJson(raw),
        ];
        final nearby = [
          for (final raw in DemoSeedData.nearbyPlaces)
            NearbyPlace.fromJson(raw),
        ];

        expect(users, isNotEmpty);
        expect(groups, isNotEmpty);
        expect(trips, isNotEmpty);
        expect(transports, isNotEmpty);
        expect(activities, isNotEmpty);
        expect(logs, isNotEmpty);
        expect(expenses, isNotEmpty);
        expect(nearby, isNotEmpty);

        for (final user in users) {
          expect(user.id, isNotEmpty);
          expect(AppUser.fromJson(user.toJson()), user);
        }
        for (final group in groups) {
          expect(group.id, isNotEmpty);
          expect(Group.fromJson(group.toJson()), group);
        }
        for (final trip in trips) {
          expect(trip.id, isNotEmpty);
          expect(trip.stops, isNotEmpty);
          expect(trip.end.isBefore(trip.start), isFalse);
          expect(Trip.fromJson(trip.toJson()), trip);
          for (final stop in trip.stops) {
            expect(stop.departure.isBefore(stop.arrival), isFalse);
            expect(CityStop.fromJson(stop.toJson()), stop);
          }
        }
        for (final option in transports) {
          expect(TransportOption.fromJson(option.toJson()), option);
        }
        for (final activity in activities) {
          expect(Activity.fromJson(activity.toJson()), activity);
        }
        for (final log in logs) {
          expect(log.rating, inInclusiveRange(1, 5));
          expect(PlaceLog.fromJson(log.toJson()), log);
        }
        for (final expense in expenses) {
          expect(Expense.fromJson(expense.toJson()), expense);
        }
        for (final place in nearby) {
          expect(place.cityKey, NearbyPlace.normalizeCityKey(place.cityKey));
          expect(NearbyPlace.fromJson(place.toJson()), place);
        }

        // Referential integrity across collections.
        final userIds = {for (final u in users) u.id};
        final groupsById = {for (final g in groups) g.id: g};
        final tripsById = {for (final t in trips) t.id: t};
        final nearbyCityKeys = {for (final p in nearby) p.cityKey};

        for (final trip in trips) {
          final group = groupsById[trip.groupId];
          expect(group, isNotNull, reason: 'Trip ${trip.id} group must exist');
          expect(group!.tripIds, contains(trip.id));
          expect(trip.memberIds, group.memberIds);
          expect(userIds, contains(trip.ownerId));
          for (final stop in trip.stops) {
            expect(
              nearbyCityKeys,
              contains(NearbyPlace.normalizeCityKey(stop.name)),
              reason: 'Expected nearby catalog entries for ${stop.name}',
            );
          }
        }

        for (final option in transports) {
          final trip = tripsById[option.tripId];
          expect(trip, isNotNull);
          final stopIds = {for (final s in trip!.stops) s.id};
          expect(stopIds, containsAll([option.fromStopId, option.toStopId]));
        }

        for (final activity in activities) {
          final trip = tripsById[activity.tripId];
          expect(trip, isNotNull);
          expect(trip!.stops.map((s) => s.id), contains(activity.stopId));
        }

        for (final log in logs) {
          final trip = tripsById[log.tripId];
          expect(trip, isNotNull);
          expect(trip!.stops.map((s) => s.id), contains(log.stopId));
          expect(userIds, contains(log.authorId));
        }

        for (final expense in expenses) {
          expect(tripsById.containsKey(expense.tripId), isTrue);
          expect(userIds, contains(expense.paidByUserId));
          for (final memberId in expense.sharesMinorById.keys) {
            expect(userIds, contains(memberId));
          }
          final totalShares = expense.sharesMinorById.values.fold(
            0,
            (sum, share) => sum + share,
          );
          expect(totalShares, expense.amountMinor);
        }
      },
    );
  });

  group('buildTestApp and ExpenseFormArgs route', () {
    testWidgets(
      'buildTestApp mounts without Firebase and supports ExpenseFormArgs and String args',
      (tester) async {
        final navigator = GlobalKey<NavigatorState>();
        final fakePrefs = FakePreferencesService(
          const UserPreferences(
            themeMode: ThemeMode.dark,
            languageCode: 'tr',
            notificationsEnabled: false,
            defaultCurrencyCode: 'TRY',
          ),
        );
        final settings = SettingsProvider(fakePrefs);
        await settings.load();

        final userService = FakeUserService.seeded();
        final ada = (await userService.getUser('ada'))!.copyWith(
          defaultCurrencyCode: 'TRY',
        );
        await userService.upsertUser(ada);
        final authService = FakeAuthService.seeded(
          userService: userService,
          initialUid: 'ada',
        );

        await tester.pumpWidget(
          buildTestApp(
            authService: authService,
            userService: userService,
            settingsProvider: settings,
            initialRoute: AppRoute.home,
            navigatorKey: navigator,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('My Trips'), findsOneWidget);
        final ctx = tester.element(find.text('My Trips'));
        expect(ctx.read<SettingsProvider>().defaultCurrencyCode, 'TRY');

        navigator.currentState!.pushNamed<void>(
          AppRoute.addExpense,
          arguments: const ExpenseFormArgs(
            'interrail-summer',
            'expense-dinner-rome',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Edit Expense'), findsOneWidget);
        expect(find.text('Dinner in Rome'), findsOneWidget);

        navigator.currentState!.pop();
        await tester.pumpAndSettle();

        navigator.currentState!.pushNamed<void>(
          AppRoute.addExpense,
          arguments: 'interrail-summer',
        );
        await tester.pumpAndSettle();
        expect(find.text('Add Expense'), findsOneWidget);

        navigator.currentState!.pop();
        await tester.pumpAndSettle();

        navigator.currentState!.pushNamed<void>(
          AppRoute.addExpense,
          arguments: const ExpenseFormArgs('missing-trip'),
        );
        await tester.pumpAndSettle();
        expect(find.text('Page unavailable'), findsOneWidget);
      },
    );
  });
}
