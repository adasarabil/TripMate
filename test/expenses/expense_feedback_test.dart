import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripmate/data/expense_store.dart';
import 'package:tripmate/features/expenses/settlement_summary.dart';
import 'package:tripmate/main.dart';
import 'package:tripmate/services/service_exception.dart';

import '../helpers/fake_expense_service.dart';

Finder _filled(String label) => find.widgetWithText(FilledButton, label);
Finder _outlined(String label) => find.widgetWithText(OutlinedButton, label);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String key, String text) async {
  final field = find.byKey(Key(key));
  await tester.ensureVisible(field);
  await tester.enterText(field, text);
  await tester.pumpAndSettle();
}

Future<void> _logIn(
  WidgetTester tester, {
  String email = 'ada@example.com',
  ExpenseStore? expenseStore,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 780);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    expenseStore == null
        ? const TripMateApp()
        : TripMateApp(key: UniqueKey(), expenseStore: expenseStore),
  );
  await _tap(tester, _filled('Log In'));
  await tester.enterText(find.byKey(const Key('auth-email')), email);
  await tester.enterText(find.byKey(const Key('auth-password')), 'tripmate123');
  await _tap(tester, _filled('Log In'));
}

Future<void> _openExpenses(
  WidgetTester tester, {
  String trip = 'Interrail Summer',
  ExpenseStore? expenseStore,
}) async {
  await _logIn(tester, expenseStore: expenseStore);
  await _tap(tester, find.text(trip));
  await _tap(tester, find.text('Expenses'));
}

Future<void> _openMenu(
  WidgetTester tester,
  String description,
  String item,
) async {
  await _tap(tester, find.byTooltip('Options for $description'));
  await _tap(tester, find.text(item));
}

ExpenseStore _storeOf(WidgetTester tester) =>
    tester.element(find.byType(Scaffold).first).read<ExpenseStore>();

/// Scrolls the expense list back to the summary card at the top.
Future<void> _scrollToTop(WidgetTester tester) async {
  await tester.drag(find.byType(ListView), const Offset(0, 3000));
  await tester.pumpAndSettle();
}

Finder _balance(String value) =>
    find.textContaining('Balance $value', findRichText: true);

Future<void> _addSnacks(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Add expense'));
  await tester.pumpAndSettle();
  await _enter(tester, 'expense-description', 'Snacks');
  await _enter(tester, 'expense-amount', '10');
  await _tap(tester, _filled('Save Expense'));
  await _tap(tester, _filled('Save'));
}

