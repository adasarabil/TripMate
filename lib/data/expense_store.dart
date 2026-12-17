import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/expense.dart';
import '../services/expense_service.dart';
import '../services/in_memory_expense_service.dart';
import '../services/service_exception.dart';
import 'user_store.dart';

export '../models/expense.dart';

/// Shared expenses and settlement state per trip, synced via [ExpenseService].
///
/// - [bindTrip] listens to a trip's expenses and paid settlement keys. Calling
///   it again for the same trip is a no-op; never call it directly in `build`.
/// - Writes apply write-through updates so the UI reflects changes right away
///   without waiting for the next stream snapshot.
/// - Whenever expenses arrive for a trip, participant user IDs are passed to
///   [UserStore.ensureLoaded] so former or newly added members resolve cleanly.
///
/// Without a [service], the store falls back to an in-memory copy of the
/// sample expenses bound to the default trips.
class ExpenseStore extends ChangeNotifier {
  ExpenseStore({
    ExpenseService? service,
    this._userStore,
    DateTime Function()? now,
  }) : _service = service ?? InMemoryExpenseService.seeded(),
       _now = now ?? DateTime.now {
    if (service == null) {
      for (final tripId in _demoTripIds) {
        bindTrip(tripId);
      }
    }
  }

  static const _demoTripIds = [
    'interrail-summer',
    'weekend-in-izmir',
    'balkan-tour',
  ];

  final ExpenseService _service;
  final UserStore? _userStore;
  final DateTime Function() _now;

  final Map<String, _TripExpenseFeed> _feeds = {};
  var _disposed = false;

  // ------------------------------------------------------------- State

  /// True until the first expense snapshot arrives for [tripId].
  bool isLoading(String tripId) => _feeds[tripId]?.isLoading ?? true;

  /// Latest load error for [tripId], or null when healthy.
  String? errorMessage(String tripId) => _feeds[tripId]?.error;

  // ----------------------------------------------------------- Binding

  /// Starts listening to expenses and settlement state for [tripId].
  /// Calling it again for the same trip does nothing.
  void bindTrip(String tripId) {
    if (tripId.trim().isEmpty || _feeds.containsKey(tripId)) return;
    _feeds[tripId] = _listenTrip(tripId);
  }

  /// Re-subscribes to expenses and settlement state for [tripId] after an error.
  void retry(String tripId) {
    if (tripId.trim().isEmpty) return;
    _feeds.remove(tripId)?.cancel();
    bindTrip(tripId);
    _notify();
  }

  /// Stops all listeners and forgets all cached expense state (e.g. on logout).
  void clear() {
    _cancelAll();
    _feeds.clear();
    _notify();
  }

  // ----------------------------------------------------------- Queries

  List<Expense> expensesFor(String tripId) =>
      List.unmodifiable(_feeds[tripId]?.items ?? const <Expense>[]);

  Expense? expenseById(String tripId, String expenseId) {
    for (final expense in _feeds[tripId]?.items ?? const <Expense>[]) {
      if (expense.id == expenseId) return expense;
    }
    return null;
  }

  int totalSpentMinor(String tripId) =>
      expensesFor(tripId).fold(0, (sum, expense) => sum + expense.amountMinor);

  /// The part of the trip's expenses that is [userId]'s own cost: the sum
  /// of their shares, whoever paid.
  int shareOfMinor(String tripId, String userId) => expensesFor(tripId)
      .fold(0, (sum, expense) => sum + (expense.sharesMinorById[userId] ?? 0));

  /// What [userId] paid out of pocket for the trip's expenses.
  int paidByMinor(String tripId, String userId) => expensesFor(tripId).fold(
    0,
    (sum, expense) =>
        expense.paidByUserId == userId ? sum + expense.amountMinor : sum,
  );

