import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripmate/main.dart';
import 'package:tripmate/models/trip_poll.dart';
import 'package:tripmate/services/poll_service.dart';
import 'package:tripmate/services/service_exception.dart';

import '../helpers/fake_poll_service.dart';

const _trip = 'interrail-summer';
const _hostel = 'poll-florence-hostel';
const _dayTrip = 'poll-venice-day-trip';

Finder _filled(String label) => find.widgetWithText(FilledButton, label);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Finder _option(String pollId, int index) =>
    find.byKey(Key('poll-option-$pollId-$index'));

String _status(WidgetTester tester, String pollId) =>
    tester.widget<Text>(find.byKey(Key('poll-status-$pollId'))).data!;

/// Logs in as Ada and opens the polls of the Interrail trip.
Future<void> _openPolls(WidgetTester tester, FakePollService service) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 780);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    Provider<PollService>.value(value: service, child: const TripMateApp()),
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
  await _tap(tester, find.text('Polls'));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('shows results, voters and the winner of a closed poll', (
    tester,
  ) async {
    await _openPolls(tester, FakePollService.seeded());
    expect(find.text('Which hostel in Florence?'), findsOneWidget);
    expect(_status(tester, _hostel), 'Asked by Naz · 4 of 5 voted');
    expect(find.text('75%'), findsOneWidget);
    expect(find.text('Ada, Emre, Naz'), findsOneWidget);
    expect(
      find.descendant(
        of: _option(_hostel, 1),
        matching: find.byIcon(Icons.check_circle),
      ),
      findsOneWidget,
      reason: "Ada's own vote is marked",
    );

    expect(_status(tester, _dayTrip), 'Asked by Ata · Closed · 5 votes');
    expect(
      find.descendant(
        of: _option(_dayTrip, 0),
        matching: find.byIcon(Icons.emoji_events_outlined),
      ),
      findsOneWidget,
    );
    expect(find.byTooltip('Poll options'), findsNothing);
  });

  testWidgets('changing and taking back a vote is saved', (tester) async {
    final service = FakePollService.seeded();
    await _openPolls(tester, service);

    await _tap(tester, _option(_hostel, 0));
    expect(find.text('50%'), findsNWidgets(2));
    expect(service.pollsOf(_trip).first.voteOf('ada'), 0);

    await _tap(tester, _option(_hostel, 0));
    expect(_status(tester, _hostel), 'Asked by Naz · 3 of 5 voted');
    expect(find.text('Tap an option to vote.'), findsOneWidget);
    expect(service.pollsOf(_trip).first.voteOf('ada'), isNull);
  });

  testWidgets('a closed poll ignores taps', (tester) async {
    final service = FakePollService.seeded();
    await _openPolls(tester, service);
    await _tap(tester, _option(_dayTrip, 1));
    expect(service.writeCount, 0);
    expect(_status(tester, _dayTrip), 'Asked by Ata · Closed · 5 votes');
  });

  testWidgets('creates a poll after checking the form', (tester) async {
    final service = FakePollService.seeded();
    await _openPolls(tester, service);
    await tester.tap(find.byTooltip('New poll'));
    await tester.pumpAndSettle();

    await _tap(tester, _filled('Create poll'));
    expect(find.text('Please enter a question'), findsOneWidget);
    expect(find.text('Please fill in this option'), findsNWidgets(2));

    await tester.enterText(
      find.byKey(const Key('poll-question')),
      'Dinner on the last night?',
    );
    await tester.enterText(
      find.byKey(const Key('poll-option-field-0')),
      'Pizza',
    );
    await tester.enterText(
      find.byKey(const Key('poll-option-field-1')),
      'pizza',
    );
    await tester.pumpAndSettle();
    expect(find.text('This option is already in the list'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('poll-option-field-1')),
      'Sushi',
    );
    await _tap(tester, find.text('Add option'));
    await tester.enterText(
      find.byKey(const Key('poll-option-field-2')),
      'Tapas',
    );
    await _tap(tester, _filled('Create poll'));

    expect(find.text('Poll created.'), findsOneWidget);
    expect(find.text('Dinner on the last night?'), findsOneWidget);
    final created = service.pollsOf(_trip).last;
    expect(created.options, ['Pizza', 'Sushi', 'Tapas']);
    expect(created.createdBy, 'ada');
    expect(_status(tester, created.id), 'Asked by Ada · 0 of 5 voted');
  });

  testWidgets('the one who asked can close and delete a poll', (tester) async {
    final service = FakePollService(
      polls: [
        TripPoll(
          id: 'poll-ada',
          tripId: _trip,
          question: 'Leave Rome on Tuesday or Wednesday?',
          options: const ['Tuesday', 'Wednesday'],
          createdBy: 'ada',
          votesByUserId: const {'naz': 1, 'ata': 1},
        ),
      ],
    );
    await _openPolls(tester, service);

    await _tap(tester, find.byTooltip('Poll options'));
    await _tap(tester, find.text('Close poll'));
    expect(find.text('Poll closed.'), findsOneWidget);
    expect(service.pollsOf(_trip).single.closed, isTrue);
    expect(find.byIcon(Icons.emoji_events_outlined), findsOneWidget);

    await _tap(tester, find.byTooltip('Poll options'));
    await _tap(tester, find.text('Delete poll'));
    await _tap(tester, _filled('Delete'));
    expect(find.text('Poll deleted.'), findsOneWidget);
    expect(service.pollsOf(_trip), isEmpty);
    expect(find.text('No polls yet'), findsOneWidget);
  });

  testWidgets('a loading error shows a message and retry loads the polls', (
    tester,
  ) async {
    final service = FakePollService.seeded()
      ..readError = const DataServiceException('Could not load the polls.');
    await _openPolls(tester, service);
    expect(find.text('Could not load the polls.'), findsOneWidget);

    service.readError = null;
    await _tap(tester, find.text('Retry'));
    expect(find.text('Which hostel in Florence?'), findsOneWidget);
  });

  testWidgets('a failed vote shows an error and keeps the old result', (
    tester,
  ) async {
    final service = FakePollService.seeded();
    await _openPolls(tester, service);
    service.writeError = const DataServiceException(
      'Could not save your vote.',
    );
    await _tap(tester, _option(_hostel, 0));
    expect(find.text('Could not save your vote.'), findsOneWidget);
    expect(find.text('75%'), findsOneWidget);
  });
}
