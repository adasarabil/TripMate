import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripmate/app/step22_routes.dart';
import 'package:tripmate/features/notifications/notification_seen_store.dart';

import '../helpers/fake_auth_service.dart';
import '../helpers/fake_user_service.dart';
import '../helpers/test_app.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    NotificationSeenStore.instance.reset();
  });

  testWidgets('the bell opens the list and clears the new count', (
    tester,
  ) async {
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

    final bell = find.byIcon(Icons.notifications_none);
    expect(bell, findsOneWidget);
    await tester.tap(bell);
    await tester.pumpAndSettle();
    expect(find.text('Notifications'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(NotificationSeenStore.instance.lastSeen, isNotNull);
    expect(find.byTooltip('Notifications'), findsOneWidget);
  });
}
