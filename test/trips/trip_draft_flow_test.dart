import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripmate/app/step22_routes.dart';
import 'package:tripmate/data/demo_seed_data.dart';
import 'package:tripmate/models/models.dart';
import 'package:tripmate/services/group_service.dart';
import 'package:tripmate/services/trip_draft_service.dart';
import 'package:tripmate/features/trips/trip_format.dart';

import '../helpers/fake_auth_service.dart';
import '../helpers/fake_group_service.dart';
import '../helpers/fake_user_service.dart';
import '../helpers/test_app.dart';

/// Answers only when the test completes [groups].
class _LateGroupService extends FakeGroupService {
  final arriving = Completer<List<Group>>();

  @override
  Stream<List<Group>> watchGroupsForUser(String userId) =>
      Stream.fromFuture(arriving.future);
}

final _complete = TripDraft(
  title: 'Lisbon',
  groupId: 'interrail-gang',
  start: DateTime(2027, 7, 20),
  end: DateTime(2027, 7, 25),
  currencyCode: 'CHF',
);

Finder _filled(String label) => find.widgetWithText(FilledButton, label);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// Starts a new app signed in as Ada, as after closing and reopening it. The
/// drafts come from the device storage, which stays the same.
Future<NavigatorState> _startApp(
  WidgetTester tester, {
  GroupService? groupService,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 900);
  addTearDown(tester.view.reset);
  SharedPreferences.resetStatic();
  final navigator = GlobalKey<NavigatorState>();
  final users = FakeUserService.seeded();
  await tester.pumpWidget(
    buildTestApp(
      key: UniqueKey(),
      userService: users,
      authService: FakeAuthService.seeded(
        userService: users,
        initialUid: 'ada',
      ),
      groupService: groupService,
      tripDraftService: SharedPrefsTripDraftService(),
      initialRoute: AppRoute.home,
      navigatorKey: navigator,
    ),
  );
  await tester.pumpAndSettle();
  return navigator.currentState!;
}

Future<void> _openForm(WidgetTester tester, NavigatorState navigator) async {
  unawaited(navigator.pushNamed<String>(AppRoute.createTrip));
  await tester.pumpAndSettle();
}

Future<TripDraft?> _saved() => SharedPrefsTripDraftService().load('ada');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('an unfinished trip is filled in again after a restart', (
    tester,
  ) async {
    var navigator = await _startApp(tester);
    await _openForm(tester, navigator);
    expect(find.text('Start over'), findsNothing);

    await tester.enterText(find.byKey(const Key('trip-title')), 'Lisbon');
    await _tap(tester, find.byType(DropdownButtonFormField<String>).first);
    await _tap(tester, find.text('Interrail Gang').last);
    await _tap(tester, find.byKey(const Key('trip-start')));
    await _tap(
      tester,
      find.descendant(of: find.byType(Dialog), matching: find.text('20')),
    );
    await _tap(tester, find.text('OK'));
    await _tap(tester, find.byKey(const Key('trip-currency')));
    await _tap(tester, find.textContaining('CHF').last);

    navigator = await _startApp(tester);
    await _openForm(tester, navigator);

    final now = DateTime.now();
    expect(find.text('Restored your unfinished trip.'), findsOneWidget);
    expect(find.text('Lisbon'), findsOneWidget);
    expect(find.text('Interrail Gang'), findsOneWidget);
    expect(
      find.text(TripFormat.fieldDate(DateTime(now.year, now.month, 20))),
      findsOneWidget,
    );
    expect(find.textContaining('CHF'), findsOneWidget);

    await _tap(tester, find.text('Start over'));
    expect(find.text('Start over'), findsNothing);
    expect(find.text('Lisbon'), findsNothing);
    expect(find.text('Interrail Gang'), findsNothing);
    expect(find.textContaining('CHF'), findsNothing);
    expect(await _saved(), isNull);
  });

  testWidgets('creating the trip removes the draft', (tester) async {
    await SharedPrefsTripDraftService().save('ada', _complete);
    final navigator = await _startApp(tester);
    await _openForm(tester, navigator);
    expect(find.text('20/07/2027'), findsOneWidget);

    await _tap(tester, _filled('Create Trip'));
    await _tap(tester, _filled('Confirm'));
    expect(find.text('Trip created.'), findsOneWidget);
    expect(await _saved(), isNull);
  });

  testWidgets('the restored group stays while groups are still loading', (
    tester,
  ) async {
    await SharedPrefsTripDraftService().save('ada', _complete);
    final service = _LateGroupService();
    final navigator = await _startApp(tester, groupService: service);
    unawaited(navigator.pushNamed<String>(AppRoute.createTrip));
    // The spinner never settles, so pump a few frames instead.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect((await _saved())?.groupId, 'interrail-gang');

    service.arriving.complete(DemoSeedData.groups.map(Group.fromMap).toList());
    await tester.pumpAndSettle();
    expect(find.text('Interrail Gang'), findsOneWidget);
  });

  testWidgets('logging out removes only that user\'s draft', (tester) async {
    await SharedPrefsTripDraftService().save('ada', _complete);
    await SharedPrefsTripDraftService().save('naz', _complete);
    await _startApp(tester);

    await AppRoute.logOut(tester.element(find.byType(Scaffold).last));
    await tester.pumpAndSettle();

    expect(find.text('Welcome back'), findsOneWidget);
    expect(await _saved(), isNull);
    expect(await SharedPrefsTripDraftService().load('naz'), _complete);
  });

  testWidgets('saved values the form cannot offer are ignored', (tester) async {
    await SharedPrefsTripDraftService().save(
      'ada',
      TripDraft(
        title: 'Lisbon',
        groupId: 'deleted-group',
        start: DateTime(1999, 1, 1),
        currencyCode: 'XXX',
        coverAsset: 'assets/images/missing.png',
      ),
    );
    final navigator = await _startApp(tester);
    await _openForm(tester, navigator);

    expect(tester.takeException(), isNull);
    expect(find.text('Lisbon'), findsOneWidget);
    expect(find.text('01/01/1999'), findsNothing);
    expect(find.textContaining('XXX'), findsNothing);
    expect(find.textContaining('EUR'), findsOneWidget);

    await _tap(tester, _filled('Create Trip'));
    expect(find.text('Select a travel group'), findsOneWidget);
    expect(find.text('Select a start date'), findsOneWidget);
  });
}
