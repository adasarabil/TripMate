import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/step22_routes.dart';
import '../../app/trip_notifications.dart' show buildTripReminders;
import '../../data/auth_provider.dart';
import '../../data/expense_store.dart' show ExpenseStore;
import '../../data/group_store.dart';
import '../../data/trip_store.dart';
import '../../data/user_store.dart';
import '../../ui/app_theme.dart';
import '../groups/group_activity_view.dart' show relativeTime;
import 'notification_feed.dart';
import 'notification_seen_store.dart';

/// Reads the stores and builds the current notification list.
({List<AppNotification> recent, List<AppNotification> upcoming})
watchNotifications(BuildContext context) {
  final userId = context.select((AuthProvider auth) => auth.currentUid ?? '');
  final groups = context.watch<GroupStore>();
  final trips = context.watch<TripStore>();
  final expenses = context.watch<ExpenseStore>();
  final users = context.watch<UserStore>();
  final now = DateTime.now();
  return buildNotifications(
    userId: userId,
    groups: groups.visibleGroups,
    activityOf: groups.activityOf,
    trips: trips.trips,
    expensesOf: expenses.expensesFor,
    reminders: buildTripReminders(
      trips.trips,
      legsOf: trips.legsOf,
      transportLoaded: (id) =>
          !trips.isTransportLoading(id) && trips.transportError(id) == null,
      now: now,
    ),
    nameOf: (uid) => users.firstNameOf(uid),
    now: now,
  );
}

/// Starts loading everything the notification list reads: the activity of
/// each group and the expenses of each trip. Call [stop] when done.
class NotificationSources {
  final _watchedGroups = <String>{};

  void sync(BuildContext context) {
    final groups = context.read<GroupStore>();
    final expenses = context.read<ExpenseStore>();
    for (final trip in context.read<TripStore>().trips) {
      expenses.bindTrip(trip.id);
    }
    final ids = {for (final group in groups.visibleGroups) group.id};
    for (final id in ids.difference(_watchedGroups)) {
      groups.watchActivity(id);
    }
    for (final id in _watchedGroups.difference(ids)) {
      groups.stopWatchingActivity(id);
    }
    _watchedGroups
      ..clear()
      ..addAll(ids);
  }

  void stop(GroupStore groups) {
    for (final id in _watchedGroups) {
      groups.stopWatchingActivity(id);
    }
    _watchedGroups.clear();
  }
}

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  /// Read when the screen opened, so rows stay "new" while it is open.
  final DateTime? _seenBefore = NotificationSeenStore.instance.lastSeen;

  void _open(AppNotification item) {
    final tripId = item.tripId;
    final groupId = item.groupId;
    if (tripId != null) {
      Navigator.pushNamed<void>(
        context,
        AppRoute.tripDetail,
        arguments: tripId,
      );
    } else if (groupId != null) {
      Navigator.pushNamed<void>(
        context,
        AppRoute.groupDetail,
        arguments: groupId,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final feed = watchNotifications(context);
    final seen = _seenBefore;
    final fresh = [
      for (final item in feed.recent)
        if (seen == null || item.time.isAfter(seen)) item,
    ];
    final earlier = [
      for (final item in feed.recent)
        if (seen != null && !item.time.isAfter(seen)) item,
    ];
    final isEmpty = feed.recent.isEmpty && feed.upcoming.isEmpty;

    Widget section(String label, List<AppNotification> items, bool unread) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(
                top: AppSpacing.lg,
                bottom: AppSpacing.sm,
              ),
              child: Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final (index, item) in items.indexed) ...[
                    if (index > 0) const Divider(height: 1, indent: 64),
                    _NotificationTile(
                      item: item,
                      unread: unread,
                      onTap: item.tripId == null && item.groupId == null
                          ? null
                          : () => _open(item),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.notifications_none,
                      size: 48,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      "You're all caught up",
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'New expenses, group changes and upcoming trips '
                      'show up here.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.page,
                0,
                AppSpacing.page,
                AppSpacing.xxl,
              ),
              children: [
                if (feed.upcoming.isNotEmpty)
                  section('COMING UP', feed.upcoming, false),
                if (fresh.isNotEmpty) section('NEW', fresh, true),
                if (earlier.isNotEmpty) section('EARLIER', earlier, false),
              ],
            ),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({
    required this.item,
    required this.unread,
    required this.onTap,
  });

  final AppNotification item;
  final bool unread;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (background, foreground) = switch (item.kind) {
      NotificationKind.expense => (
        colors.tertiaryContainer,
        colors.onTertiaryContainer,
      ),
      NotificationKind.group => (
        colors.secondaryContainer,
        colors.onSecondaryContainer,
      ),
      NotificationKind.reminder => (colors.primary, colors.onPrimary),
    };
    final subtitle = item.subtitle;
    final when = item.kind == NotificationKind.reminder
        ? MaterialLocalizations.of(context).formatShortMonthDay(item.time)
        : relativeTime(item.time);
    return ListTile(
      onTap: onTap,
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(item.icon, size: 20, color: foreground),
      ),
      title: Text(
        item.title,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: unread ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            when,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          if (unread)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: colors.primary,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
