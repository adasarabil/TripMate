import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/step22_routes.dart';
import '../../data/auth_provider.dart';
import '../../data/group_store.dart';
import '../../data/trip_store.dart';
import '../../data/user_store.dart';
import '../../models/models.dart';
import '../../ui/app_feedback.dart';
import '../../ui/app_theme.dart';
import '../../ui/async_state_view.dart';
import '../trips/trip_format.dart';
import 'group_activity_view.dart';
import 'groups_common.dart';
import 'invite_qr.dart';
import 'member_profile_sheet.dart';
import 'my_groups_screen.dart' show CreateGroupSheet;

/// 19 · Group Detail & Invite.
class GroupDetailScreen extends StatefulWidget {
  const GroupDetailScreen({super.key, required this.groupId});

  final String groupId;

  @override
  State<GroupDetailScreen> createState() => _GroupDetailScreenState();
}

class _GroupDetailScreenState extends State<GroupDetailScreen> {
  final _username = TextEditingController();
  final Set<String> _requestedMemberIds = {};
  String? _inviteError;
  var _busy = false;
  var _inviting = false;
  late final GroupStore _groupStore;

  @override
  void initState() {
    super.initState();
    _groupStore = context.read<GroupStore>()..watchActivity(widget.groupId);
  }

  @override
  void dispose() {
    _groupStore.stopWatchingActivity(widget.groupId);
    _username.dispose();
    super.dispose();
  }

