import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:tripmate/data/expense_store.dart';
import 'package:tripmate/main.dart';
import 'package:tripmate/services/exchange_rate_service.dart';
import 'package:tripmate/services/service_exception.dart';

/// Fixed rates, or a failure while [error] is set.
class _FakeRates implements ExchangeRateService {
  final requests = <String>[];
  DataServiceException? error;

  /// Set to answer like a rate that was saved earlier.
  DateTime? savedAt;

  @override
  Future<ExchangeRate> rate(String from, String to) async {
    requests.add('$from>$to');
    final failure = error;
    if (failure != null) throw failure;
    final value = switch (from) {
      'CHF' => 1.0756,
      'HUF' => 0.0025,
      _ => 1.0,
    };
    return (value: value, savedAt: savedAt);
  }
}

Finder _filled(String label) => find.widgetWithText(FilledButton, label);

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

Future<void> _openAddExpense(WidgetTester tester, _FakeRates rates) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 900);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    Provider<ExchangeRateService>.value(
      value: rates,
      child: const TripMateApp(),
    ),
  );
  await _tap(tester, _filled('Log In'));
  await tester.enterText(
    find.byKey(const Key('auth-email')),
    'ada@example.com',
  );
  await tester.enterText(find.byKey(const Key('auth-password')), 'tripmate123');
  await _tap(tester, _filled('Log In'));
  await _tap(tester, find.text('Interrail Summer'));
  await _tap(tester, find.text('Expenses'));
  await tester.tap(find.byTooltip('Add expense'));
  await tester.pumpAndSettle();
}

Future<void> _pickCurrency(WidgetTester tester, String code) async {
  await _tap(tester, find.byKey(const Key('expense-currency')));
  await tester.tap(find.text(code).last);
  await tester.pumpAndSettle();
}

ExpenseStore _expenses(WidgetTester tester) =>
    tester.element(find.byType(Scaffold).last).read<ExpenseStore>();

void main() {
  testWidgets('an expense paid in CHF is saved in EUR with the fixed rate', (
    tester,
  ) async {
    final rates = _FakeRates();
    await _openAddExpense(tester, rates);
    expect(find.byKey(const Key('expense-rate')), findsNothing);

    await _enter(tester, 'expense-description', 'Zurich lunch');
    await _pickCurrency(tester, 'CHF');
    expect(rates.requests, ['CHF>EUR']);
    expect(find.text('1.0756'), findsOneWidget);
    expect(find.text('Amount (CHF)'), findsOneWidget);

    await _enter(tester, 'expense-amount', '45');
    expect(
      find.text('≈ €48.40 in EUR. The rate is fixed when you save.'),
      findsOneWidget,
    );

    await _tap(tester, _filled('Save Expense'));
    expect(find.textContaining('CHF 45.00 (≈ €48.40)'), findsOneWidget);
    await _tap(tester, _filled('Save'));

    final saved = _expenses(tester)
        .expensesFor('interrail-summer')
        .firstWhere((e) => e.isForeign);
    expect(saved.amountMinor, 4840);
    expect(saved.originalAmountMinor, 4500);
    expect(saved.originalCurrencyCode, 'CHF');
    expect(saved.exchangeRate, 1.0756);
    expect(saved.sharesMinorById.values.fold(0, (a, b) => a + b), 4840);
    expect(find.textContaining('· CHF 45.00'), findsOneWidget);
  });

  testWidgets('a rate saved earlier is filled in with its date', (
    tester,
  ) async {
    final rates = _FakeRates()..savedAt = DateTime(2027, 6, 30, 14, 5);
    await _openAddExpense(tester, rates);
    await _pickCurrency(tester, 'CHF');

    expect(find.text('1.0756'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('expense-rate-saved')),
        matching: find.textContaining('14:05'),
        matchRoot: true,
      ),
      findsOneWidget,
    );

    // A rate the user typed is not the saved one any more.
    await _enter(tester, 'expense-rate', '1.08');
    expect(find.byKey(const Key('expense-rate-saved')), findsNothing);

    await _tap(tester, find.byTooltip("Load today's rate"));
    expect(find.byKey(const Key('expense-rate-saved')), findsOneWidget);

    rates.savedAt = null;
    await _tap(tester, find.byTooltip("Load today's rate"));
    expect(find.byKey(const Key('expense-rate-saved')), findsNothing);
  });

  testWidgets('custom shares typed in HUF still add up after conversion', (
    tester,
  ) async {
    final rates = _FakeRates();
    await _openAddExpense(tester, rates);
    await _enter(tester, 'expense-description', 'Budapest bath');
    await _pickCurrency(tester, 'HUF');
    await _enter(tester, 'expense-amount', '10001');
    await _tap(tester, find.text('Custom'));
    const shares = {
      'ada': '3333.67',
      'naz': '3333.67',
      'ata': '3333.66',
      'emre': '0',
      'arda': '0',
    };
    for (final MapEntry(:key, :value) in shares.entries) {
      await _enter(tester, 'expense-share-$key', value);
    }
    await _tap(tester, _filled('Save Expense'));
    await _tap(tester, _filled('Save'));

    final saved = _expenses(tester)
        .expensesFor('interrail-summer')
        .firstWhere((e) => e.isForeign);
    expect(saved.amountMinor, 2500); // HUF 10,001 × 0.0025 ≈ €25.00
    expect(saved.sharesMinorById.values.fold(0, (a, b) => a + b), 2500);
    expect(saved.sharesMinorById.keys, unorderedEquals(['ada', 'naz', 'ata']));
  });

  testWidgets('when the rate cannot be loaded it can be typed in', (
    tester,
  ) async {
    final rates = _FakeRates()
      ..error = const DataServiceException('Rates are offline.');
    await _openAddExpense(tester, rates);
    await _enter(tester, 'expense-description', 'Prague tram');
    await _pickCurrency(tester, 'CZK');
    expect(find.text('Rates are offline.'), findsOneWidget);

    await _enter(tester, 'expense-amount', '100');
    await _tap(tester, _filled('Save Expense'));
    expect(find.text('Enter the rate'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);

    await _enter(tester, 'expense-rate', '0,04');
    expect(find.text('Use a dot, e.g. 1.0756'), findsOneWidget);
    await _enter(tester, 'expense-rate', '0.04');
    await _tap(tester, _filled('Save Expense'));
    await _tap(tester, _filled('Save'));

    final saved = _expenses(tester)
        .expensesFor('interrail-summer')
        .firstWhere((e) => e.isForeign);
    expect(saved.amountMinor, 400);
    expect(saved.exchangeRate, 0.04);
  });

  testWidgets('switching back to the trip currency hides the rate', (
    tester,
  ) async {
    await _openAddExpense(tester, _FakeRates());
    await _pickCurrency(tester, 'CHF');
    expect(find.byKey(const Key('expense-rate')), findsOneWidget);
    await _pickCurrency(tester, 'EUR');
    expect(find.byKey(const Key('expense-rate')), findsNothing);
    expect(find.text('Amount (€)'), findsOneWidget);
  });
}
