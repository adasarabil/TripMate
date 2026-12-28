import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/expense.dart';
import '../models/model_parsers.dart';
import 'firestore_offline.dart';
import 'service_exception.dart';

/// Reads and writes shared expenses and settlement status for trips.
///
/// Collections:
/// - `trips/{tripId}/expenses/{expenseId}`: one shared expense of a trip.
/// - `trips/{tripId}/settlement_state/current`: stores `paidKeys` for
///   transfers marked as paid so settlement state does not conflict with trip
///   route updates.
///
/// Both the Firestore implementation and the in-memory version implement this
/// interface so `ExpenseStore` stays decoupled from Firestore.
abstract interface class ExpenseService {
  /// Emits all expenses of [tripId] whenever they change.
  Stream<List<Expense>> watchExpenses(String tripId);

  /// Saves a new expense, clears paid settlements for its trip, and returns
  /// the generated document ID.
  Future<String> addExpense(Expense expense);

  /// Updates an existing expense and clears paid settlements for its trip.
  Future<void> updateExpense(Expense expense);

  /// Deletes an expense and clears paid settlements for its trip.
  Future<void> deleteExpense(String tripId, String expenseId);

  /// Emits the set of settlement keys currently marked as paid for [tripId].
  Stream<Set<String>> watchPaidSettlementKeys(String tripId);

  /// Marks [settlementKey] as paid for [tripId].
  Future<void> markSettlementPaid(String tripId, String settlementKey);

  /// Clears all paid settlement keys for [tripId].
  Future<void> clearPaidSettlements(String tripId);
}

/// [ExpenseService] backed by Cloud Firestore.
class FirestoreExpenseService implements ExpenseService {
  FirestoreExpenseService({this._firestore});

  static const _settlementDocId = 'current';

  final FirebaseFirestore? _firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _expenses(String tripId) =>
      _db.collection('trips').doc(tripId).collection('expenses');

  DocumentReference<Map<String, dynamic>> _settlementDoc(String tripId) => _db
      .collection('trips')
      .doc(tripId)
      .collection('settlement_state')
      .doc(_settlementDocId);

  @override
  Stream<List<Expense>> watchExpenses(String tripId) => _expenses(tripId)
      .snapshots()
      .map(
        (snapshot) => [
          for (final doc in snapshot.docs)
            Expense.fromMap(doc.data(), id: doc.id),
        ]..sort(compareExpenses),
      )
      .handleError(
        (Object error) => throw mapFirestoreException(
          error,
          fallback: 'Could not load expenses.',
        ),
      );

  @override
  Future<String> addExpense(Expense expense) =>
      _guard('Could not save the expense.', () async {
        final ref = expense.id.isEmpty
            ? _expenses(expense.tripId).doc()
            : _expenses(expense.tripId).doc(expense.id);
        final batch = _db.batch()
          ..set(ref, expense.copyWith(id: ref.id).toMap())
          ..set(_settlementDoc(expense.tripId), const {'paidKeys': <String>[]});
        await sendOrQueue(batch.commit());
        return ref.id;
      });

  @override
  Future<void> updateExpense(Expense expense) =>
      _guard('Could not update the expense.', () async {
        final batch = _db.batch()
          ..set(_expenses(expense.tripId).doc(expense.id), expense.toMap())
          ..set(_settlementDoc(expense.tripId), const {'paidKeys': <String>[]});
        await sendOrQueue(batch.commit());
      });

  @override
  Future<void> deleteExpense(String tripId, String expenseId) =>
      _guard('Could not remove the expense.', () async {
        final batch = _db.batch()
          ..delete(_expenses(tripId).doc(expenseId))
          ..set(_settlementDoc(tripId), const {'paidKeys': <String>[]});
        await sendOrQueue(batch.commit());
      });

  @override
  Stream<Set<String>> watchPaidSettlementKeys(String tripId) =>
      _settlementDoc(tripId)
          .snapshots()
          .map((doc) {
            final data = doc.data();
            if (data == null) return const <String>{};
            return Set<String>.unmodifiable(parseStringList(data['paidKeys']));
          })
          .handleError(
            (Object error) => throw mapFirestoreException(
              error,
              fallback: 'Could not load settlement status.',
            ),
          );

  @override
  Future<void> markSettlementPaid(String tripId, String settlementKey) =>
      _guard(
        'Could not mark the transfer as paid.',
        () => sendOrQueue(
          _settlementDoc(tripId).set({
            'paidKeys': FieldValue.arrayUnion([settlementKey]),
          }, SetOptions(merge: true)),
        ),
      );

  @override
  Future<void> clearPaidSettlements(String tripId) => _guard(
    'Could not reset settlement status.',
    () => sendOrQueue(
      _settlementDoc(tripId).set(const {'paidKeys': <String>[]}),
    ),
  );

  static Future<T> _guard<T>(
    String fallback,
    Future<T> Function() action,
  ) async {
    try {
      return await action();
    } catch (error) {
      throw mapFirestoreException(error, fallback: fallback);
    }
  }
}

/// Orders expenses chronologically by creation timestamp, then by ID.
int compareExpenses(Expense a, Expense b) {
  final aTime = a.createdAt;
  final bTime = b.createdAt;
  if (aTime != null && bTime != null) {
    final byTime = aTime.compareTo(bTime);
    if (byTime != 0) return byTime;
  } else if (aTime != null) {
    return -1;
  } else if (bTime != null) {
    return 1;
  }
  return a.id.compareTo(b.id);
}
