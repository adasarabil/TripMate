import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/features/notifications/notification_feed.dart';
import 'package:tripmate/models/group_activity.dart';
import 'package:tripmate/models/models.dart';
import 'package:tripmate/services/notification_service.dart';

void main() {
  final now = DateTime.utc(2027, 7, 10, 12);
  final group = Group(
    id: 'g1',
    name: 'Interrail Gang',
    inviteCode: 'TRP-AAAA',
    ownerId: 'ada',
    memberIds: const ['ada', 'naz'],
  );
  final trip = Trip(
    id: 't1',
    title: 'Interrail Summer',
    groupId: 'g1',
    start: DateTime(2027, 7, 12),
    end: DateTime(2027, 7, 19),
    currencyCode: 'EUR',
    stops: const [],
  );

  Expense expense(String id, String payer, DateTime? at) => Expense(
    id: id,
    tripId: 't1',
    description: 'Dinner',
    amountMinor: 12000,
    paidByUserId: payer,
    sharesMinorById: const {'ada': 6000, 'naz': 6000},
    splitType: SplitType.equal,
    createdAt: at,
  );

  ({List<AppNotification> recent, List<AppNotification> upcoming}) build({
    List<GroupActivity> activity = const [],
    List<Expense> expenses = const [],
    List<TripReminder> reminders = const [],
  }) => buildNotifications(
    userId: 'ada',
    groups: [group],
    activityOf: (_) => activity,
    trips: [trip],
    expensesOf: (_) => expenses,
    reminders: reminders,
    nameOf: (uid) => uid == 'naz' ? 'Naz' : uid,
    now: now,
  );

  test('lists what other people did, newest first, and skips my own', () {
    final feed = build(
      activity: [
        GroupActivity(
          id: 'a1',
          groupId: 'g1',
          type: GroupActivityType.joined,
          actorId: 'naz',
          createdAt: now.subtract(const Duration(days: 2)),
        ),
        GroupActivity(
          id: 'a2',
          groupId: 'g1',
          type: GroupActivityType.renamed,
          actorId: 'ada',
          createdAt: now.subtract(const Duration(hours: 1)),
        ),
      ],
      expenses: [
        expense('e1', 'naz', now.subtract(const Duration(hours: 3))),
        expense('e2', 'ada', now.subtract(const Duration(hours: 2))),
        expense('e3', 'naz', null),
        expense('e4', 'naz', now.subtract(const Duration(days: 60))),
      ],
    );

    expect(feed.recent.map((n) => n.id), ['expense-e1', 'group-a1']);
    expect(feed.recent.first.title, 'Naz added Dinner · €120.00');
    expect(feed.recent.first.tripId, 't1');
    expect(feed.recent.last.title, 'Naz joined the group');
    expect(feed.recent.last.groupId, 'g1');
  });

  test('only reminders in the coming week are upcoming', () {
    final feed = build(
      reminders: [
        TripReminder(
          id: 1,
          at: now.add(const Duration(days: 1)),
          title: 'Interrail Summer starts tomorrow',
          body: 'Rome',
        ),
        TripReminder(
          id: 2,
          at: now.add(const Duration(days: 20)),
          title: 'Later',
          body: '',
        ),
        TripReminder(
          id: 3,
          at: now.subtract(const Duration(days: 1)),
          title: 'Past',
          body: '',
        ),
      ],
    );
    expect(feed.upcoming.map((n) => n.title), [
      'Interrail Summer starts tomorrow',
    ]);
  });

  test('unread counts what came after the last visit', () {
    final feed = build(
      expenses: [
        expense('e1', 'naz', now.subtract(const Duration(hours: 3))),
        expense('e2', 'naz', now.subtract(const Duration(hours: 1))),
      ],
    );
    expect(unreadCount(feed.recent, null), 2);
    expect(unreadCount(feed.recent, now.subtract(const Duration(hours: 2))), 1);
    expect(unreadCount(feed.recent, now), 0);
  });
}
