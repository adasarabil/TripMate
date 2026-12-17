import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:tripmate/app/step22_routes.dart';
import 'package:tripmate/data/group_store.dart';
import 'package:tripmate/data/user_store.dart';
import 'package:tripmate/models/app_user.dart';

import '../helpers/fake_auth_service.dart';
import '../helpers/fake_group_service.dart';
import '../helpers/fake_user_service.dart';
import '../helpers/test_app.dart';

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Group Detail resolves real UIDs via UserStore, honors owner permissions and clears on logout',
    (tester) async {
      final userService = FakeUserService.seeded();
      await userService.upsertUser(
        const AppUser(
          id: 'uid-can',
          username: 'cankaya',
          displayName: 'Can Kaya',
          email: 'can@example.com',
        ),
      );
      final authService = FakeAuthService.seeded(
        userService: userService,
        initialUid: 'naz',
      );
      final userStore = UserStore(userService);
      final groupStore = GroupStore(
        service: FakeGroupService.seeded(),
        userService: userService,
        userStore: userStore,
      );

      await tester.pumpWidget(
        buildTestApp(
          authService: authService,
          userService: userService,
          userStore: userStore,
          groupStore: groupStore,
        ),
      );
      await tester.pumpAndSettle();

      await _tap(tester, find.text('Groups'));
      expect(find.text('Interrail Gang'), findsOneWidget);

      // Naz is a member (not owner) of Interrail Gang, so remove buttons are hidden.
      await _tap(tester, find.text('Interrail Gang'));
      expect(find.text('Naz Zağlı · You'), findsOneWidget);
      expect(find.byTooltip('Options for Ata Balcı'), findsNothing);

      await _tap(tester, find.byType(BackButton));

      // Create a new group owned by Naz and invite Can via UserService lookup.
      await _tap(tester, find.byTooltip('Create Group'));
      await tester.enterText(find.byType(TextFormField), 'Aegean Sailing');
      await _tap(tester, find.widgetWithText(FilledButton, 'Create Group'));
      expect(find.text('Group created.'), findsOneWidget);
      expect(find.text('Naz Zağlı · Owner · You'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Username'),
        '@cankaya',
      );
      await _tap(tester, find.widgetWithText(FilledButton, 'Invite'));
      expect(find.text('Can Kaya'), findsOneWidget);
      expect(
        find.text('@cankaya was added to Aegean Sailing.'),
        findsOneWidget,
      );
      expect(find.byTooltip('Options for Can Kaya'), findsOneWidget);

      final ctx = tester.element(find.text('Can Kaya'));
      expect(ctx.read<GroupStore>().visibleGroups, isNotEmpty);
      await AppRoute.logOut(ctx);
      await tester.pumpAndSettle();

      expect(groupStore.visibleGroups, isEmpty);
      expect(userStore.byId('uid-can'), isNull);
    },
  );
}
