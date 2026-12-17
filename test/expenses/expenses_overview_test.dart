import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripmate/app/step22_routes.dart';
import 'package:tripmate/features/expenses/spending_breakdown.dart';

import '../helpers/fake_auth_service.dart';
import '../helpers/fake_user_service.dart';
import '../helpers/test_app.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'category inference respects word boundaries and unknown descriptions',
    () {
      expect(ExpenseCategory.infer('HOTEL in Rome'), ExpenseCategory.stay);
      expect(ExpenseCategory.infer('Coffee bar'), ExpenseCategory.food);
      expect(ExpenseCategory.infer('Train tickets'), ExpenseCategory.transport);
      expect(ExpenseCategory.infer('Postcards'), ExpenseCategory.other);
    },
  );

  testWidgets('Expenses tab sums what you owe and lists each trip', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final users = FakeUserService.seeded();
    await tester.pumpWidget(
      buildTestApp(
        userService: users,
        authService: FakeAuthService.seeded(
          userService: users,
          initialUid: 'ada',
        ),
        initialRoute: AppRoute.home,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Expenses'));
    await tester.pumpAndSettle();

    expect(find.text('You owe'), findsOneWidget);
    expect(find.text("You're owed"), findsOneWidget);
    final interrail = find.byKey(const ValueKey('money-interrail-summer'));
    expect(interrail, findsOneWidget);
    expect(
      find.descendant(of: interrail, matching: find.text('−€28.00')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: interrail, matching: find.text('Your share €123.00')),
      findsOneWidget,
    );

    await tester.tap(interrail);
    await tester.pumpAndSettle();
    expect(find.text('Interrail Summer'), findsOneWidget);
    expect(find.text('Total spent'), findsOneWidget);
    expect(find.byKey(const Key('spending-ring')), findsOneWidget);
    final chart = find.byType(SpendingBreakdown);
    for (final amount in ['€120.00', '€300.00', '€175.00']) {
      expect(
        find.descendant(of: chart, matching: find.text(amount)),
        findsOneWidget,
      );
    }
  });
}
