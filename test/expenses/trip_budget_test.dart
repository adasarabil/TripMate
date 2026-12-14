import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:tripmate/data/trip_store.dart';
import 'package:tripmate/features/expenses/trip_budget.dart';
import 'package:tripmate/models/models.dart';
import 'package:tripmate/services/service_exception.dart';

import '../helpers/fake_trip_service.dart';
import '../helpers/test_app.dart';

const _trip = 'interrail-summer';

Finder _filled(String label) => find.widgetWithText(FilledButton, label);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _openExpenses(WidgetTester tester, TripStore store) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 900);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(buildTestApp(tripStore: store));
  await _tap(tester, _filled('Log In'));
  await tester.enterText(
    find.byKey(const Key('auth-email')),
    'ada@example.com',
  );
  await tester.enterText(find.byKey(const Key('auth-password')), 'tripmate123');
  await _tap(tester, _filled('Log In'));
  await _tap(tester, find.text('Interrail Summer'));
  await _tap(tester, find.text('Expenses'));
}

Future<void> _enterBudget(WidgetTester tester, String amount) async {
  await tester.enterText(find.byKey(const Key('budget-amount')), amount);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('budget-save')));
  await tester.pumpAndSettle();
}

void main() {
  group('Trip budget field', () {
    test('round-trips and is left out of the map when not set', () {
      final trip = Trip.fromMap({
        'id': 't1',
        'title': 'Trip',
        'groupId': 'g1',
        'start': '2027-07-12',
        'end': '2027-07-20',
        'currencyCode': 'EUR',
        'stops': const [],
        'budgetMinor': 150000,
      });
      expect(trip.budgetMinor, 150000);
      expect(Trip.fromMap(trip.toMap()), trip);

      final cleared = trip.copyWith(clearBudget: true);
      expect(cleared.budgetMinor, isNull);
      expect(cleared.toMap().containsKey('budgetMinor'), isFalse);
      expect(trip.copyWith(title: 'Other').budgetMinor, 150000);
    });

    test('zero, negative or broken budgets read as no budget', () {
      for (final value in [0, -5, 'abc', null]) {
        final trip = Trip.fromMap({
          'id': 't1',
          'title': 'Trip',
          'groupId': 'g1',
          'start': '2027-07-12',
          'end': '2027-07-20',
          'currencyCode': 'EUR',
          'stops': const [],
          'budgetMinor': value,
        });
        expect(trip.budgetMinor, isNull, reason: '$value');
      }
    });

    test('the bar warns from 80% and turns red over the budget', () {
      expect(budgetLevel(0, 1000), BudgetLevel.onTrack);
      expect(budgetLevel(799, 1000), BudgetLevel.onTrack);
      expect(budgetLevel(800, 1000), BudgetLevel.nearLimit);
      expect(budgetLevel(1000, 1000), BudgetLevel.nearLimit);
      expect(budgetLevel(1001, 1000), BudgetLevel.over);
    });
  });

  group('TripStore.setBudget', () {
    late FakeTripService service;
    late TripStore store;

    setUp(() async {
      service = FakeTripService.seeded();
      store = TripStore(service: service)..bindUser('ada');
      await pumpEventQueue();
    });

    tearDown(() {
      store.dispose();
      service.dispose();
    });

    test('saves, changes and removes the budget', () async {
      await store.setBudget(_trip, 120000);
      expect(store.byId(_trip)!.budgetMinor, 120000);
      expect((await service.getTrip(_trip))!.budgetMinor, 120000);

      final writes = service.writeCount;
      await store.setBudget(_trip, 120000);
      expect(service.writeCount, writes, reason: 'unchanged budget');

      await store.setBudget(_trip, null);
      expect(store.byId(_trip)!.budgetMinor, isNull);
      expect((await service.getTrip(_trip))!.budgetMinor, isNull);
    });

    test('rejects a budget that is not positive', () async {
      expect(() => store.setBudget(_trip, 0), throwsArgumentError);
      expect(store.byId(_trip)!.budgetMinor, isNull);
    });

    test('a failed save keeps the old budget', () async {
      service.writeError = const DataServiceException('offline');
      await expectLater(
        store.setBudget(_trip, 50000),
        throwsA(isA<DataServiceException>()),
      );
      expect(store.byId(_trip)!.budgetMinor, isNull);
    });
  });

  group('Budget card', () {
    late FakeTripService service;
    late TripStore store;

    setUp(() {
      service = FakeTripService.seeded();
      store = TripStore(service: service);
    });

    tearDown(() {
      store.dispose();
      service.dispose();
    });

    testWidgets('set, go over and remove a budget', (tester) async {
      await _openExpenses(tester, store);
      expect(find.byKey(const Key('budget-card')), findsNothing);

      await _tap(tester, find.byKey(const Key('budget-set')));
      await _enterBudget(tester, '1,000');
      expect(find.text('Use a dot for decimals, e.g. 1500.50'), findsOneWidget);
      await _enterBudget(tester, '1000');

      // The sample trip has €595.00 of expenses.
      expect(find.text('€595.00 of €1,000.00'), findsOneWidget);
      expect(find.text('€405.00 left'), findsOneWidget);
      expect(find.text('≈ €81.00 per person'), findsOneWidget);
      expect(store.byId(_trip)!.budgetMinor, 100000);

      await _tap(tester, find.byTooltip('Edit budget'));
      await _enterBudget(tester, '500');
      expect(find.text('€95.00 over budget'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byKey(const Key('budget-bar')),
      );
      expect(bar.value, 1.0);
      expect(
        bar.color,
        Theme.of(tester.element(find.byKey(const Key('budget-bar'))))
            .colorScheme
            .error,
      );

      await _tap(tester, find.byTooltip('Edit budget'));
      await _tap(tester, find.byKey(const Key('budget-remove')));
      expect(find.byKey(const Key('budget-card')), findsNothing);
      expect(find.byKey(const Key('budget-set')), findsOneWidget);
      expect(store.byId(_trip)!.budgetMinor, isNull);
    });

    testWidgets('a failed save shows an error and changes nothing', (
      tester,
    ) async {
      await _openExpenses(tester, store);
      service.writeError = const DataServiceException('Could not save.');
      await _tap(tester, find.byKey(const Key('budget-set')));
      await _enterBudget(tester, '800');
      expect(find.text('Could not save.'), findsOneWidget);
      expect(find.byKey(const Key('budget-card')), findsNothing);
      // The screen works on the store under test.
      expect(
        tester.element(find.byType(Scaffold).first).read<TripStore>(),
        same(store),
      );
    });
  });
}
