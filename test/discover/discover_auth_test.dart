import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:tripmate/app/step22_routes.dart';
import 'package:tripmate/data/places_store.dart';
import 'package:tripmate/data/user_store.dart';

import '../helpers/fake_auth_service.dart';
import '../helpers/fake_places_service.dart';
import '../helpers/fake_user_service.dart';
import '../helpers/test_app.dart';

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Discover saves new place logs with AuthProvider UID, resolves author via UserStore and clears on logout',
    (tester) async {
      final userService = FakeUserService.seeded();
      final authService = FakeAuthService.seeded(
        userService: userService,
        initialUid: 'emre',
      );
      final userStore = UserStore(userService);
      final placesService = FakePlacesService.seeded();
      final placesStore = PlacesStore(
        service: placesService,
        userStore: userStore,
      );

      await tester.pumpWidget(
        buildTestApp(
          authService: authService,
          userService: userService,
          userStore: userStore,
          placesStore: placesStore,
        ),
      );
      await tester.pumpAndSettle();

      await _tap(tester, find.text('Interrail Summer'));
      await _tap(tester, find.text('Places'));
      await _tap(tester, find.byTooltip('Add place log'));

      await tester.enterText(
        find.byKey(const Key('log-name')),
        'Piazza Navona',
      );
      await _tap(tester, find.byTooltip('5 stars'));
      await _tap(tester, find.widgetWithText(FilledButton, 'Save Log'));

      expect(find.text('Place log saved.'), findsOneWidget);
      expect(find.text('Piazza Navona'), findsOneWidget);
      // The sample data already has a log by Emre in Rome, so look at the
      // new log's own card.
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text('Piazza Navona'),
            matching: find.byType(Card),
          ),
          matching: find.text('by Emre'),
        ),
        findsOneWidget,
      );

      final savedLog = placesStore
          .logsFor('interrail-summer', 'rome')
          .firstWhere((log) => log.name == 'Piazza Navona');
      expect(savedLog.authorId, 'emre');

      final ctx = tester.element(find.text('Piazza Navona'));
      expect(
        ctx.read<PlacesStore>().logCountForTrips({'interrail-summer'}),
        greaterThan(0),
      );
      await AppRoute.logOut(ctx);
      await tester.pumpAndSettle();

      expect(placesStore.logCountForTrips({'interrail-summer'}), 0);
      expect(userStore.byId('emre'), isNull);
    },
  );
}
