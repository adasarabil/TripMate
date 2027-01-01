import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripmate/app/step22_routes.dart';
import 'package:tripmate/data/group_store.dart';
import 'package:tripmate/data/settings_provider.dart';
import 'package:tripmate/data/trip_store.dart';
import 'package:tripmate/features/groups/invite_qr.dart';
import 'package:tripmate/main.dart';
import 'package:tripmate/models/group.dart';
import 'package:tripmate/models/user_preferences.dart';
import 'package:tripmate/services/preferences_service.dart';
import 'package:tripmate/services/service_exception.dart';

import '../helpers/fake_group_service.dart';
import '../helpers/fake_preferences_service.dart';

Finder _filled(String label) => find.widgetWithText(FilledButton, label);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _openGroups(
  WidgetTester tester, {
  Size size = const Size(390, 780),
  PreferencesService? preferencesService,
  GroupStore? groupStore,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    TripMateApp(preferencesService: preferencesService, groupStore: groupStore),
  );
  await _tap(tester, _filled('Log In'));
  await tester.enterText(
    find.byKey(const Key('auth-email')),
    'ada@example.com',
  );
  await tester.enterText(find.byKey(const Key('auth-password')), 'tripmate123');
  await _tap(tester, _filled('Log In'));
  await _tap(tester, find.text('Groups'));
}

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  await tester.dragUntilVisible(
    target,
    find.byType(ListView).last,
    const Offset(0, -200),
  );
  await tester.pumpAndSettle();
}

