import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/expense_store.dart';
import 'package:tripmate/features/groups/member_profile_sheet.dart';

import '../helpers/fake_expense_service.dart';

const _trip = 'interrail-summer';

void main() {
  late ExpenseStore store;

  setUp(() async {
    store = ExpenseStore(service: FakeExpenseService.seeded());
    addTearDown(store.dispose);
    store.bindTrip(_trip);
    await pumpEventQueue();
  });

  test('netWithMember adds up what one member and you still owe', () {
    final transfers = store.settlementsFor(_trip);
    expect(transfers, isNotEmpty);
    final transfer = transfers.first;

    // From the payer's side the member owes them; from the debtor's side
    // it is the other way round.
    final fromCreditor = netWithMember(
      store,
      _trip,
      currentUserId: transfer.toUserId,
      memberId: transfer.fromUserId,
    );
    final fromDebtor = netWithMember(
      store,
      _trip,
      currentUserId: transfer.fromUserId,
      memberId: transfer.toUserId,
    );
    expect(fromCreditor, greaterThanOrEqualTo(transfer.amountMinor));
    expect(fromDebtor, -fromCreditor);
  });

  test('paid transfers and other people do not count', () async {
    final transfer = store.settlementsFor(_trip).first;
    final before = netWithMember(
      store,
      _trip,
      currentUserId: transfer.toUserId,
      memberId: transfer.fromUserId,
    );
    await store.markPaid(_trip, transfer);
    expect(
      netWithMember(
        store,
        _trip,
        currentUserId: transfer.toUserId,
        memberId: transfer.fromUserId,
      ),
      before - transfer.amountMinor,
    );
    expect(
      netWithMember(
        store,
        _trip,
        currentUserId: transfer.toUserId,
        memberId: 'nobody',
      ),
      0,
    );
  });
}