  /// Net balance per member: what they paid minus their shares.
  /// Positive = others owe them, negative = they owe. The values add up to 0.
  /// [memberIds] are listed even with a zero balance.
  Map<String, int> balancesFor(
    String tripId, {
    Iterable<String> memberIds = const [],
  }) {
    final balances = <String, int>{for (final id in memberIds) id: 0};
    for (final expense in expensesFor(tripId)) {
      balances.update(
        expense.paidByUserId,
        (value) => value + expense.amountMinor,
        ifAbsent: () => expense.amountMinor,
      );
      expense.sharesMinorById.forEach((id, share) {
        balances.update(id, (value) => value - share, ifAbsent: () => -share);
      });
    }
    return balances;
  }

  int balanceOf(String tripId, String userId) =>
      balancesFor(tripId)[userId] ?? 0;

  /// A short list of transfers that settles every balance: the largest
  /// debtor always pays the largest creditor; ties are broken by member ID.
  List<Settlement> settlementsFor(String tripId) {
    final balances = balancesFor(tripId);
    final debtors = [
      for (final entry in balances.entries)
        if (entry.value < 0) _Open(entry.key, -entry.value),
    ];
    final creditors = [
      for (final entry in balances.entries)
        if (entry.value > 0) _Open(entry.key, entry.value),
    ];
    final transfers = <Settlement>[];
    while (debtors.isNotEmpty && creditors.isNotEmpty) {
      debtors.sort(_Open.largestFirst);
      creditors.sort(_Open.largestFirst);
      final debtor = debtors.first;
      final creditor = creditors.first;
      final amount = debtor.amount < creditor.amount
          ? debtor.amount
          : creditor.amount;
      transfers.add(
        Settlement(
          fromUserId: debtor.id,
          toUserId: creditor.id,
          amountMinor: amount,
        ),
      );
      debtor.amount -= amount;
      creditor.amount -= amount;
      if (debtor.amount == 0) debtors.removeAt(0);
      if (creditor.amount == 0) creditors.removeAt(0);
    }
    return transfers;
  }

  bool isPaid(String tripId, Settlement transfer) =>
      _feeds[tripId]?.paidKeys.contains(transfer.key) ?? false;

  // ------------------------------------------------------------ Writes

  /// Marks [transfer] as paid. Doing it twice changes nothing.
  Future<void> markPaid(String tripId, Settlement transfer) async {
    bindTrip(tripId);
    if (isPaid(tripId, transfer)) return;
    await _service.markSettlementPaid(tripId, transfer.key);
    final changed = _feeds[tripId]?.addPaidKey(transfer.key) ?? false;
    if (changed) _notify();
  }

  /// Adds one expense and returns its new ID.
  ///
  /// [amountMinor] and the shares are in the trip currency. For an expense
  /// paid in another currency, also pass what was paid and the rate used;
  /// the rate stays fixed so balances never change afterwards.
  /// Throws [ArgumentError] when the data is invalid; nothing is saved then.
  Future<String> addExpense({
    required String tripId,
    required String description,
    required int amountMinor,
    required String paidByUserId,
    required Map<String, int> sharesMinorById,
    required SplitType splitType,
    String? originalCurrencyCode,
    int? originalAmountMinor,
    double? exchangeRate,
  }) async {
    _validateForeign(originalCurrencyCode, originalAmountMinor, exchangeRate);
    final validated = _validateFields(
      description: description,
      amountMinor: amountMinor,
      paidByUserId: paidByUserId,
      sharesMinorById: sharesMinorById,
    );
    bindTrip(tripId);

    final draft = Expense(
      id: '',
      tripId: tripId,
      description: validated.description,
      amountMinor: amountMinor,
      paidByUserId: paidByUserId,
      sharesMinorById: validated.shares,
      splitType: splitType,
      createdAt: _now().toUtc(),
      originalCurrencyCode: originalCurrencyCode,
      originalAmountMinor: originalAmountMinor,
      exchangeRate: exchangeRate,
    );
    final id = await _service.addExpense(draft);
    final saved = draft.copyWith(id: id);
    final feed = _feeds[tripId];
    if (feed != null) {
      feed.put(saved);
      feed.clearPaidKeys();
    }
    _notify();
    _ensureUsersLoaded([saved]);
    return id;
  }