BuildContext _ctx(WidgetTester tester) =>
    tester.element(find.byType(Scaffold).last);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('My Groups lists seeds with member and trip counts', (
    tester,
  ) async {
    await _openGroups(tester);
    expect(find.text('My Groups'), findsOneWidget);
    expect(find.text('Interrail Gang'), findsOneWidget);
    expect(find.text('5 members · 1 trip'), findsOneWidget);
    expect(find.text('Weekend Izmir'), findsOneWidget);
    expect(find.text('Balkan Tour'), findsOneWidget);
    expect(find.text('Cappadocia Crew'), findsNothing);

    // Removing a trip elsewhere updates the trip count here.
    _ctx(tester).read<TripStore>().removeTrip('interrail-summer');
    await tester.pumpAndSettle();
    expect(find.text('5 members · 0 trips'), findsOneWidget);
  });

  testWidgets('Create Group validates the name and opens the new detail', (
    tester,
  ) async {
    await _openGroups(tester);
    await _tap(tester, find.byTooltip('Create Group'));
    await tester.enterText(find.byType(TextFormField), '   ');
    await _tap(tester, _filled('Create Group'));
    expect(find.text('Enter a group name'), findsOneWidget);
    expect(_ctx(tester).read<GroupStore>().visibleGroups, hasLength(3));

    await tester.enterText(find.byType(TextFormField), '  Ski Trip ');
    await _tap(tester, _filled('Create Group'));
    expect(find.widgetWithText(AppBar, 'Ski Trip'), findsOneWidget);
    expect(find.text('MEMBERS (1)'), findsOneWidget);
    expect(find.text('No trips for this group yet.'), findsOneWidget);

    await _tap(tester, find.byType(BackButton));
    expect(find.text('1 member · 0 trips'), findsOneWidget);
    expect(_ctx(tester).read<GroupStore>().visibleGroups, hasLength(4));
  });

  testWidgets('the owner is told to hand the group over before leaving', (
    tester,
  ) async {
    await _openGroups(tester);
    await _tap(tester, find.byTooltip('Options for Weekend Izmir'));
    await _tap(tester, find.text('Leave'));
    expect(find.text('You own this group'), findsOneWidget);
    expect(find.textContaining('choose Make owner'), findsOneWidget);
    await _tap(tester, _filled('OK'));
    expect(find.text('Weekend Izmir'), findsOneWidget);
    expect(_ctx(tester).read<GroupStore>().isVisible('weekend-izmir'), isTrue);

    await _tap(tester, find.text('Weekend Izmir'));
    await _tap(tester, find.byTooltip('Group options'));
    await _tap(tester, find.text('Leave group'));
    expect(find.text('You own this group'), findsOneWidget);
    await _tap(tester, _filled('OK'));
    expect(find.widgetWithText(AppBar, 'Weekend Izmir'), findsOneWidget);
  });

  testWidgets('leave hides a group, Cancel keeps it, code joins it again', (
    tester,
  ) async {
    await _openGroups(tester);
    await _ctx(tester)
        .read<GroupStore>()
        .transferOwnership('weekend-izmir', 'naz');
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('Options for Weekend Izmir'));
    await _tap(tester, find.text('Leave'));
    await _tap(tester, find.text('Cancel'));
    expect(find.text('Weekend Izmir'), findsOneWidget);

    await _tap(tester, find.byTooltip('Options for Weekend Izmir'));
    await _tap(tester, find.text('Leave'));
    await _tap(tester, _filled('Leave'));
    expect(find.text('Weekend Izmir'), findsNothing);
    final store = _ctx(tester).read<GroupStore>();
    expect(store.byId('weekend-izmir')?.name, 'Weekend Izmir');
    expect(
      _ctx(tester).read<TripStore>().byId('weekend-in-izmir')?.groupId,
      'weekend-izmir',
    );

    await _tap(tester, find.text('Join with invite code'));
    await tester.enterText(find.byType(TextFormField), 'trp-iz3r');
    await _tap(tester, _filled('Join Group'));
    expect(find.widgetWithText(AppBar, 'Weekend Izmir'), findsOneWidget);
  });

  testWidgets('Join Group handles empty, unknown, member and valid codes', (
    tester,
  ) async {
    await _openGroups(tester);
    await _tap(tester, find.text('Join with invite code'));
    expect(find.text('Got an invite code?'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);

    await _tap(tester, _filled('Join Group'));
    expect(find.text('Enter an invite code'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), 'TRP-0000');
    await _tap(tester, _filled('Join Group'));
    expect(find.text('No group found with this code'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), 'TRP-4K9X');
    await _tap(tester, _filled('Join Group'));
    expect(
      find.text('You are already a member of Interrail Gang'),
      findsOneWidget,
    );
    expect(find.text('Got an invite code?'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), ' trp-7m2q ');
    await _tap(tester, _filled('Join Group'));
    expect(find.widgetWithText(AppBar, 'Cappadocia Crew'), findsOneWidget);
    expect(find.text('MEMBERS (3)'), findsOneWidget);

    await _tap(tester, find.byType(BackButton));
    expect(find.text('Cappadocia Crew'), findsOneWidget);
    expect(find.text('3 members · 0 trips'), findsOneWidget);
  });

  testWidgets('group actions show a SnackBar when the service fails', (
    tester,
  ) async {
    final service = FakeGroupService.seeded();
    final store = GroupStore(service: service)..bindUser('ada');
    addTearDown(store.dispose);
    await _openGroups(tester, groupStore: store);
    expect(find.text('Interrail Gang'), findsOneWidget);

    service.error = const DataServiceException('Could not join the group.');
    await _tap(tester, find.text('Join with invite code'));
    await tester.enterText(find.byType(TextFormField), 'TRP-7M2Q');
    await _tap(tester, _filled('Join Group'));
    expect(find.text('Could not join the group.'), findsOneWidget);
    expect(find.text('Got an invite code?'), findsOneWidget);

    service.error = null;
    await _tap(tester, _filled('Join Group'));
    expect(find.widgetWithText(AppBar, 'Cappadocia Crew'), findsOneWidget);
  });

  testWidgets('Group Detail copies, shares, invites and removes', (
    tester,
  ) async {
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    // A null reply makes share_plus report "unavailable", as on a platform
    // without a native share sheet.
    String? shared;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) async {
        shared = (call.arguments as Map)['text'] as String?;
        return null;
      },
    );

    await _openGroups(tester);
    await _tap(tester, find.text('Interrail Gang'));
    expect(find.text('TRP-4K9X'), findsOneWidget);
    expect(find.text('MEMBERS (5)'), findsOneWidget);

    await _tap(tester, find.widgetWithText(OutlinedButton, 'Copy'));
    expect(clipboard, 'TRP-4K9X');
    expect(find.text('Invite code TRP-4K9X copied.'), findsOneWidget);

    // Without a native share sheet the in-app share sheet opens.
    await _tap(tester, _filled('Share'));
    expect(shared, contains('TRP-4K9X'));
    expect(find.text('Share invite'), findsOneWidget);
    await _tap(tester, _filled('Copy invite code'));
    expect(find.text('Share invite'), findsNothing);

    final invite = find.widgetWithText(FilledButton, 'Invite');
    await _tap(tester, invite);
    expect(find.text('Enter a username'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Username'),
      'nobody',
    );
    await _tap(tester, invite);
    expect(find.text('No user found with @nobody'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Username'),
      '@nazzagli',
    );
    await _tap(tester, invite);
    expect(find.text('@nazzagli is already a member'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Username'),
      ' @DemoElif',
    );
    await _tap(tester, invite);
    expect(find.text('MEMBERS (6)'), findsOneWidget);
    expect(find.text('@demoelif'), findsOneWidget);

    // Ada owns the group: only other members have an options menu.
    expect(find.byTooltip('Options for Ada Derviş Sarabil'), findsNothing);
    await _tap(tester, find.byTooltip('Options for Elif'));
    await _tap(tester, find.text('Remove'));
    await _tap(tester, _filled('Remove'));
    expect(find.text('MEMBERS (5)'), findsOneWidget);
    expect(find.text('@demoelif'), findsNothing);

    await _tap(tester, find.text('Interrail Summer'));
    expect(find.text('Florence'), findsWidgets);
    await _tap(tester, find.byType(BackButton));

    await _tap(tester, find.byTooltip('Options for Interrail Summer'));
    await _tap(tester, find.text('Remove'));
    expect(find.textContaining('also removed from My Trips'), findsOneWidget);
    await _tap(tester, _filled('Confirm'));
    expect(find.text('No trips for this group yet.'), findsOneWidget);
    expect(_ctx(tester).read<TripStore>().byId('interrail-summer'), isNull);

    await _ctx(tester)
        .read<GroupStore>()
        .transferOwnership('interrail-gang', 'naz');
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('Group options'));
    await _tap(tester, find.text('Leave group'));
    await _tap(tester, _filled('Leave'));
    expect(find.text('My Groups'), findsOneWidget);
    expect(find.text('Interrail Gang'), findsNothing);
  });

  testWidgets('Group Detail shows the activity feed and the full list', (
    tester,
  ) async {
    await _openGroups(tester);
    await _tap(tester, find.text('Interrail Gang'));
    await tester.enterText(
      find.widgetWithText(TextField, 'Username'),
      'demoelif',
    );
    await _tap(tester, find.widgetWithText(FilledButton, 'Invite'));

    await _scrollTo(tester, find.text('ACTIVITY'));
    await _scrollTo(tester, find.text('Naz joined the group'));
    expect(find.text('You added Elif'), findsOneWidget);
    expect(find.text('just now'), findsOneWidget);
    // Only the five newest entries are shown here.
    expect(find.text('You created the group'), findsNothing);

    await _tap(tester, find.widgetWithText(TextButton, 'See all'));
    expect(find.text('Interrail Gang · Activity'), findsOneWidget);
    expect(find.text('You created the group'), findsOneWidget);
    expect(find.text('You added Elif'), findsOneWidget);

    await _tap(tester, find.byType(BackButton));
    expect(find.text('You added Elif'), findsOneWidget);
  });

  testWidgets('Create Group keeps the name within the rules limit', (
    tester,
  ) async {
    await _openGroups(tester);
    await _tap(tester, find.byTooltip('Create Group'));
    final field = find.byType(TextFormField);

    // Typing or pasting more than 100 characters is cut at 100.
    await tester.enterText(field, 'Interrail ' * 15);
    await tester.pump();
    expect(
      tester.widget<TextFormField>(field).controller!.text.length,
      Group.maxNameLength,
    );
    expect(find.text('100/100'), findsOneWidget);

    // 40 emoji fit the counter, but the rules count 3 code units for each,
    // 120 in total, so the form stops them before saving.
    await tester.enterText(field, '🏖️' * 40);
    await _tap(tester, _filled('Create Group'));
    expect(
      find.text('Use a shorter name (emoji count as 2 or more)'),
      findsOneWidget,
    );
    expect(_ctx(tester).read<GroupStore>().visibleGroups, hasLength(3));

    await tester.enterText(field, 'x' * 100);
    await _tap(tester, _filled('Create Group'));
    expect(find.widgetWithText(AppBar, 'x' * 100), findsOneWidget);
  });

  testWidgets('Create Group saves the picked emoji and color', (tester) async {
    await _openGroups(tester);
    await _tap(tester, find.byTooltip('Create Group'));
    await tester.enterText(find.byType(TextFormField), 'Ski Trip');
    await _tap(tester, find.byTooltip('Emoji 🏔️'));
    await _tap(tester, find.byTooltip('Color 2'));
    // The preview shows the choice before saving.
    expect(
      find.descendant(
        of: find.byKey(const Key('group-style-preview')),
        matching: find.text('🏔️'),
      ),
      findsOneWidget,
    );
    await _tap(tester, _filled('Create Group'));

    final group = _ctx(tester).read<GroupStore>().visibleGroups.last;
    expect(group.emoji, '🏔️');
    expect(group.colorIndex, 1);
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('🏔️')),
      findsOneWidget,
    );
  });

  testWidgets('the owner edits the group and hands it over', (tester) async {
    await _openGroups(tester);
    await _tap(tester, find.text('Interrail Gang'));
    await _tap(tester, find.byTooltip('Group options'));
    expect(find.text('Edit group'), findsOneWidget);
    expect(find.text('Transfer ownership'), findsOneWidget);
    expect(find.text('Delete group'), findsOneWidget);

    await _tap(tester, find.text('Edit group'));
    expect(find.text('Edit Group'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Group name'),
      'Interrail 2027',
    );
    await _tap(tester, find.byTooltip('Emoji 🚆'));
    await _tap(tester, _filled('Save'));
    expect(find.text('Group updated.'), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'Interrail 2027'), findsOneWidget);
    await _scrollTo(
      tester,
      find.text('You renamed the group to “Interrail 2027”'),
    );

    await _tap(tester, find.byTooltip('Group options'));
    await _tap(tester, find.text('Transfer ownership'));
    expect(find.text('Choose the new owner'), findsOneWidget);
    await _tap(
      tester,
      find.descendant(
        of: find.byType(SimpleDialog),
        matching: find.text('Naz Zağlı'),
      ),
    );
    expect(find.text('Make Naz Zağlı the owner?'), findsOneWidget);
    await _tap(tester, _filled('Make owner'));
    expect(
      find.text('Naz Zağlı is now the owner of Interrail 2027.'),
      findsOneWidget,
    );
    expect(
      _ctx(tester).read<GroupStore>().byId('interrail-gang')!.ownerId,
      'naz',
    );

    // Ada is a regular member now: only Leave is left in the menu.
    await _tap(tester, find.byTooltip('Group options'));
    expect(find.text('Edit group'), findsNothing);
    expect(find.text('Delete group'), findsNothing);
    expect(find.text('Leave group'), findsOneWidget);
  });

  testWidgets('deleting needs no trips left and the typed group name', (
    tester,
  ) async {
    await _openGroups(tester);
    await _tap(tester, find.text('Interrail Gang'));
    await _tap(tester, find.byTooltip('Group options'));
    await _tap(tester, find.text('Delete group'));
    expect(find.text('Remove the trips first'), findsOneWidget);
    await _tap(tester, _filled('OK'));

    await _tap(tester, find.byTooltip('Options for Interrail Summer'));
    await _tap(tester, find.text('Remove'));
    await _tap(tester, _filled('Confirm'));
    await _tap(tester, find.byTooltip('Group options'));
    await _tap(tester, find.text('Delete group'));
    expect(find.text('Delete group?'), findsOneWidget);

    final delete = find.widgetWithText(FilledButton, 'Delete');
    expect(tester.widget<FilledButton>(delete).onPressed, isNull);
    await tester.enterText(
      find.byKey(const Key('delete-group-name')),
      'interrail',
    );
    await tester.pump();
    expect(tester.widget<FilledButton>(delete).onPressed, isNull);
    await tester.enterText(
      find.byKey(const Key('delete-group-name')),
      'Interrail Gang',
    );
    await tester.pump();
    await _tap(tester, delete);

    expect(find.text('My Groups'), findsOneWidget);
    expect(find.text('Deleted Interrail Gang.'), findsOneWidget);
    expect(find.text('Interrail Gang'), findsNothing);
    expect(_ctx(tester).read<GroupStore>().byId('interrail-gang'), isNull);
  });

  testWidgets('members who do not own a group only see Leave', (tester) async {
    await _openGroups(tester);
    await _ctx(tester).read<GroupStore>().joinWithCode('TRP-7M2Q');
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Cappadocia Crew'));
    await _tap(tester, find.byTooltip('Group options'));
    expect(find.text('Edit group'), findsNothing);
    expect(find.text('Transfer ownership'), findsNothing);
    expect(find.text('Delete group'), findsNothing);
    expect(find.text('Leave group'), findsOneWidget);
  });

  testWidgets('tapping a member opens their card with trips and balance', (
    tester,
  ) async {
    await _openGroups(tester);
    await _tap(tester, find.text('Interrail Gang'));

    await _scrollTo(tester, find.byKey(const ValueKey('member-ata')));
    await _tap(tester, find.byKey(const ValueKey('member-ata')));
    expect(find.text('TRIPS TOGETHER'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('member-trip-interrail-summer')),
      findsOneWidget,
    );
    expect(find.textContaining('You owe Ata'), findsOneWidget);
    expect(find.text('Make owner'), findsOneWidget);
    expect(find.text('Remove from group'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    await _tap(tester, find.byKey(const ValueKey('member-naz')));
    expect(find.textContaining('Settled up'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    await _tap(tester, find.byKey(const ValueKey('member-ada')));
    expect(find.text('YOUR TRIPS IN THIS GROUP'), findsOneWidget);
    expect(find.text('Owner'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
    expect(find.text('Make owner'), findsNothing);
    expect(find.text('Remove from group'), findsNothing);

    // A trip on the card opens its detail.
    await _tap(
      tester,
      find.byKey(const ValueKey('member-trip-interrail-summer')),
    );
    expect(find.text('Interrail Summer'), findsWidgets);
    expect(find.text('YOUR TRIPS IN THIS GROUP'), findsNothing);
  });

  testWidgets('the owner removes and promotes members from their card', (
    tester,
  ) async {
    await _openGroups(tester);
    await _tap(tester, find.text('Interrail Gang'));
    final store = _ctx(tester).read<GroupStore>();

    await _scrollTo(tester, find.byKey(const ValueKey('member-arda')));
    await _tap(tester, find.byKey(const ValueKey('member-arda')));
    await _tap(tester, find.text('Remove from group'));
    expect(find.text('Remove member?'), findsOneWidget);
    await _tap(tester, _filled('Remove'));
    expect(store.byId('interrail-gang')!.memberIds, isNot(contains('arda')));

    await _tap(tester, find.byKey(const ValueKey('member-naz')));
    await _tap(tester, find.text('Make owner'));
    expect(find.text('Make Naz Zağlı the owner?'), findsOneWidget);
    expect(find.text('Choose the new owner'), findsNothing);
    await _tap(tester, _filled('Make owner'));
    expect(store.byId('interrail-gang')!.ownerId, 'naz');

    // Ada is not the owner any more, so the card has no owner actions.
    await _tap(tester, find.byKey(const ValueKey('member-emre')));
    expect(find.text('TRIPS TOGETHER'), findsOneWidget);
    expect(find.text('Make owner'), findsNothing);
    expect(find.text('Remove from group'), findsNothing);
  });

  testWidgets('Group Detail shows the invite code as a QR code', (
    tester,
  ) async {
    await _openGroups(tester);
    await _tap(tester, find.text('Interrail Gang'));
    await _tap(tester, find.widgetWithText(OutlinedButton, 'Show QR code'));
    expect(find.text('Scan to join'), findsOneWidget);
    expect(find.byKey(const Key('invite-qr')), findsOneWidget);
    expect(find.text('TRP-4K9X'), findsWidgets);
  });

  testWidgets('Join Group joins with a scanned QR code', (tester) async {
    final original = scanInviteCode;
    addTearDown(() => scanInviteCode = original);
    String? scanned;
    scanInviteCode = (_) async => scanned;

    await _openGroups(tester);
    await _tap(tester, find.text('Join with invite code'));
    final scan = find.widgetWithText(OutlinedButton, 'Scan QR code');

    // Going back from the camera keeps the screen as it was.
    await _tap(tester, scan);
    expect(find.text('Join Group'), findsWidgets);
    expect(_ctx(tester).read<GroupStore>().visibleGroups, hasLength(3));

    scanned = 'TRP-4K9X';
    await _tap(tester, scan);
    expect(
      find.text('You are already a member of Interrail Gang'),
      findsOneWidget,
    );

    scanned = 'TRP-7M2Q';
    await _tap(tester, scan);
    expect(find.widgetWithText(AppBar, 'Cappadocia Crew'), findsOneWidget);
    expect(find.text('You joined Cappadocia Crew.'), findsOneWidget);
  });

  testWidgets('unknown or left group IDs show a safe state', (tester) async {
    await _openGroups(tester);
    final context = _ctx(tester);
    Navigator.pushNamed<void>(context, AppRoute.groupDetail, arguments: 'x');
    await tester.pumpAndSettle();
    expect(find.text('Interrail Gang'), findsNothing);
    Navigator.pop(_ctx(tester));
    await tester.pumpAndSettle();

    final groups = context.read<GroupStore>();
    await groups.transferOwnership('balkan-tour', 'naz');
    await groups.leaveGroup('balkan-tour');
    Navigator.pushNamed<void>(
      context,
      AppRoute.groupDetail,
      arguments: 'balkan-tour',
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('no longer a member of Balkan Tour'),
      findsOneWidget,
    );
    await _tap(tester, _filled('Back to My Groups'));
    expect(find.text('My Groups'), findsOneWidget);
  });

  testWidgets('Settings saves theme, language, notifications and shows about', (
    tester,
  ) async {
    await _openGroups(tester);
    Navigator.pushNamed<void>(_ctx(tester), AppRoute.settings);
    await tester.pumpAndSettle();
    final settings = _ctx(tester).read<SettingsProvider>();
    expect(settings.hasLoaded, isTrue);
    expect(find.text('PREFERENCES'), findsOneWidget);
    expect(find.text('ABOUT'), findsOneWidget);

    await _tap(tester, find.text('Theme'));
    await _tap(tester, find.text('Dark'));
    expect(settings.themeMode, ThemeMode.dark);
    expect(find.text('Dark'), findsOneWidget);

    await _tap(tester, find.text('Language'));
    expect(find.text('Your choice is saved on this device.'), findsOneWidget);
    await _tap(tester, find.text('Türkçe'));
    expect(settings.languageCode, 'tr');
    expect(find.text('Türkçe'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _tap(tester, find.byType(Switch));
    expect(settings.notificationsEnabled, isFalse);

    // The choices are on the device, so they survive an app restart.
    final saved = await tester.runAsync(
      () => SharedPrefsPreferencesService().loadPreferences(),
    );
    expect(saved?.themeMode, ThemeMode.dark);
    expect(saved?.languageCode, 'tr');
    expect(saved?.notificationsEnabled, isFalse);

    await _tap(tester, find.text('Privacy Policy'));
    expect(find.textContaining('Cloud Firestore'), findsOneWidget);
    await _tap(tester, find.text('Close'));
    await _tap(tester, find.text('Support'));
    expect(find.textContaining('Group 39'), findsOneWidget);
    expect(find.textContaining('help with the app'), findsOneWidget);
    await _tap(tester, find.text('Close'));

    await _tap(tester, find.byType(BackButton));
    expect(find.text('My Groups'), findsOneWidget);
    expect(settings.notificationsEnabled, isFalse);
  });

  testWidgets('Settings shows saved values and a SnackBar when saving fails', (
    tester,
  ) async {
    final prefs = FakePreferencesService(
      const UserPreferences(
        themeMode: ThemeMode.dark,
        languageCode: 'tr',
        notificationsEnabled: true,
        defaultCurrencyCode: 'EUR',
      ),
    );
    await _openGroups(tester, preferencesService: prefs);
    Navigator.pushNamed<void>(_ctx(tester), AppRoute.settings);
    await tester.pumpAndSettle();
    expect(find.text('Dark'), findsOneWidget);
    expect(find.text('Türkçe'), findsOneWidget);

    prefs.saveError = StateError('disk full');
    await _tap(tester, find.byType(Switch));
    expect(find.text('Could not save the setting.'), findsOneWidget);
    expect(
      tester.widget<Switch>(find.byType(Switch)).value,
      isTrue,
      reason: 'the old value comes back after a failed save',
    );
  });

  for (final size in [const Size(320, 568), const Size(430, 932)]) {
    testWidgets(
      'group screens fit ${size.width.toInt()} × ${size.height.toInt()}',
      (tester) async {
        await _openGroups(tester, size: size);
        const keyboard = 270.0;

        await _tap(tester, find.text('Join with invite code'));
        await tester.showKeyboard(find.byType(TextFormField));
        tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
        await tester.pumpAndSettle();
        final join = _filled('Join Group');
        await tester.ensureVisible(join);
        await tester.pumpAndSettle();
        expect(
          tester.getBottomLeft(join).dy,
          lessThanOrEqualTo(size.height - keyboard),
        );
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        await _tap(tester, find.byType(BackButton));

        await _tap(tester, find.text('Interrail Gang'));
        await tester.scrollUntilVisible(
          find.text('TRIPS'),
          120,
          scrollable: find
              .descendant(
                of: find.byType(ListView).last,
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await _tap(tester, find.byType(BackButton));

        Navigator.pushNamed<void>(_ctx(tester), AppRoute.settings);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Support'));
        expect(tester.takeException(), isNull);
      },
    );
  }
}
