import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:tripmate/app/trip_notifications.dart';
import 'package:tripmate/data/expense_store.dart';
import 'package:tripmate/data/settings_provider.dart';
import 'package:tripmate/data/trip_store.dart';
import 'package:tripmate/features/trips/trip_format.dart';
import 'package:tripmate/services/notification_service.dart';

import '../helpers/fake_trip_service.dart';
import '../helpers/test_app.dart';

class _FakeNotifications implements NotificationService {
  final scheduled = <List<TripReminder>>[];
  final shown = <({String title, String body})>[];
  var cancels = 0;

  @override
  Future<void> scheduleReminders(List<TripReminder> reminders) async =>
      scheduled.add(reminders);

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
  }) async => shown.add((title: title, body: body));

  @override
  Future<void> cancelReminders() async => cancels++;
}

const _trip = 'interrail-summer';

Finder _filled(String label) => find.widgetWithText(FilledButton, label);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _logIn(WidgetTester tester, _FakeNotifications fake) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 900);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    Provider<NotificationService>.value(value: fake, child: buildTestApp()),
  );
  await _tap(tester, _filled('Log In'));
  await tester.enterText(
    find.byKey(const Key('auth-email')),
    'ada@example.com',
  );
  await tester.enterText(find.byKey(const Key('auth-password')), 'tripmate123');
  await _tap(tester, _filled('Log In'));
}

T _read<T>(WidgetTester tester) =>
    tester.element(find.byType(Scaffold).first).read<T>();

