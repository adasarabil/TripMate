import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tripmate/app/step22_routes.dart';

import '../helpers/fake_auth_service.dart';
import '../helpers/test_app.dart';

Future<void> _openTrips(WidgetTester tester) async {
  await tester.pumpWidget(
    buildTestApp(
      authService: FakeAuthService.seeded(initialUid: 'ada'),
      initialRoute: AppRoute.home,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    // Measure the narrow layout with the app's proportional typeface.
    final inter = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Inter-SemiBold.ttf'));
    await inter.load();
  });

  final indicator = find.byKey(const Key('main-tab-indicator'));

  testWidgets('tab indicator follows rapid taps above the safe area', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 700);
    tester.view.padding = const FakeViewPadding(bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.reset);
    await _openTrips(tester);

    final bar = find.byType(BottomNavigationBar);
    double tabX(String label) => tester
        .getCenter(find.descendant(of: bar, matching: find.text(label)))
        .dx;
    expect(tester.getBottomLeft(bar).dy, lessThanOrEqualTo(700 - 34));
    final create = find.byTooltip('Create trip');
    expect(tester.getCenter(create).dy, closeTo(tester.getCenter(bar).dy, 1));
    expect(
      tester.getTopLeft(create).dx,
      greaterThan(tester.getTopRight(bar).dx),
    );
    expect(tester.getCenter(indicator).dx, closeTo(tabX('Trips'), 1));

    await tester.tap(find.text('Profile'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final x = tester.getCenter(indicator).dx;
    expect(x, greaterThan(tabX('Trips')));
    expect(x, lessThan(tabX('Profile')));
    await tester.tap(find.text('Groups'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(indicator).dx, closeTo(tabX('Groups'), 1));
    expect(find.text('My Groups'), findsOneWidget);
    expect(find.text('My Trips'), findsNothing);
  });

  testWidgets('reduced motion moves the indicator immediately', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _openTrips(tester);
    await tester.tap(find.text('Groups'));
    await tester.pump();
    expect(
      tester.getCenter(indicator).dx,
      closeTo(tester.getCenter(find.text('Groups')).dx, 1),
    );
    await tester.pumpAndSettle();
  });
}