  /// Updates an existing expense and resets paid settlements for its trip.
  /// Throws [ArgumentError] when the data is invalid; nothing is saved then.
  Future<void> updateExpense(Expense expense) async {
    if (expense.id.trim().isEmpty) {
      throw ArgumentError.value(expense.id, 'expense.id', 'is empty');
    }
    if (expense.tripId.trim().isEmpty) {
      throw ArgumentError.value(expense.tripId, 'expense.tripId', 'is empty');
    }
    _validateForeign(
      expense.originalCurrencyCode,
      expense.originalAmountMinor,
      expense.exchangeRate,
    );
    final validated = _validateFields(
      description: expense.description,
      amountMinor: expense.amountMinor,
      paidByUserId: expense.paidByUserId,
      sharesMinorById: expense.sharesMinorById,
    );
    bindTrip(expense.tripId);

    final existing = expenseById(expense.tripId, expense.id);
    final saved = expense.copyWith(
      description: validated.description,
      sharesMinorById: validated.shares,
      createdAt: expense.createdAt ?? existing?.createdAt ?? _now().toUtc(),
    );
    await _service.updateExpense(saved);
    final feed = _feeds[saved.tripId];
    if (feed != null) {
      feed.put(saved);
      feed.clearPaidKeys();
    }
    _notify();
    _ensureUsersLoaded([saved]);
  }

  /// Removes the expense with [id]. Returns false when it is not in the store.
  Future<bool> removeExpense(String id) async {
    Expense? target;
    for (final feed in _feeds.values) {
      for (final expense in feed.items ?? const <Expense>[]) {
        if (expense.id == id) {
          target = expense;
          break;
        }
      }
      if (target != null) break;
    }
    if (target == null) return false;

    await _service.deleteExpense(target.tripId, id);
    final feed = _feeds[target.tripId];
    if (feed != null) {
      feed.drop(id);
      feed.clearPaidKeys();
    }
    _notify();
    return true;
  }

  // ----------------------------------------------------------- Helpers

  /// Splits [amountMinor] equally between [memberIds]. Leftover cents go to
  /// the first members in the given order, e.g. 100 / 3 → 34, 33, 33.
  static Map<String, int> equalShares(int amountMinor, List<String> memberIds) {
    if (memberIds.isEmpty) return const {};
    final base = amountMinor ~/ memberIds.length;
    final rest = amountMinor - base * memberIds.length;
    return {
      for (var i = 0; i < memberIds.length; i++)
        memberIds[i]: base + (i < rest ? 1 : 0),
    };
  }

  /// Members who pay one extra cent when [amountMinor] does not split
  /// evenly between [memberIds], in the same order [equalShares] uses.
  /// 100 / 3 → ['ada'] (the 1 leftover cent goes to the first member).
  static List<String> leftoverCentPayers(
    int amountMinor,
    List<String> memberIds,
  ) {
    if (memberIds.isEmpty || amountMinor <= 0) return const [];
    final rest = amountMinor % memberIds.length;
    return List.unmodifiable(memberIds.take(rest));
  }

  static void _validateForeign(
    String? currencyCode,
    int? amountMinor,
    double? rate,
  ) {
    final fields = [currencyCode, amountMinor, rate];
    if (fields.every((f) => f == null)) return;
    if (fields.any((f) => f == null) ||
        currencyCode!.trim().isEmpty ||
        amountMinor! <= 0 ||
        rate! <= 0 ||
        !rate.isFinite) {
      throw ArgumentError(
        'originalCurrencyCode, originalAmountMinor and exchangeRate '
        'must be given together and be positive',
      );
    }
  }

