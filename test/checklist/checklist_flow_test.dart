import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripmate/main.dart';
import 'package:tripmate/services/checklist_service.dart';
import 'package:tripmate/services/service_exception.dart';

import '../helpers/fake_checklist_service.dart';

const _trip = 'interrail-summer';

Finder _filled(String label) => find.widgetWithText(FilledButton, label);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// Logs in as Ada and opens the checklist of the Interrail trip.
Future<void> _openChecklist(
  WidgetTester tester,
  FakeChecklistService service,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 780);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    Provider<ChecklistService>.value(
      value: service,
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
  await _tap(tester, find.byTooltip('Trip options'));
  await _tap(tester, find.text('Checklist'));
}

Future<void> _tapFab(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Add item'));
  await tester.pumpAndSettle();
}

String _progress(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('checklist-progress'))).data!;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('shows the shared list with progress and assignees', (
    tester,
  ) async {
    await _openChecklist(tester, FakeChecklistService.seeded());
    expect(find.text('Checklist'), findsOneWidget);
    expect(_progress(tester), '2 of 6 done');
    expect(find.text('Passport or ID card'), findsOneWidget);
    expect(find.text('For everyone'), findsOneWidget);
    expect(find.text('For Ata'), findsOneWidget);
  });

  testWidgets('adds an item for one member', (tester) async {
    final service = FakeChecklistService.seeded();
    await _openChecklist(tester, service);
    await _tapFab(tester);
    await _tap(tester, _filled('Save'));
    expect(find.text('Please enter an item'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('checklist-title')),
      'Sunscreen',
    );
    await _tap(tester, find.byKey(const Key('checklist-assignee')));
    await _tap(tester, find.text('Naz').last);
    await _tap(tester, _filled('Save'));

    expect(find.text('Item added.'), findsOneWidget);
    expect(find.text('Sunscreen'), findsOneWidget);
    expect(_progress(tester), '2 of 7 done');
    final saved = service.itemsOf(_trip).last;
    expect(saved.title, 'Sunscreen');
    expect(saved.assigneeId, 'naz');
    expect(saved.createdBy, 'ada');
  });

  testWidgets('ticking an item updates progress and is saved', (tester) async {
    final service = FakeChecklistService.seeded();
    await _openChecklist(tester, service);
    await _tap(tester, find.byKey(const Key('checklist-done-check-passport')));
    expect(_progress(tester), '3 of 6 done');
    expect(
      service.itemsOf(_trip).firstWhere((i) => i.id == 'check-passport').done,
      isTrue,
    );
  });

  testWidgets('edits and removes an item after confirming', (tester) async {
    final service = FakeChecklistService.seeded();
    await _openChecklist(tester, service);

    await _tap(tester, find.byTooltip('Options for EU plug adapter'));
    await _tap(tester, find.text('Edit'));
    expect(find.text('Edit item'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('checklist-title')),
      'UK plug adapter',
    );
    await _tap(tester, _filled('Save'));
    expect(find.text('Item updated.'), findsOneWidget);
    expect(find.text('UK plug adapter'), findsOneWidget);

    await _tap(tester, find.byTooltip('Options for UK plug adapter'));
    await _tap(tester, find.text('Remove'));
    await _tap(tester, find.text('Cancel'));
    expect(find.text('UK plug adapter'), findsOneWidget);

    await _tap(tester, find.byTooltip('Options for UK plug adapter'));
    await _tap(tester, find.text('Remove'));
    await _tap(tester, _filled('Remove'));
    expect(find.text('Item removed.'), findsOneWidget);
    expect(find.text('UK plug adapter'), findsNothing);
    expect(service.itemsOf(_trip), hasLength(5));
  });

  testWidgets('"For me" keeps only my items and the shared ones', (
    tester,
  ) async {
    await _openChecklist(tester, FakeChecklistService.seeded());
    await _tap(tester, find.text('For me'));
    expect(find.text('Passport or ID card'), findsOneWidget);
    expect(find.text('Interrail pass in the app'), findsOneWidget);
    expect(find.text('EU plug adapter'), findsNothing);
    expect(_progress(tester), '2 of 6 done');
  });

  testWidgets('an empty list invites to add the first item', (tester) async {
    await _openChecklist(tester, FakeChecklistService());
    expect(find.text('Nothing on the list yet'), findsOneWidget);
    await _tap(tester, find.widgetWithText(OutlinedButton, 'Add item'));
    expect(find.text('Add item'), findsWidgets);
    expect(find.byKey(const Key('checklist-title')), findsOneWidget);
  });

  testWidgets('a loading error shows a message and retry loads the list', (
    tester,
  ) async {
    final service = FakeChecklistService.seeded()
      ..readError = const DataServiceException('Could not load the checklist.');
    await _openChecklist(tester, service);
    expect(find.text('Could not load the checklist.'), findsOneWidget);

    service.readError = null;
    await _tap(tester, find.text('Retry'));
    expect(find.text('Passport or ID card'), findsOneWidget);
  });

  testWidgets('a failed tick shows an error and stays unticked', (
    tester,
  ) async {
    final service = FakeChecklistService.seeded();
    await _openChecklist(tester, service);
    service.writeError = const DataServiceException(
      'Could not update the item.',
    );
    await _tap(tester, find.byKey(const Key('checklist-done-check-passport')));
    expect(find.text('Could not update the item.'), findsOneWidget);
    expect(_progress(tester), '2 of 6 done');
  });
}