  void _ensureMembersLoaded(List<String> memberIds) {
    final userStore = context.read<UserStore>();
    final missing = <String>[
      for (final id in memberIds)
        if (id.isNotEmpty &&
            userStore.byId(id) == null &&
            _requestedMemberIds.add(id))
          id,
    ];
    if (missing.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<UserStore>().ensureLoaded(missing);
    });
  }

  Future<void> _guard(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    try {
      await action();
    } finally {
      _busy = false;
    }
  }

  Future<void> _copy(Group group) async {
    await Clipboard.setData(ClipboardData(text: group.inviteCode));
    if (mounted) {
      showAppSnackBar(context, 'Invite code ${group.inviteCode} copied.');
    }
  }

  String _shareText(Group group) =>
      'Join “${group.name}” on TripMate with invite code ${group.inviteCode}.';

  Future<void> _share(Group group) => _guard(() async {
    final box = context.findRenderObject() as RenderBox?;
    var nativeShared = false;
    try {
      final result = await SharePlus.instance.share(
        ShareParams(
          text: _shareText(group),
          subject: 'TripMate invite',
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
      nativeShared = result.status != ShareResultStatus.unavailable;
    } catch (_) {
      nativeShared = false;
    }
    // No native share sheet (e.g. tests or an unsupported platform).
    if (!nativeShared && mounted) {
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (sheetContext) => _InAppShareSheet(
          text: _shareText(group),
          onCopy: () async {
            Navigator.pop(sheetContext);
            await _copy(group);
          },
        ),
      );
    }
  });

  Future<void> _showQr(Group group) => _guard(
    () => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => InviteQrSheet(group: group),
    ),
  );

  Future<void> _invite(Group group) => _guard(() async {
    final store = context.read<GroupStore>();
    final username = GroupStore.normalizeUsername(_username.text);
    final messenger = ScaffoldMessenger.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    setState(() => _inviting = true);
    final InviteResult result;
    try {
      result = await store.inviteByUsername(group.id, _username.text);
    } catch (error) {
      if (mounted) {
        setState(() => _inviting = false);
      }
      showAppSnackBarOn(
        messenger,
        groupErrorMessage(error, 'Could not add the member.'),
        isError: true,
        colorScheme: colorScheme,
      );
      return;
    }
    if (!mounted) return;
    setState(() {
      _inviting = false;
      _inviteError = switch (result) {
        InviteResult.added => null,
        InviteResult.empty => 'Enter a username',
        InviteResult.unknownUser => 'No user found with @$username',
        InviteResult.alreadyMember => '@$username is already a member',
        InviteResult.unknownGroup => 'This group is no longer available',
      };
    });
    if (result == InviteResult.added) {
      _username.clear();
      FocusScope.of(context).unfocus();
      showAppSnackBarOn(
        messenger,
        '@$username was added to ${group.name}.',
        colorScheme: colorScheme,
      );
    }
  });

  Future<void> _removeMember(
    Group group,
    String memberId,
    String displayName,
  ) => _guard(() async {
    final confirmed = await confirmAction(
      context,
      title: 'Remove member?',
      message:
          'Remove $displayName from ${group.name}? Past expenses '
          'keep their name.',
      confirmLabel: 'Remove',
    );
    if (!confirmed || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    try {
      final removed = await context.read<GroupStore>().removeMember(
        group.id,
        memberId,
      );
      if (removed) {
        showAppSnackBarOn(
          messenger,
          'Removed $displayName from ${group.name}.',
          colorScheme: colorScheme,
        );
      }
    } catch (error) {
      showAppSnackBarOn(
        messenger,
        groupErrorMessage(error, 'Could not remove the member.'),
        isError: true,
        colorScheme: colorScheme,
      );
    }
  });

  Future<void> _removeTrip(Trip trip) => _guard(() async {
    final confirmed = await confirmAction(
      context,
      title: 'Remove trip?',
      message: 'Remove “${trip.title}”? It is also removed from My Trips.',
    );
    if (!confirmed || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    try {
      final removed = await context.read<TripStore>().removeTrip(trip.id);
      if (removed) {
        showAppSnackBarOn(
          messenger,
          'Removed “${trip.title}”.',
          colorScheme: colorScheme,
        );
      }
    } catch (error) {
      showAppSnackBarOn(
        messenger,
        groupErrorMessage(error, 'Could not remove the trip.'),
        isError: true,
        colorScheme: colorScheme,
      );
    }
  });

  Future<void> _leave(Group group) => _guard(() async {
    if (!await confirmLeaveGroup(context, group) || !mounted) return;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    try {
      await context.read<GroupStore>().leaveGroup(group.id);
    } catch (error) {
      showAppSnackBarOn(
        messenger,
        groupErrorMessage(error, 'Could not leave the group.'),
        isError: true,
        colorScheme: colorScheme,
      );
      return;
    }
    showAppSnackBarOn(
      messenger,
      'You left ${group.name}.',
      colorScheme: colorScheme,
    );
    if (navigator.mounted) navigator.pop();
  });

  Future<void> _edit(Group group) => _guard(() async {
    await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => CreateGroupSheet(group: group),
    );
  });

  Future<String?> _pickNewOwner(
    Group group,
    String Function(String id) nameOf,
  ) async {
    final candidates = [
      for (final id in group.memberIds)
        if (id != group.ownerId && group.isVisibleTo(id)) id,
    ];

    if (candidates.isEmpty) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('No one to transfer to'),
          content: const Text(
            'Invite someone first. Only current members can become the owner.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return null;
    }

    return showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Choose the new owner'),
        children: [
          for (final id in candidates)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Text(nameOf(id)),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _openMember(Group group, String memberId) async {
    if (_busy) return;
    final action = await showModalBottomSheet<MemberAction>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => MemberProfileSheet(groupId: group.id, userId: memberId),
    );
    if (action == null || !mounted) return;
    final current = context.read<GroupStore>().byId(group.id);
    if (current == null) return;
    final users = context.read<UserStore>();
    final name =
        users.byId(memberId)?.displayName ?? users.firstNameOf(memberId);
    switch (action) {
      case MemberAction.makeOwner:
        await _transferOwnership(current, to: memberId);
      case MemberAction.remove:
        await _removeMember(current, memberId, name);
    }
  }

  Future<void> _transferOwnership(Group group, {String? to}) =>
      _guard(() async {
        final users = context.read<UserStore>();
        String nameOf(String id) =>
            users.byId(id)?.displayName ?? users.firstNameOf(id);
        final newOwnerId = to ?? await _pickNewOwner(group, nameOf);
        if (newOwnerId == null || !mounted) return;
        final name = nameOf(newOwnerId);
        final confirmed = await confirmAction(
          context,
          title: 'Make $name the owner?',
          message:
              'You stay a member, but only $name will be able to edit, delete '
              'or remove members from ${group.name}.',
          confirmLabel: 'Make owner',
        );
        if (!confirmed || !mounted) return;

        final messenger = ScaffoldMessenger.of(context);
        final colorScheme = Theme.of(context).colorScheme;
        try {
          final moved = await context.read<GroupStore>().transferOwnership(
            group.id,
            newOwnerId,
          );
          if (moved) {
            showAppSnackBarOn(
              messenger,
              '$name is now the owner of ${group.name}.',
              colorScheme: colorScheme,
            );
          }
        } catch (error) {
          showAppSnackBarOn(
            messenger,
            groupErrorMessage(error, 'Could not change the owner.'),
            isError: true,
            colorScheme: colorScheme,
          );
        }
      });

  Future<void> _delete(Group group, int tripCount) => _guard(() async {
    if (tripCount > 0) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Remove the trips first'),
          content: Text(
            '${group.name} still has ${tripLabel(tripCount)}. Remove '
            '${tripCount == 1 ? 'it' : 'them'} from the list below before '
            'deleting the group.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _DeleteGroupDialog(groupName: group.name),
    );
    if (confirmed != true || !mounted) return;

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    try {
      final deleted = await context.read<GroupStore>().deleteGroup(group.id);
      if (!deleted) return;
    } catch (error) {
      showAppSnackBarOn(
        messenger,
        groupErrorMessage(error, 'Could not delete the group.'),
        isError: true,
        colorScheme: colorScheme,
      );
      return;
    }
    showAppSnackBarOn(
      messenger,
      'Deleted ${group.name}.',
      colorScheme: colorScheme,
    );
    if (navigator.mounted) navigator.pop();
  });

  @override
  Widget build(BuildContext context) {
    final store = context.watch<GroupStore>();
    final group = store.byId(widget.groupId);
    if (group == null && (store.isLoading || store.errorMessage != null)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Group')),
        body: AsyncStateView(
          isLoading: store.isLoading,
          errorMessage: store.errorMessage,
          isEmpty: true,
          emptyMessage: 'This group is no longer available.',
          onRetry: store.retry,
          builder: (_) => const SizedBox.shrink(),
        ),
      );
    }
    if (group == null || !store.isVisible(group.id)) {
      return _UnavailableGroup(name: group?.name);
    }
    _ensureMembersLoaded(group.memberIds);

    final theme = Theme.of(context);
    final userId = context.select((AuthProvider auth) => auth.currentUid);
    final isOwner = userId != null && group.ownerId == userId;
    final tripStore = context.watch<TripStore>();
    final trips = tripStore.trips
        .where((trip) => trip.groupId == group.id)
        .toList();
    final section = theme.textTheme.labelMedium?.copyWith(
      fontWeight: FontWeight.w700,
    );
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            GroupAvatar.of(group, size: 32),
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: Text(
                group.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Group options',
            icon: const Icon(Icons.more_vert),
            onSelected: (value) => switch (value) {
              'edit' => _edit(group),
              'owner' => _transferOwnership(group),
              'delete' => _delete(group, trips.length),
              _ => _leave(group),
            },
            itemBuilder: (_) => [
              if (isOwner) ...const [
                PopupMenuItem(value: 'edit', child: Text('Edit group')),
                PopupMenuItem(
                  value: 'owner',
                  child: Text('Transfer ownership'),
                ),
                PopupMenuItem(value: 'delete', child: Text('Delete group')),
              ],
              const PopupMenuItem(value: 'leave', child: Text('Leave group')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.lg,
            AppSpacing.page,
            AppSpacing.xxl,
          ),
          children: [
            Text('Invite code', style: section),
            const SizedBox(height: AppSpacing.sm),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SelectableText(
                      group.inviteCode,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _copy(group),
                            icon: const Icon(Icons.copy, size: 16),
                            label: const Text('Copy'),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () => _share(group),
                            icon: const Icon(Icons.share, size: 16),
                            label: const Text('Share'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    OutlinedButton.icon(
                      onPressed: () => _showQr(group),
                      icon: const Icon(Icons.qr_code_2, size: 18),
                      label: const Text('Show QR code'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('Invite by username', style: section),
            const SizedBox(height: AppSpacing.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _username,
                    enabled: !_inviting,
                    autocorrect: false,
                    textInputAction: TextInputAction.send,
                    decoration: InputDecoration(
                      labelText: 'Username',
                      hintText: '@username',
                      errorText: _inviteError,
                    ),
                    onChanged: (_) {
                      if (_inviteError != null) {
                        setState(() => _inviteError = null);
                      }
                    },
                    onSubmitted: (_) => _invite(group),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                FilledButton(
                  onPressed: _inviting ? null : () => _invite(group),
                  child: _inviting
                      ? SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: theme.colorScheme.onPrimary,
                          ),
                        )
                      : const Text('Invite'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xl),
            Text('MEMBERS (${group.memberIds.length})', style: section),
            const SizedBox(height: AppSpacing.sm),
            for (final id in group.memberIds)
              _MemberRow(
                key: ValueKey('member-$id'),
                userId: id,
                isOwner: id == group.ownerId,
                isYou: id == userId,
                onTap: () => _openMember(group, id),
                onRemove: isOwner && id != group.ownerId
                    ? (displayName) => _removeMember(group, id, displayName)
                    : null,
              ),
            const SizedBox(height: AppSpacing.xl),
            Text('TRIPS', style: section),
            const SizedBox(height: AppSpacing.sm),
            AsyncStateView(
              isLoading: tripStore.isLoading,
              errorMessage: tripStore.errorMessage,
              isEmpty: trips.isEmpty,
              emptyMessage: 'No trips for this group yet.',
              onRetry: tripStore.retryTrips,
              builder: (_) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final trip in trips)
                    Padding(
                      key: ValueKey('trip-${trip.id}'),
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: Card(
                        clipBehavior: Clip.antiAlias,
                        child: Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: () => Navigator.pushNamed<void>(
                                  context,
                                  AppRoute.tripDetail,
                                  arguments: trip.id,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(AppSpacing.md),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        trip.title,
                                        style: theme.textTheme.titleSmall,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        TripFormat.dateRange(
                                          trip.start,
                                          trip.end,
                                        ),
                                        style: muted,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Remove ${trip.title}',
                              onPressed: () => _removeTrip(trip),
                              icon: const Icon(Icons.close, size: 16),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            GroupActivitySection(groupId: group.id),
          ],
        ),
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    super.key,
    required this.userId,
    required this.isOwner,
    required this.isYou,
    required this.onRemove,
    this.onTap,
  });

  final String userId;
  final bool isOwner;
  final bool isYou;
  final ValueChanged<String>? onRemove;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final userStore = context.watch<UserStore>();
    final AppUser? user = userStore.byId(userId);
    final name = user?.displayName ?? userStore.firstNameOf(userId);
    final initial = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    final tags = [if (isOwner) 'Owner', if (isYou) 'You'].join(' · ');

    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
              foregroundColor: theme.colorScheme.onSurface,
              child: Text(initial),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tags.isEmpty ? name : '$name · $tags',
                    style: theme.textTheme.bodyMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (user != null && user.username.isNotEmpty)
                    Text(
                      '@${user.username}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            if (onRemove != null)
              IconButton(
                tooltip: 'Remove $name',
                onPressed: () => onRemove!(name),
                icon: const Icon(Icons.close, size: 16),
              ),
          ],
        ),
      ),
    );
  }
}

/// Asks the owner to type the group name before deleting it.
class _DeleteGroupDialog extends StatefulWidget {
  const _DeleteGroupDialog({required this.groupName});

  final String groupName;

  @override
  State<_DeleteGroupDialog> createState() => _DeleteGroupDialogState();
}

class _DeleteGroupDialogState extends State<_DeleteGroupDialog> {
  final _typed = TextEditingController();

  bool get _matches => _typed.text.trim() == widget.groupName.trim();

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Delete group?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'This deletes “${widget.groupName}”, its invite code and its '
            'activity for every member. It cannot be undone.',
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const Key('delete-group-name'),
            controller: _typed,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Type the group name',
              hintText: widget.groupName,
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          onPressed: _matches ? () => Navigator.pop(context, true) : null,
          child: const Text('Delete'),
        ),
      ],
    );
  }
}

class _InAppShareSheet extends StatelessWidget {
  const _InAppShareSheet({required this.text, required this.onCopy});

  final String text;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.page,
          0,
          AppSpacing.page,
          AppSpacing.page,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Share invite', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.sm),
            Text(text, style: theme.textTheme.bodyMedium),
            const SizedBox(height: AppSpacing.lg),
            FilledButton.icon(
              onPressed: onCopy,
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Copy invite code'),
            ),
          ],
        ),
      ),
    );
  }
}

class _UnavailableGroup extends StatelessWidget {
  const _UnavailableGroup({this.name});

  final String? name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(name ?? 'Group')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.page),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                name == null
                    ? 'This group is no longer available.'
                    : 'You are no longer a member of $name. Join again with '
                          'its invite code to see it.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.lg),
              FilledButton(
                onPressed: () => Navigator.maybePop(context),
                child: const Text('Back to My Groups'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
