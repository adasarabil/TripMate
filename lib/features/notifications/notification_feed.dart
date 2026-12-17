import 'package:material_ui/material_ui.dart';

import '../../models/group_activity.dart';
import '../../models/models.dart';
import '../../services/notification_service.dart' show TripReminder;
import '../expenses/expenses_common.dart' show ExpenseFormat;
import '../groups/group_activity_view.dart'
    show describeGroupActivity, groupActivityIcon;

enum NotificationKind { group, expense, reminder }

/// One row of the in-app notification list.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.kind,
    required this.icon,
    required this.title,
    required this.time,
    this.subtitle,
    this.tripId,
    this.groupId,
  });

  final String id;
  final NotificationKind kind;
  final IconData icon;
  final String title;
  final String? subtitle;
  final DateTime time;

  /// Where a tap goes: the trip, or else the group.
  final String? tripId;
  final String? groupId;
}

/// Builds the notification list, newest first, from data the app already
/// has. Nothing is stored on a server:
///
/// - group activity by other people in the user's groups;
/// - expenses other people added to the user's trips;
/// - reminders for trips that start or change city in the next week
///   (these are in the future and are returned in [upcoming]).
({List<AppNotification> recent, List<AppNotification> upcoming})
buildNotifications({
  required String userId,
  required List<Group> groups,
  required List<GroupActivity> Function(String groupId) activityOf,
  required List<Trip> trips,
  required List<Expense> Function(String tripId) expensesOf,
  required List<TripReminder> reminders,
  required String Function(String uid) nameOf,
  required DateTime now,
  Duration lookBack = const Duration(days: 30),
}) {
  final since = now.subtract(lookBack);
  final recent = <AppNotification>[];

  for (final group in groups) {
    for (final entry in activityOf(group.id)) {
      if (entry.actorId == userId || entry.createdAt.isBefore(since)) continue;
      recent.add(
        AppNotification(
          id: 'group-${entry.id}',
          kind: NotificationKind.group,
          icon: groupActivityIcon(entry.type),
          title: describeGroupActivity(
            entry,
            nameOf: nameOf,
            currentUserId: userId,
          ),
          subtitle: group.name,
          time: entry.createdAt,
          groupId: group.id,
        ),
      );
    }
  }

  for (final trip in trips) {
    for (final expense in expensesOf(trip.id)) {
      final created = expense.createdAt;
      if (expense.paidByUserId == userId ||
          created == null ||
          created.isBefore(since)) {
        continue;
      }
      recent.add(
        AppNotification(
          id: 'expense-${expense.id}',
          kind: NotificationKind.expense,
          icon: Icons.receipt_long_outlined,
          title:
              '${nameOf(expense.paidByUserId)} added '
              '${expense.description} · '
              '${ExpenseFormat.money(expense.amountMinor, trip.currencyCode)}',
          subtitle: trip.title,
          time: created,
          tripId: trip.id,
        ),
      );
    }
  }

  final weekAhead = now.add(const Duration(days: 7));
  final upcoming = [
    for (final reminder in reminders)
      if (reminder.at.isAfter(now) && reminder.at.isBefore(weekAhead))
        AppNotification(
          id: 'reminder-${reminder.id}',
          kind: NotificationKind.reminder,
          icon: Icons.event_outlined,
          title: reminder.title,
          subtitle: reminder.body,
          time: reminder.at,
        ),
  ]..sort((a, b) => a.time.compareTo(b.time));

  recent.sort((a, b) => b.time.compareTo(a.time));
  return (recent: recent, upcoming: upcoming);
}

/// How many of [recent] arrived after [lastSeen].
int unreadCount(List<AppNotification> recent, DateTime? lastSeen) =>
    lastSeen == null
    ? recent.length
    : recent.where((item) => item.time.isAfter(lastSeen)).length;
