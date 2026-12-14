import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/demo_seed_data.dart';
import '../models/expense.dart';
import 'expense_service.dart';

/// [ExpenseService] that keeps expenses and paid settlements in memory.
///
/// Used when no Firestore service is passed to `ExpenseStore`, and extended
/// by `FakeExpenseService` in tests. Changes emit to active listeners right
/// away; the first snapshot for a new listener arrives in a microtask.
class InMemoryExpenseService implements ExpenseService {
  InMemoryExpenseService({
    List<Expense> expenses = const [],
    Map<String, Iterable<String>> paidByTrip = const {},
  }) : _expenses = List.of(expenses),
       _paidByTrip = {
         for (final entry in paidByTrip.entries) entry.key: {...entry.value},
       };

  /// Starts with the sample expenses from [DemoSeedData].
  InMemoryExpenseService.seeded()
    : this(expenses: DemoSeedData.expenses.map(Expense.fromJson).toList());

  final List<Expense> _expenses;
  final Map<String, Set<String>> _paidByTrip;
  final _expenseChanges = StreamController<void>.broadcast(sync: true);
  final _paidChanges = StreamController<void>.broadcast(sync: true);
  var _sequence = 0;

  /// Number of stored expenses across all trips, for test assertions.
  int get storedExpenseCount => _expenses.length;

  /// Current paid settlement keys stored for [tripId], for test assertions.
  Set<String> paidKeysFor(String tripId) =>
      Set.unmodifiable(_paidByTrip[tripId] ?? const <String>{});

  @override
  Stream<List<Expense>> watchExpenses(String tripId) => _watch(
    _expenseChanges,
    () => List.unmodifiable(_expenses.where((e) => e.tripId == tripId)),
  );

  @override
  Future<String> addExpense(Expense expense) async {
    beforeWrite();
    final id = expense.id.isEmpty
        ? _newId('expense', (id) => _expenses.any((e) => e.id == id))
        : expense.id;
    _expenses.add(expense.copyWith(id: id));
    _paidByTrip.remove(expense.tripId);
    _emit(_expenseChanges);
    _emit(_paidChanges);
    return id;
  }

  @override
  Future<void> updateExpense(Expense expense) async {
    beforeWrite();
    final index = _expenses.indexWhere(
      (e) => e.tripId == expense.tripId && e.id == expense.id,
    );
    if (index == -1) {
      _expenses.add(expense);
    } else {
      _expenses[index] = expense;
    }
    _paidByTrip.remove(expense.tripId);
    _emit(_expenseChanges);
    _emit(_paidChanges);
  }

  @override
  Future<void> deleteExpense(String tripId, String expenseId) async {
    beforeWrite();
    _expenses.removeWhere((e) => e.tripId == tripId && e.id == expenseId);
    _paidByTrip.remove(tripId);
    _emit(_expenseChanges);
    _emit(_paidChanges);
  }

  @override
  Stream<Set<String>> watchPaidSettlementKeys(String tripId) => _watch(
    _paidChanges,
    () => Set.unmodifiable(_paidByTrip[tripId] ?? const <String>{}),
  );

  @override
  Future<void> markSettlementPaid(String tripId, String settlementKey) async {
    beforeWrite();
    _paidByTrip.putIfAbsent(tripId, () => <String>{}).add(settlementKey);
    _emit(_paidChanges);
  }

  @override
  Future<void> clearPaidSettlements(String tripId) async {
    beforeWrite();
    _paidByTrip.remove(tripId);
    _emit(_paidChanges);
  }

  /// Called before every write; test subclasses override it to simulate errors.
  @protected
  void beforeWrite() {}

  /// Closes internal change streams; call from `tearDown` when needed.
  Future<void> dispose() async {
    await _expenseChanges.close();
    await _paidChanges.close();
  }

  void _emit(StreamController<void> controller) {
    if (!controller.isClosed) controller.add(null);
  }

  Stream<T> _watch<T>(StreamController<void> changes, T Function() current) {
    return Stream.multi((controller) {
      var cancelled = false;
      scheduleMicrotask(() {
        if (!cancelled) controller.addSync(current());
      });
      final subscription = changes.stream.listen(
        (_) => controller.addSync(current()),
      );
      controller.onCancel = () {
        cancelled = true;
        return subscription.cancel();
      };
    });
  }

  String _newId(String prefix, bool Function(String id) isTaken) {
    String id;
    do {
      id = '$prefix-${++_sequence}';
    } while (isTaken(id));
    return id;
  }
}