void main() {
  group('buildTripReminders', () {
    late FakeTripService service;
    late TripStore store;

    setUp(() async {
      service = FakeTripService.seeded();
      store = TripStore(service: service)
        ..bindUser('ada')
        ..bindTripTransport(_trip);
      await pumpEventQueue();
    });

    tearDown(() {
      store.dispose();
      service.dispose();
    });

    List<TripReminder> build({DateTime? now, bool Function(String)? loaded}) =>
        buildTripReminders(
          [store.byId(_trip)!],
          legsOf: store.legsOf,
          transportLoaded: loaded ?? (_) => true,
          now: now ?? DateTime(2027, 7, 1),
        );

    test('the evening before the start and before each move', () {
      final reminders = build();
      expect(reminders.map((r) => r.title), [
        'Interrail Summer starts tomorrow',
        'Tomorrow: Rome → Florence',
        'Tomorrow: Florence → Venice',
      ]);
      expect(reminders.map((r) => r.at), [
        DateTime(2027, 7, 11, 18),
        DateTime(2027, 7, 13, 18),
        DateTime(2027, 7, 15, 18),
      ]);
      expect(reminders.first.body, 'First stop: Rome · Hotel Roma');
      // Times are shown in the phone's time zone, like on the Route tab.
      final bus = store.legsOf(_trip).first.cheapest!;
      expect(
        reminders[1].body,
        'Bus at ${TripFormat.time(bus.departure)} · FlixBus · €19.00',
      );
      expect(reminders[2].body, startsWith('Train at '));
    });

    test('a leg without options says so only when transport is known', () {
      final trip = store.byId(_trip)!;
      List<RouteLeg> bare(String id) => [
        for (final leg in store.legsOf(id))
          RouteLeg(
            index: leg.index,
            from: leg.from,
            to: leg.to,
            cheapest: null,
          ),
      ];
      String lastBody({required bool loaded}) => buildTripReminders(
        [trip],
        legsOf: bare,
        transportLoaded: (_) => loaded,
        now: DateTime(2027, 7, 1),
      ).last.body;
      expect(
        lastBody(loaded: true),
        'No transport saved yet. Compare options in TripMate.',
      );
      expect(
        lastBody(loaded: false),
        'Check your transport options in TripMate.',
      );
    });

    test('only reminders still ahead are kept', () {
      expect(build(now: DateTime(2027, 7, 13, 18)).map((r) => r.title), [
        'Tomorrow: Florence → Venice',
      ]);
      expect(build(now: DateTime(2027, 8)), isEmpty);
    });

    test('IDs are stable and different per reminder', () {
      final ids = build().map((r) => r.id).toList();
      expect(ids.toSet(), hasLength(ids.length));
      expect(build().map((r) => r.id), ids);
      expect(reminderId(_trip, 'start'), reminderId(_trip, 'start'));
      expect(ids.every((id) => id > 0), isTrue);
    });
  });

  test('only expenses added by others after the first load are new', () {
    Expense expense(String id, String payer) => Expense(
      id: id,
      tripId: 't',
      description: id,
      amountMinor: 100,
      paidByUserId: payer,
      sharesMinorById: {payer: 100},
      splitType: SplitType.equal,
    );
    final tracker = ExpenseActivityTracker();
    final old = [expense('a', 'naz')];
    expect(tracker.newFromOthers('t', old, 'ada'), isEmpty);
    expect(
      tracker
          .newFromOthers('t', [
            ...old,
            expense('b', 'naz'),
            expense('c', 'ada'),
          ], 'ada')
          .map((e) => e.id),
      ['b'],
    );
    tracker.clear();
    expect(tracker.newFromOthers('t', [expense('d', 'naz')], 'ada'), isEmpty);
  });

  group('TripNotificationsHost', () {
    testWidgets('schedules reminders once after logging in', (tester) async {
      final fake = _FakeNotifications();
      await _logIn(tester, fake);
      expect(fake.scheduled, isNotEmpty);
      final titles = fake.scheduled.last.map((r) => r.title);
      expect(titles, contains('Interrail Summer starts tomorrow'));
      final count = fake.scheduled.length;

      // Unchanged trips are not scheduled again.
      _read<TripStore>(tester).retryTrips();
      await tester.pumpAndSettle();
      expect(fake.scheduled.length, count);
    });

    testWidgets('turning notifications off cancels the reminders', (
      tester,
    ) async {
      final fake = _FakeNotifications();
      await _logIn(tester, fake);
      await _read<SettingsProvider>(tester).setNotificationsEnabled(false);
      await tester.pumpAndSettle();
      expect(fake.cancels, 1);

      final count = fake.scheduled.length;
      await _read<SettingsProvider>(tester).setNotificationsEnabled(true);
      await tester.pumpAndSettle();
      expect(fake.scheduled.length, count + 1);
    });

    testWidgets('a new expense from another member is announced', (
      tester,
    ) async {
      final fake = _FakeNotifications();
      await _logIn(tester, fake);
      await _tap(tester, find.text('Interrail Summer'));
      await _tap(tester, find.text('Expenses'));
      expect(fake.shown, isEmpty, reason: 'old expenses stay quiet');

      final expenses = _read<ExpenseStore>(tester);
      await expenses.addExpense(
        tripId: _trip,
        description: 'Gelato',
        amountMinor: 1200,
        paidByUserId: 'naz',
        sharesMinorById: const {'naz': 600, 'ada': 600},
        splitType: SplitType.custom,
      );
      await expenses.addExpense(
        tripId: _trip,
        description: 'My own coffee',
        amountMinor: 300,
        paidByUserId: 'ada',
        sharesMinorById: const {'ada': 300},
        splitType: SplitType.equal,
      );
      await tester.pumpAndSettle();

      expect(fake.shown, hasLength(1));
      expect(fake.shown.single.title, 'Naz added an expense');
      expect(fake.shown.single.body, 'Gelato · €12.00 · Interrail Summer');
    });

    testWidgets('no announcements while notifications are off', (tester) async {
      final fake = _FakeNotifications();
      await _logIn(tester, fake);
      await _read<SettingsProvider>(tester).setNotificationsEnabled(false);
      await _tap(tester, find.text('Interrail Summer'));
      await _tap(tester, find.text('Expenses'));
      await _read<ExpenseStore>(tester).addExpense(
        tripId: _trip,
        description: 'Gelato',
        amountMinor: 1200,
        paidByUserId: 'naz',
        sharesMinorById: const {'naz': 1200},
        splitType: SplitType.equal,
      );
      await tester.pumpAndSettle();
      expect(fake.shown, isEmpty);
    });
  });
}
