import 'package:tripmate/models/expense.dart';
import 'package:tripmate/services/in_memory_expense_service.dart';
import 'package:tripmate/services/service_exception.dart';

/// In-memory [InMemoryExpenseService] for tests that can fail on demand:
/// while [readError] is set, streams emit it; while [writeError] is set,
/// every write throws it.
class FakeExpenseService extends InMemoryExpenseService {
  FakeExpenseService({super.expenses, super.paidByTrip});

  /// Starts with the sample expenses from `DemoSeedData`.
  FakeExpenseService.seeded() : super.seeded();

  DataServiceException? readError;
  DataServiceException? writeError;

  /// Number of write calls that reached the fake, including failed ones.
  var writeCount = 0;

  @override
  void beforeWrite() {
    writeCount++;
    final error = writeError;
    if (error != null) throw error;
  }

  @override
  Stream<List<Expense>> watchExpenses(String tripId) {
    final error = readError;
    return error == null ? super.watchExpenses(tripId) : Stream.error(error);
  }

  @override
  Stream<Set<String>> watchPaidSettlementKeys(String tripId) {
    final error = readError;
    return error == null
        ? super.watchPaidSettlementKeys(tripId)
        : Stream.error(error);
  }
}
