import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/demo_seed_data.dart';
import 'package:tripmate/models/expense.dart';

void main() {
  group('SplitType', () {
    test('parses known values regardless of case and spaces', () {
      expect(SplitType.fromString('equal'), SplitType.equal);
      expect(SplitType.fromString(' Custom '), SplitType.custom);
    });

    test('falls back to equal for unknown or missing values', () {
      expect(SplitType.fromString(null), SplitType.equal);
      expect(SplitType.fromString('weird'), SplitType.equal);
      expect(SplitType.fromString(3), SplitType.equal);
    });
  });

  group('Expense', () {
    test('an empty map does not crash and uses safe defaults', () {
      final expense = Expense.fromMap({});
      expect(expense.id, '');
      expect(expense.description, '');
      expect(expense.amountMinor, 0);
      expect(expense.paidByUserId, '');
      expect(expense.sharesMinorById, isEmpty);
      expect(expense.splitType, SplitType.equal);
      expect(expense.createdAt, isNull);
    });

    test('null and wrongly typed fields fall back instead of throwing', () {
      final expense = Expense.fromMap({
        'id': null,
        'description': 42,
        'amountMinor': 'not a number',
        'sharesMinorById': 'broken',
        'splitType': null,
        'createdAt': 'yesterday',
      });
      expect(expense.description, '');
      expect(expense.amountMinor, 0);
      expect(expense.sharesMinorById, isEmpty);
      expect(expense.createdAt, isNull);
    });

    test('numeric strings and doubles become whole cents', () {
      final expense = Expense.fromMap({
        'amountMinor': '1500',
        'sharesMinorById': {'ada': 749.6, 'naz': '750'},
      });
      expect(expense.amountMinor, 1500);
      expect(expense.sharesMinorById, {'ada': 750, 'naz': 750});
    });

    test('negative amounts become 0 and negative shares are dropped', () {
      final expense = Expense.fromMap({
        'amountMinor': -500,
        'sharesMinorById': {'ada': -100, 'naz': 300, 7: 50, 'ata': 'x'},
      });
      expect(expense.amountMinor, 0);
      expect(expense.sharesMinorById, {'naz': 300});
    });

    test('the id argument wins over the id field in the map', () {
      final expense = Expense.fromMap({'id': 'from-map'}, id: 'doc-id');
      expect(expense.id, 'doc-id');
    });

    test('toMap and fromMap round-trip to an equal expense', () {
      final original = Expense(
        id: 'expense-1',
        tripId: 'trip-1',
        description: 'Museum tickets',
        amountMinor: 4500,
        paidByUserId: 'ata',
        sharesMinorById: const {'ata': 1500, 'ada': 1500, 'naz': 1500},
        splitType: SplitType.custom,
        createdAt: DateTime.utc(2026, 12, 1, 10).toLocal(),
      );
      final map = original.toMap();
      expect(map['splitType'], 'custom');
      expect(map['createdAt'], '2026-12-01T10:00:00.000Z');
      expect(Expense.fromJson(original.toJson()), original);
      expect(Expense.fromMap(map).hashCode, original.hashCode);
    });

    test('copyWith changes only the given fields', () {
      final original = Expense.fromMap(DemoSeedData.expenses.first);
      final edited = original.copyWith(
        description: 'Late dinner',
        amountMinor: 15000,
      );
      expect(edited.description, 'Late dinner');
      expect(edited.amountMinor, 15000);
      expect(edited.id, original.id);
      expect(edited.sharesMinorById, original.sharesMinorById);
      expect(edited, isNot(original));
    });

    test('shares cannot be changed after parsing', () {
      final expense = Expense.fromMap(DemoSeedData.expenses.first);
      expect(() => expense.sharesMinorById['ada'] = 1, throwsUnsupportedError);
    });
  });

  group('Settlement', () {
    test('key identifies the transfer', () {
      const transfer = Settlement(
        fromUserId: 'arda',
        toUserId: 'ata',
        amountMinor: 2100,
      );
      expect(transfer.key, 'arda>ata:2100');
    });

    test('round-trips and survives broken input', () {
      const transfer = Settlement(
        fromUserId: 'naz',
        toUserId: 'ada',
        amountMinor: 4200,
      );
      expect(Settlement.fromJson(transfer.toJson()), transfer);

      final broken = Settlement.fromMap({'amountMinor': -10});
      expect(broken.fromUserId, '');
      expect(broken.toUserId, '');
      expect(broken.amountMinor, 0);
    });
  });

  group('DemoSeedData.expenses', () {
    final expenses = [
      for (final map in DemoSeedData.expenses) Expense.fromJson(map),
    ];
    final tripsById = {
      for (final trip in DemoSeedData.trips) trip['id'] as String: trip,
    };

    test('every seed expense parses with a unique id', () {
      expect(expenses, hasLength(DemoSeedData.expenses.length));
      final ids = expenses.map((expense) => expense.id).toSet();
      expect(ids, hasLength(expenses.length));
      expect(ids.every((id) => id.isNotEmpty), isTrue);
    });

    test('shares add up to the amount and use trip members only', () {
      for (final expense in expenses) {
        final trip = tripsById[expense.tripId];
        expect(trip, isNotNull, reason: expense.id);
        final members = (trip!['memberIds'] as List).cast<String>();
        final sum = expense.sharesMinorById.values.fold(0, (a, b) => a + b);
        expect(sum, expense.amountMinor, reason: expense.id);
        expect(members, contains(expense.paidByUserId), reason: expense.id);
        expect(
          members.toSet().containsAll(expense.sharesMinorById.keys),
          isTrue,
          reason: expense.id,
        );
      }
    });

    test('keeps the Interrail total at €595.00', () {
      final total = expenses
          .where((expense) => expense.tripId == 'interrail-summer')
          .fold(0, (sum, expense) => sum + expense.amountMinor);
      expect(total, 59500);
    });
  });
}
