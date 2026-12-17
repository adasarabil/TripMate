import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/group_store.dart';
import 'notification_feed.dart';
import 'notification_seen_store.dart';
import 'notifications_screen.dart';

/// Bell button with the number of notifications that arrived since the list
/// was last opened.
class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key});

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  final _sources = NotificationSources();
  late final GroupStore _groups;
  final _seen = NotificationSeenStore.instance;

  @override
  void initState() {
    super.initState();
    _groups = context.read<GroupStore>()..addListener(_scheduleSync);
    _seen
      ..addListener(_onSeenChanged)
      ..load();
    _scheduleSync();
  }

  @override
  void dispose() {
    _groups.removeListener(_scheduleSync);
    _seen.removeListener(_onSeenChanged);
    _sources.stop(_groups);
    super.dispose();
  }

  void _onSeenChanged() {
    if (mounted) setState(() {});
  }

  /// Store changes can arrive during a build, so syncing waits a frame.
  void _scheduleSync() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sources.sync(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final feed = watchNotifications(context);
    final count = unreadCount(feed.recent, _seen.lastSeen);
    return IconButton(
      tooltip: count == 0 ? 'Notifications' : 'Notifications, $count new',
      onPressed: () async {
        await Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => const NotificationsScreen()),
        );
        // Marked once the list is closed, so rows stay "new" while open.
        await _seen.markSeen(DateTime.now());
      },
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text(count > 9 ? '9+' : '$count'),
        child: const Icon(Icons.notifications_none),
      ),
    );
  }
}
