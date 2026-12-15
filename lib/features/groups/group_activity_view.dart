import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/auth_provider.dart';
import '../../data/group_store.dart';
import '../../data/user_store.dart';
import '../../models/group_activity.dart';
import '../../ui/app_theme.dart';
import '../../ui/async_state_view.dart';
import '../trips/trip_format.dart';

/// One sentence for a feed entry, e.g. "Naz joined the group" or
/// "You added Elif". [nameOf] turns a user ID into a display name.
String describeGroupActivity(
  GroupActivity entry, {
  required String Function(String uid) nameOf,
  String? currentUserId,
}) {
  String name(String? uid, {required bool start}) {
    if (uid == null || uid.isEmpty) return start ? 'Someone' : 'someone';
    if (uid == currentUserId) return start ? 'You' : 'you';
    return nameOf(uid);
  }

  final actor = name(entry.actorId, start: true);
  final target = name(entry.targetUserId, start: false);
  return switch (entry.type) {
    GroupActivityType.created => '$actor created the group',
    GroupActivityType.joined => '$actor joined the group',
    GroupActivityType.left => '$actor left the group',
    GroupActivityType.memberAdded => '$actor added $target',
    GroupActivityType.memberRemoved => '$actor removed $target',
    GroupActivityType.renamed =>
      entry.detail == null
          ? '$actor renamed the group'
          : '$actor renamed the group to “${entry.detail}”',
    GroupActivityType.ownerChanged => '$actor made $target the owner',
  };
}

IconData groupActivityIcon(GroupActivityType type) => switch (type) {
  GroupActivityType.created => Icons.flag_outlined,
  GroupActivityType.joined => Icons.login,
  GroupActivityType.left => Icons.logout,
  GroupActivityType.memberAdded => Icons.person_add_alt_1_outlined,
  GroupActivityType.memberRemoved => Icons.person_remove_outlined,
  GroupActivityType.renamed => Icons.edit_outlined,
  GroupActivityType.ownerChanged => Icons.workspace_premium_outlined,
};

/// "just now", "5 min ago", "3 h ago", "2 d ago", then "14 Jul" (with the
/// year when it differs from [now]'s).
String relativeTime(DateTime time, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final local = time.toLocal();
  final elapsed = current.difference(local);
  if (elapsed.inMinutes < 1) return 'just now';
  if (elapsed.inHours < 1) return '${elapsed.inMinutes} min ago';
  if (elapsed.inDays < 1) return '${elapsed.inHours} h ago';
  if (elapsed.inDays < 7) return '${elapsed.inDays} d ago';
  final date = TripFormat.shortDate(local);
  return local.year == current.year ? date : '$date ${local.year}';
}

/// The "Activity" part of Group Detail: the newest [previewCount] entries
/// and a button to see the whole feed. The screen showing it must call
/// [GroupStore.watchActivity] for [groupId].
class GroupActivitySection extends StatelessWidget {
  const GroupActivitySection({
    super.key,
    required this.groupId,
    this.previewCount = 5,
  });

  final String groupId;
  final int previewCount;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<GroupStore>();
    final entries = store.activityOf(groupId);
    final section = Theme.of(context).textTheme.labelMedium
        ?.copyWith(fontWeight: FontWeight.w700);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: Text('ACTIVITY', style: section)),
            if (entries.length > previewCount)
              TextButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => GroupActivityScreen(groupId: groupId),
                  ),
                ),
                child: const Text('See all'),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        AsyncStateView(
          isLoading: store.isActivityLoading(groupId) && entries.isEmpty,
          errorMessage: store.activityError(groupId),
          isEmpty: entries.isEmpty,
          emptyMessage: 'No activity yet.',
          onRetry: () => store.retryActivity(groupId),
          builder: (_) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final entry in entries.take(previewCount))
                GroupActivityTile(key: ValueKey(entry.id), entry: entry),
            ],
          ),
        ),
      ],
    );
  }
}

/// The whole activity feed of one group, opened from Group Detail.
class GroupActivityScreen extends StatefulWidget {
  const GroupActivityScreen({super.key, required this.groupId});

  final String groupId;

  @override
  State<GroupActivityScreen> createState() => _GroupActivityScreenState();
}

class _GroupActivityScreenState extends State<GroupActivityScreen> {
  late final GroupStore _store;

  @override
  void initState() {
    super.initState();
    _store = context.read<GroupStore>()..watchActivity(widget.groupId);
  }

  @override
  void dispose() {
    _store.stopWatchingActivity(widget.groupId);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<GroupStore>();
    final entries = store.activityOf(widget.groupId);
    final name = store.byId(widget.groupId)?.name;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          name == null ? 'Activity' : '$name · Activity',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: SafeArea(
        top: false,
        child: AsyncStateView(
          isLoading: store.isActivityLoading(widget.groupId) && entries.isEmpty,
          errorMessage: store.activityError(widget.groupId),
          isEmpty: entries.isEmpty,
          emptyMessage: 'No activity yet.',
          onRetry: () => store.retryActivity(widget.groupId),
          builder: (_) => ListView.builder(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.md,
              AppSpacing.page,
              AppSpacing.xxl,
            ),
            itemCount: entries.length,
            itemBuilder: (_, index) => GroupActivityTile(
              key: ValueKey(entries[index].id),
              entry: entries[index],
            ),
          ),
        ),
      ),
    );
  }
}

/// One row of the feed: icon, sentence and how long ago it happened.
class GroupActivityTile extends StatelessWidget {
  const GroupActivityTile({super.key, required this.entry});

  final GroupActivity entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final users = context.watch<UserStore>();
    final currentUserId = context.select(
      (AuthProvider auth) => auth.currentUid,
    );
    final text = describeGroupActivity(
      entry,
      nameOf: users.firstNameOf,
      currentUserId: currentUserId,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
            foregroundColor: theme.colorScheme.onSurfaceVariant,
            child: Icon(groupActivityIcon(entry.type), size: 16),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
          const SizedBox(width: AppSpacing.sm),
          Text(
            relativeTime(entry.createdAt),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
