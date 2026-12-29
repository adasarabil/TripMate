import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripmate/main.dart';
import 'package:tripmate/models/checklist_item.dart';
import 'package:tripmate/models/expense.dart';
import 'package:tripmate/models/trip_poll.dart';
import 'package:tripmate/services/checklist_service.dart';
import 'package:tripmate/services/poll_service.dart';

import '../helpers/fake_checklist_service.dart';
import '../helpers/fake_expense_service.dart';
import '../helpers/fake_poll_service.dart';

const _trip = 'interrail-summer';

/// The smallest phone screen we support (iPhone SE, first generation).
const _smallScreen = Size(320, 568);

/// Texts as long as their forms allow, with long words that cannot wrap
/// early. A checklist item may have 120 characters, a poll question 160 and
/// an option 80.
const _longItem =
    'Universal-travel-adapter-with-USB-C-ports for the night train from '
    'Vienna to Venice, plus a spare cable for everyone';
const _longQuestion =
    'Which of these extraordinarily well-reviewed hostels near Firenze '
    'Santa Maria Novella should we book for the three nights in Florence?';
const _longOption = 'Ostello-Bello-Firenze-with-rooftop-terrace-and-breakfast';
final _longDescription =
    'Dinner at the trattoria next to the Ponte Vecchio for everyone '
        'including dessert, wine and the tip ' *
    2;

Finder _filled(String label) => find.widgetWithText(FilledButton, label);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// Logs in as Ada on a normal phone, opens the Interrail trip and then
/// switches to the small screen, so only the trip screens are checked.
Future<void> _openTrip(WidgetTester tester, Widget app) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 780);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(app);
  await _tap(tester, _filled('Log In'));
  await tester.enterText(
    find.byKey(const Key('auth-email')),
    'ada@example.com',
  );
  await tester.enterText(find.byKey(const Key('auth-password')), 'tripmate123');
  await _tap(tester, _filled('Log In'));
  await _tap(tester, find.text('Interrail Summer'));
  tester.view.physicalSize = _smallScreen;
  await tester.pumpAndSettle();
}

/// Scrolls through the first list on screen, so every row is built once.
/// Flutter fails the test if any row overflows.
Future<void> _scrollToEnd(WidgetTester tester) async {
  await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a long checklist item fits on a small screen', (tester) async {
    final service = FakeChecklistService.seeded();
    await service.addItem(
      ChecklistItem(
        id: '',
        tripId: _trip,
        title: _longItem,
        createdBy: 'ada',
        assigneeId: 'arda',
      ),
    );
    await _openTrip(
      tester,
      Provider<ChecklistService>.value(
        value: service,
        child: const TripMateApp(),
      ),
    );
    await _tap(tester, find.text('Checklist'));
    await _scrollToEnd(tester);

    expect(find.text(_longItem), findsOneWidget);
    expect(find.text('For Arda'), findsWidgets);

    await _tap(tester, find.byTooltip('Add item'));
    await tester.enterText(find.byKey(const Key('checklist-title')), _longItem);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('a long poll question and options fit on a small screen', (
    tester,
  ) async {
    final service = FakePollService.seeded();
    await service.addPoll(
      TripPoll(
        id: '',
        tripId: _trip,
        question: _longQuestion,
        options: const [_longOption, 'Plus Florence', 'Hostel Archi Rossi'],
        createdBy: 'ada',
        votesByUserId: const {'ada': 0, 'naz': 0, 'arda': 1},
        closed: true,
      ),
    );
    await _openTrip(
      tester,
      Provider<PollService>.value(value: service, child: const TripMateApp()),
    );
    await _tap(tester, find.text('Polls'));
    await _scrollToEnd(tester);

    expect(find.text(_longQuestion), findsOneWidget);
    expect(find.textContaining(_longOption), findsWidgets);
  });

  testWidgets('a long expense and big amounts fit on a small screen', (
    tester,
  ) async {
    final service = FakeExpenseService.seeded();
    await service.addExpense(
      Expense(
        id: '',
        tripId: _trip,
        description: _longDescription,
        amountMinor: 987654321,
        paidByUserId: 'naz',
        sharesMinorById: const {'ada': 493827161, 'naz': 493827160},
        splitType: SplitType.custom,
      ),
    );
    await _openTrip(tester, TripMateApp(expenseService: service));
    await _tap(tester, find.text('Expenses'));
    await _scrollToEnd(tester);
    expect(find.text(_longDescription), findsOneWidget);

    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await tester.pumpAndSettle();
    await _tap(tester, _filled('Settle up'));
    await _scrollToEnd(tester);
    expect(find.widgetWithText(OutlinedButton, 'Paid'), findsWidgets);
  });
}