/// Answers clipboard writes and share requests like a device without a
/// share sheet, and returns what was copied.
String? Function() _mockClipboardWithoutShareSheet(WidgetTester tester) {
  String? clipboard;
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      clipboard = (call.arguments as Map)['text'] as String;
    }
    return null;
  });
  // A null reply makes share_plus report "unavailable".
  messenger.setMockMethodCallHandler(
    const MethodChannel('dev.fluttercommunity.plus/share'),
    (call) async => null,
  );
  addTearDown(() {
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      null,
    );
  });
  return () => clipboard;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('settlement summary text', () {
    const names = {'ada': 'Ada', 'ata': 'Ata', 'arda': 'Arda'};
    const toAta = Settlement(
      fromUserId: 'arda',
      toUserId: 'ata',
      amountMinor: 8300,
    );
    const adaToAta = Settlement(
      fromUserId: 'ada',
      toUserId: 'ata',
      amountMinor: 2800,
    );

    String summary(List<Settlement> transfers, Set<String> paidKeys) =>
        buildSettlementSummary(
          tripTitle: 'Interrail Summer',
          currencyCode: 'EUR',
          totalSpentMinor: 59500,
          transfers: transfers,
          isPaid: (t) => paidKeys.contains(t.key),
          nameOf: (id) => names[id] ?? 'Former member',
        );

    test('lists each transfer and marks the paid ones', () {
      expect(
        summary([toAta, adaToAta], {adaToAta.key}),
        'Interrail Summer: settle up\n'
        'Total spent: €595.00\n'
        '\n'
        'Who pays whom:\n'
        '• Arda → Ata: €83.00\n'
        '• Ada → Ata: €28.00 (paid)\n'
        '\n'
        'Shared from TripMate',
      );
    });

    test('says when everything is paid or nobody owes anything', () {
      expect(
        summary([toAta], {toAta.key}),
        contains('All transfers are paid.'),
      );
      expect(summary([], {}), contains('Everyone is settled up.'));
      expect(summary([], {}), isNot(contains('Who pays whom')));
    });
  });

  testWidgets('Settle Up copies the summary when there is no share sheet', (
    tester,
  ) async {
    final copied = _mockClipboardWithoutShareSheet(tester);
    await _openExpenses(tester);
    await _tap(tester, _filled('Settle up'));
    await _tap(tester, find.widgetWithText(OutlinedButton, 'Paid').first);
    await _tap(tester, find.byTooltip('Share summary'));

    expect(
      find.text('Summary copied. Paste it in your group chat.'),
      findsOneWidget,
    );
    final text = copied()!;
    expect(text, startsWith('Interrail Summer: settle up'));
    expect(text, contains('Total spent: €595.00'));
    expect(text, contains('• Arda → Ata: €83.00 (paid)'));
    expect(text, contains('• Emre → Ata: €43.00\n'));
  });

  testWidgets('add, edit, remove and paid each confirm with a snackbar', (
    tester,
  ) async {
    await _openExpenses(tester);

    await _addSnacks(tester);
    expect(find.text('Expense saved.'), findsOneWidget);

    await _openMenu(tester, 'Snacks', 'Edit');
    await _enter(tester, 'expense-amount', '15');
    await _tap(tester, _filled('Save Changes'));
    await _tap(tester, _filled('Save'));
    expect(find.text('Expense updated.'), findsOneWidget);

    await _openMenu(tester, 'Snacks', 'Remove');
    await _tap(tester, _filled('Remove'));
    expect(find.text('Expense removed.'), findsOneWidget);

    await _scrollToTop(tester);
    await _tap(tester, _filled('Settle up'));
    await _tap(tester, find.widgetWithText(OutlinedButton, 'Paid').first);
    expect(find.text('Transfer marked as paid.'), findsOneWidget);
  });

  testWidgets('balance and transfers update right after each change', (
    tester,
  ) async {
    await _openExpenses(tester);
    expect(_balance('−€28.00'), findsOneWidget);

    // Ada pays €10 split between five people: +€10 − €2 = +€8.
    await _addSnacks(tester);
    await _scrollToTop(tester);
    expect(_balance('−€20.00'), findsOneWidget);
    expect(_storeOf(tester).totalSpentMinor('interrail-summer'), 60500);

    await _tap(tester, _filled('Settle up'));
    expect(find.text('Ada → Ata'), findsOneWidget);
    expect(find.text('€20.00'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await _openMenu(tester, 'Snacks', 'Remove');
    await _tap(tester, _filled('Remove'));
    await _scrollToTop(tester);
    expect(_balance('−€28.00'), findsOneWidget);
    expect(_storeOf(tester).totalSpentMinor('interrail-summer'), 59500);
  });

  testWidgets('a trip without expenses shows the empty state', (tester) async {
    await _openExpenses(tester, trip: 'Weekend in Izmir');
    expect(find.text('No expenses yet. Add one with +.'), findsOneWidget);

    await _tap(tester, _filled('Settle up'));
    expect(find.text('Everyone is settled up.'), findsOneWidget);
    expect(find.byTooltip('Share summary'), findsOneWidget);
  });

  testWidgets('a loading error shows retry on Expenses and Settle Up', (
    tester,
  ) async {
    final service = FakeExpenseService.seeded()
      ..readError = const DataServiceException('Could not load expenses.');
    addTearDown(service.dispose);
    final store = ExpenseStore(service: service);
    addTearDown(store.dispose);
    await _openExpenses(tester, expenseStore: store);

    expect(find.text('Could not load expenses.'), findsOneWidget);
    expect(find.text('Dinner in Rome'), findsNothing);

    await _tap(tester, _filled('Settle up'));
    expect(find.text('Could not load expenses.'), findsOneWidget);

    service.readError = null;
    await _tap(tester, _outlined('Retry'));
    expect(find.text('Arda → Ata'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Dinner in Rome'), findsOneWidget);
  });

  testWidgets('a failed paid mark shows an error and stays unpaid', (
    tester,
  ) async {
    final service = FakeExpenseService.seeded();
    addTearDown(service.dispose);
    final store = ExpenseStore(service: service);
    addTearDown(store.dispose);
    await _openExpenses(tester, expenseStore: store);
    await _tap(tester, _filled('Settle up'));

    service.writeError = const DataServiceException('Service is down.');
    await _tap(tester, find.widgetWithText(OutlinedButton, 'Paid').first);
    expect(find.text('Service is down.'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsNothing);
  });

  testWidgets('profile keeps Log Out for a user with no trips yet', (
    tester,
  ) async {
    await _logIn(tester, email: 'elif@example.com');
    await _tap(tester, find.text('Profile'));
    expect(find.text('Elif'), findsWidgets);
    expect(find.text('@demoelif · elif@example.com'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Log Out'), findsOneWidget);

    await _tap(tester, find.byKey(const Key('profile-currency')));
    await _tap(tester, find.text('USD').last);
    expect(find.text('Default currency updated.'), findsOneWidget);
  });
}