  static ({String description, Map<String, int> shares}) _validateFields({
    required String description,
    required int amountMinor,
    required String paidByUserId,
    required Map<String, int> sharesMinorById,
  }) {
    final text = description.trim();
    if (text.isEmpty) {
      throw ArgumentError.value(description, 'description', 'is empty');
    }
    if (amountMinor <= 0) {
      throw ArgumentError.value(amountMinor, 'amountMinor', 'must be > 0');
    }
    if (paidByUserId.isEmpty) {
      throw ArgumentError.value(paidByUserId, 'paidByUserId', 'is empty');
    }
    final shares = {
      for (final entry in sharesMinorById.entries)
        if (entry.value != 0) entry.key: entry.value,
    };
    if (shares.isEmpty || shares.values.any((share) => share < 0)) {
      throw ArgumentError.value(sharesMinorById, 'sharesMinorById');
    }
    final sum = shares.values.fold(0, (total, share) => total + share);
    if (sum != amountMinor) {
      throw ArgumentError.value(
        sharesMinorById,
        'sharesMinorById',
        'add up to $sum, not $amountMinor',
      );
    }
    return (description: text, shares: shares);
  }

  _TripExpenseFeed _listenTrip(String tripId) {
    final feed = _TripExpenseFeed();
    feed.expensesSub = _service
        .watchExpenses(tripId)
        .listen(
          (items) {
            feed.items = List.unmodifiable(items);
            feed.expensesError = null;
            _notify();
            _ensureUsersLoaded(items);
          },
          onError: (Object error) {
            feed.expensesError = _messageFor(error, 'Could not load expenses.');
            _notify();
          },
        );
    feed.paidSub = _service
        .watchPaidSettlementKeys(tripId)
        .listen(
          (keys) {
            final changed =
                !setEquals(feed.paidKeys, keys) || feed.paidError != null;
            feed.paidKeys = {...keys};
            feed.paidError = null;
            if (changed) _notify();
          },
          onError: (Object error) {
            feed.paidError = _messageFor(
              error,
              'Could not load settlement status.',
            );
            _notify();
          },
        );
    return feed;
  }

  void _ensureUsersLoaded(Iterable<Expense> expenses) {
    final userStore = _userStore;
    if (userStore == null) return;
    final uids = <String>{
      for (final expense in expenses) ...[
        expense.paidByUserId,
        ...expense.sharesMinorById.keys,
      ],
    };
    if (uids.isNotEmpty) userStore.ensureLoaded(uids);
  }

  void _cancelAll() {
    for (final feed in _feeds.values) {
      feed.cancel();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  static String _messageFor(Object error, String fallback) =>
      error is DataServiceException ? error.message : fallback;

  @override
  void dispose() {
    _disposed = true;
    _cancelAll();
    super.dispose();
  }
}

class _TripExpenseFeed {
  List<Expense>? items;
  Set<String> paidKeys = <String>{};
  String? expensesError;
  String? paidError;
  StreamSubscription<List<Expense>>? expensesSub;
  StreamSubscription<Set<String>>? paidSub;

  bool get isLoading => items == null && expensesError == null;
  String? get error => expensesError ?? paidError;

  void put(Expense expense) {
    final list = List.of(items ?? const <Expense>[]);
    final index = list.indexWhere((e) => e.id == expense.id);
    if (index == -1) {
      list.add(expense);
    } else {
      list[index] = expense;
    }
    items = List.unmodifiable(list);
  }

  void drop(String id) {
    items = List.unmodifiable(
      (items ?? const <Expense>[]).where((e) => e.id != id),
    );
  }

  bool addPaidKey(String key) => paidKeys.add(key);

  void clearPaidKeys() => paidKeys = <String>{};

  void cancel() {
    expensesSub?.cancel();
    paidSub?.cancel();
  }
}

class _Open {
  _Open(this.id, this.amount);

  final String id;
  int amount;

  static int largestFirst(_Open a, _Open b) {
    final byAmount = b.amount.compareTo(a.amount);
    return byAmount != 0 ? byAmount : a.id.compareTo(b.id);
  }
}
