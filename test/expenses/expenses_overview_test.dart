import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripmate/app/step22_routes.dart';

import '../helpers/fake_auth_service.dart';
import '../helpers/fake_user_service.dart';
import '../helpers/test_app.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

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
    expect(find.text('Route'), findsOneWidget);
  });
}
