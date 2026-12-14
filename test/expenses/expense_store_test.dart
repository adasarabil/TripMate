import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/expense_store.dart';
import 'package:tripmate/data/user_store.dart';
import 'package:tripmate/services/service_exception.dart';

import '../helpers/fake_expense_service.dart';
import '../helpers/fake_user_service.dart';

const _trip = 'interrail-summer';
const _failure = DataServiceException('Service is down.');

Future<ExpenseStore> _bound(
  FakeExpenseService service, {
  UserStore? userStore,
}) async {
  final store = ExpenseStore(
    service: service,
    userStore: userStore,
    now: () => DateTime(2027, 7, 15),
  );
  addTearDown(store.dispose);
  store.bindTrip(_trip);
  await pumpEventQueue();
  return store;
}

void main() {
  late FakeExpenseService service;

  setUp(() => service = FakeExpenseService.seeded());
  tearDown(() => service.dispose());

  test('equal split keeps every cent: 100 / 3 → 34, 33, 33', () {
    final shares = ExpenseStore.equalShares(100, ['ada', 'naz', 'ata']);
    expect(shares, {'ada': 34, 'naz': 33, 'ata': 33});
    expect(shares.values.reduce((a, b) => a + b), 100);
  });

  test('seed matches the four sample expenses', () async {
    final store = await _bound(service);
    final expenses = store.expensesFor(_trip);
    expect(expenses.map((e) => e.description), [
      'Dinner in Rome',
      'Hostel Florence',
      'Train tickets',
      'Gondola ride',
    ]);
    expect(store.totalSpentMinor(_trip), 59500);
    expect(store.balanceOf(_trip, 'ada'), -2800);
  });

  test('balances always add up to zero', () async {
    final store = await _bound(service);
    await store.addExpense(
      tripId: _trip,
      description: 'Pizza',
      amountMinor: 1001,
      paidByUserId: 'arda',
      sharesMinorById: ExpenseStore.equalShares(1001, ['ada', 'naz', 'arda']),
      splitType: SplitType.equal,
    );
    final sum = store
        .balancesFor(_trip)
        .values
        .fold(0, (total, value) => total + value);
    expect(sum, 0);
  });

  test('settlements clear every balance', () async {
    final store = await _bound(service);
    final balances = Map.of(store.balancesFor(_trip));
    for (final transfer in store.settlementsFor(_trip)) {
      expect(transfer.amountMinor, greaterThan(0));
      balances[transfer.fromUserId] =
          balances[transfer.fromUserId]! + transfer.amountMinor;
      balances[transfer.toUserId] =
          balances[transfer.toUserId]! - transfer.amountMinor;
    }
    expect(balances.values.every((value) => value == 0), isTrue);
  });

  test('invalid custom split is rejected and nothing is added', () async {
    final store = await _bound(service);
    var notified = 0;
    store.addListener(() => notified++);
    await expectLater(
      store.addExpense(
        tripId: _trip,
        description: 'Hostel',
        amountMinor: 30000,
        paidByUserId: 'ata',
        sharesMinorById: const {'ada': 6000, 'naz': 6000, 'ata': 17000},
        splitType: SplitType.custom,
      ),
      throwsArgumentError,
    );
    expect(store.expensesFor(_trip), hasLength(4));
    expect(service.writeCount, 0);
    expect(notified, 0);
  });

  test(
    'marking a transfer as paid twice changes nothing the second time',
    () async {
      final store = await _bound(service);
      final transfer = store.settlementsFor(_trip).first;
      var notified = 0;
      store.addListener(() => notified++);
      await store.markPaid(_trip, transfer);
      await store.markPaid(_trip, transfer);
      expect(store.isPaid(_trip, transfer), isTrue);
      expect(service.writeCount, 1);
      expect(notified, 1);
    },
  );

  test('updating an expense updates balances and resets paid marks', () async {
    final store = await _bound(service);
    final transfer = store.settlementsFor(_trip).first;
    await store.markPaid(_trip, transfer);
    expect(store.isPaid(_trip, transfer), isTrue);

    final original = store.expenseById(_trip, 'expense-dinner-rome')!;
    await store.updateExpense(
      original.copyWith(
        description: '  Trattoria Dinner  ',
        amountMinor: 15000,
        sharesMinorById: ExpenseStore.equalShares(15000, [
          'ada',
          'naz',
          'ata',
          'emre',
          'arda',
        ]),
      ),
    );

    final updated = store.expenseById(_trip, 'expense-dinner-rome')!;
    expect(updated.description, 'Trattoria Dinner');
    expect(updated.amountMinor, 15000);
    expect(store.totalSpentMinor(_trip), 62500);
    expect(store.isPaid(_trip, transfer), isFalse);
    expect(service.paidKeysFor(_trip), isEmpty);
  });

  test(
    'removing an expense by ID updates list, total and paid marks',
    () async {
      final store = await _bound(service);
      final transfer = store.settlementsFor(_trip).first;
      await store.markPaid(_trip, transfer);
      expect(await store.removeExpense('expense-gondola-ride'), isTrue);
      expect(await store.removeExpense('expense-gondola-ride'), isFalse);
      expect(
        store.expensesFor(_trip).map((e) => e.id),
        isNot(contains('expense-gondola-ride')),
      );
      expect(store.totalSpentMinor(_trip), 51500);
      expect(store.isPaid(_trip, transfer), isFalse);
    },
  );

  test('former members keep their balance', () async {
    final store = await _bound(service);
    await store.addExpense(
      tripId: _trip,
      description: 'Museum',
      amountMinor: 2000,
      paidByUserId: 'someone-who-left',
      sharesMinorById: const {'ada': 1000, 'someone-who-left': 1000},
      splitType: SplitType.equal,
    );
    expect(store.balanceOf(_trip, 'someone-who-left'), 1000);
  });

  test('leftover cents go to the first members, one each', () {
    expect(ExpenseStore.leftoverCentPayers(10000, ['ada', 'naz', 'ata']), [
      'ada',
    ]);
    expect(
      ExpenseStore.leftoverCentPayers(10002, ['ada', 'naz', 'ata', 'emre']),
      ['ada', 'naz'],
    );
    expect(
      ExpenseStore.leftoverCentPayers(9000, ['ada', 'naz', 'ata']),
      isEmpty,
    );
    expect(ExpenseStore.leftoverCentPayers(500, const []), isEmpty);
  });

  group('binding, user preload, persistence and errors', () {
    test(
      'shows loading until initial snapshot arrives and bindTrip is idempotent',
      () async {
        final store = ExpenseStore(service: service);
        addTearDown(store.dispose);
        expect(store.isLoading(_trip), isTrue);

        store.bindTrip(_trip);
        expect(store.isLoading(_trip), isTrue);
        await pumpEventQueue();
        expect(store.isLoading(_trip), isFalse);
        expect(store.expensesFor(_trip), hasLength(4));

        var notified = 0;
        store.addListener(() => notified++);
        store.bindTrip(_trip);
        expect(notified, 0);
      },
    );

    test('preloads payer and participant profiles into UserStore', () async {
      final userService = FakeUserService.seeded();
      addTearDown(userService.dispose);
      final userStore = UserStore(userService);
      addTearDown(userStore.dispose);

      await _bound(service, userStore: userStore);
      await pumpEventQueue();
      expect(userStore.byId('naz')?.firstName, 'Naz');
      expect(userStore.byId('ata')?.firstName, 'Ata');
      expect(userStore.byId('arda')?.firstName, 'Arda');
    });

    test(
      'changes and paid status survive a restart with a new store',
      () async {
        final first = await _bound(service);
        final addedId = await first.addExpense(
          tripId: _trip,
          description: 'Gelato',
          amountMinor: 2000,
          paidByUserId: 'ada',
          sharesMinorById: const {'ada': 1000, 'naz': 1000},
          splitType: SplitType.equal,
        );
        final existing = first.expenseById(_trip, 'expense-train-tickets')!;
        await first.updateExpense(
          existing.copyWith(description: 'High-speed train'),
        );
        await first.removeExpense('expense-gondola-ride');
        final transfer = first.settlementsFor(_trip).first;
        await first.markPaid(_trip, transfer);
        first.clear();

        final second = await _bound(service);
        expect(second.expenseById(_trip, addedId)?.description, 'Gelato');
        expect(
          second.expenseById(_trip, 'expense-train-tickets')?.description,
          'High-speed train',
        );
        expect(second.expenseById(_trip, 'expense-gondola-ride'), isNull);
        expect(second.isPaid(_trip, transfer), isTrue);
      },
    );

    test('failed load exposes errorMessage and retry recovers', () async {
      service.readError = _failure;
      final store = await _bound(service);
      expect(store.isLoading(_trip), isFalse);
      expect(store.errorMessage(_trip), 'Service is down.');
      expect(store.expensesFor(_trip), isEmpty);

      service.readError = null;
      store.retry(_trip);
      expect(store.isLoading(_trip), isTrue);
      await pumpEventQueue();
      expect(store.errorMessage(_trip), isNull);
      expect(store.expensesFor(_trip), hasLength(4));
    });

    test('failed writes throw and keep local data unchanged', () async {
      final store = await _bound(service);
      final original = store.expenseById(_trip, 'expense-dinner-rome')!;
      final transfer = store.settlementsFor(_trip).first;
      service.writeError = _failure;

      await expectLater(
        store.addExpense(
          tripId: _trip,
          description: 'Coffee',
          amountMinor: 500,
          paidByUserId: 'ada',
          sharesMinorById: const {'ada': 500},
          splitType: SplitType.equal,
        ),
        throwsA(same(_failure)),
      );
      await expectLater(
        store.updateExpense(original.copyWith(description: 'Changed')),
        throwsA(same(_failure)),
      );
      await expectLater(
        store.removeExpense('expense-gondola-ride'),
        throwsA(same(_failure)),
      );
      await expectLater(
        store.markPaid(_trip, transfer),
        throwsA(same(_failure)),
      );

      expect(store.expensesFor(_trip), hasLength(4));
      expect(
        store.expenseById(_trip, 'expense-dinner-rome')?.description,
        'Dinner in Rome',
      );
      expect(store.isPaid(_trip, transfer), isFalse);
    });
  });
}
