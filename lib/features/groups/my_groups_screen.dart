import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../ui/item_menu.dart';
import '../../app/step22_routes.dart';
import '../../data/group_store.dart';
import '../../data/trip_store.dart';
import '../../models/models.dart';
import '../../ui/app_feedback.dart';
import '../../ui/app_theme.dart';
import '../../ui/pressable_card.dart';
import '../../ui/list_skeleton.dart';
import '../../ui/async_state_view.dart';
import 'groups_common.dart';

/// 18 · My Groups, the Groups root tab.
class MyGroupsScreen extends StatefulWidget {
  const MyGroupsScreen({super.key});

  @override
  State<MyGroupsScreen> createState() => _MyGroupsScreenState();
}

class _MyGroupsScreenState extends State<MyGroupsScreen> {
  var _busy = false;

  Future<void> _guard(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    try {
      await action();
    } finally {
      _busy = false;
    }
  }

  void _openDetail(String groupId) => Navigator.pushNamed<void>(
    context,
    AppRoute.groupDetail,
    arguments: groupId,
  );

  Future<void> _createGroup() => _guard(() async {
    final groupId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const CreateGroupSheet(),
    );
    if (groupId != null && mounted) _openDetail(groupId);
  });

  Future<void> _joinGroup() => _guard(() async {
    final groupId = await Navigator.pushNamed<String>(
      context,
      AppRoute.joinGroup,
    );
    if (groupId != null && mounted) _openDetail(groupId);
  });

  Future<void> _leave(Group group) => _guard(() async {
    if (!await confirmLeaveGroup(context, group) || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    try {
      await context.read<GroupStore>().leaveGroup(group.id);
      showAppSnackBarOn(
        messenger,
        'You left ${group.name}.',
        colorScheme: colorScheme,
      );
    } catch (error) {
      showAppSnackBarOn(
        messenger,
        groupErrorMessage(error, 'Could not leave the group.'),
        isError: true,
        colorScheme: colorScheme,
      );
    }
  });

  @override
  Widget build(BuildContext context) {
    final groupStore = context.watch<GroupStore>();
    final groups = groupStore.visibleGroups;
    final trips = context.watch<TripStore>().trips;

    return Scaffold(
      appBar: AppBar(title: const Text('My Groups')),
      body: ListView(
        key: const PageStorageKey('my-groups-list'),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.page,
          AppSpacing.lg,
          AppSpacing.page,
          88,
        ),
        children: [
          AsyncStateView(
            loadingPlaceholder: const ListSkeleton(),
            isLoading: groupStore.isLoading,
            errorMessage: groupStore.errorMessage,
            isEmpty: groups.isEmpty,
            emptyMessage:
                'You are not in any group yet. Create one or join with an '
                'invite code.',
            onRetry: groupStore.retry,
            builder: (_) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final group in groups)
                  _GroupCard(
                    key: ValueKey(group.id),
                    group: group,
                    tripCount: trips.where((t) => t.groupId == group.id).length,
                    onOpen: () => _openDetail(group.id),
                    onLeave: () => _leave(group),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            onPressed: _joinGroup,
            icon: const Icon(Icons.vpn_key_outlined, size: 18),
            label: const Text('Join with invite code'),
          ),
        ],
      ),
      floatingActionButton: SizedBox.square(
        dimension: 48,
        child: FloatingActionButton(
          tooltip: 'Create Group',
          onPressed: _createGroup,
          child: const Icon(Icons.add),
        ),
      ),
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({
    super.key,
    required this.group,
    required this.tripCount,
    required this.onOpen,
    required this.onLeave,
  });

  final Group group;
  final int tripCount;
  final VoidCallback onOpen;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: PressableCard(
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: onOpen,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Row(
                    children: [
                      GroupAvatar.of(group),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              group.name,
                              style: theme.textTheme.titleSmall,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '${memberLabel(group.memberIds.length)} · '
                              '${tripLabel(tripCount)}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            ItemMenu(name: group.name, onRemove: onLeave, leaveGroup: true),
          ],
        ),
      ),
    );
  }
}

/// Create Group bottom sheet, also used by the owner to edit a [group]'s
/// name, emoji and color. Pops with the group ID when saved.
class CreateGroupSheet extends StatefulWidget {
  const CreateGroupSheet({super.key, this.group});

  /// The group to edit, or null to create a new one.
  final Group? group;

  @override
  State<CreateGroupSheet> createState() => _CreateGroupSheetState();
}

class _CreateGroupSheetState extends State<CreateGroupSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.group?.name);
  late String? _emoji = widget.group?.emoji;
  late int? _colorIndex = widget.group?.colorIndex;
  var _saving = false;

  bool get _editing => widget.group != null;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final store = context.read<GroupStore>();
    try {
      final String id;
      if (_editing) {
        id = widget.group!.id;
        final changed = await store.updateGroupDetails(
          id,
          name: _name.text,
          emoji: _emoji,
          colorIndex: _colorIndex,
        );
        if (changed) {
          showAppSnackBarOn(
            messenger,
            'Group updated.',
            colorScheme: colorScheme,
          );
        }
      } else {
        id = await store.createGroup(
          _name.text,
          emoji: _emoji,
          colorIndex: _colorIndex,
        );
        showAppSnackBarOn(
          messenger,
          'Group created.',
          colorScheme: colorScheme,
        );
      }
      if (mounted) Navigator.pop(context, id);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      showAppSnackBarOn(
        messenger,
        groupErrorMessage(
          error,
          _editing
              ? 'Could not update the group.'
              : 'Could not create the group.',
        ),
        isError: true,
        colorScheme: colorScheme,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final actionLabel = _editing ? 'Save' : 'Create Group';
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.page,
        0,
        AppSpacing.page,
        AppSpacing.page + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _editing ? 'Edit Group' : 'Create Group',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              _editing
                  ? 'Only the owner can change the name and look.'
                  : 'You will be the owner. An invite code is created for you.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _name,
                  builder: (_, value, _) => GroupAvatar(
                    key: const Key('group-style-preview'),
                    name: value.text,
                    emoji: _emoji,
                    colorIndex: _colorIndex,
                    size: 56,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: TextFormField(
                    controller: _name,
                    enabled: !_saving,
                    autofocus: !_editing,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(labelText: 'Group name'),
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? 'Enter a group name'
                        : null,
                    onFieldSubmitted: (_) => _save(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            GroupStylePicker(
              emoji: _emoji,
              colorIndex: _colorIndex,
              enabled: !_saving,
              onEmojiChanged: (value) => setState(() => _emoji = value),
              onColorChanged: (value) => setState(() => _colorIndex = value),
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: theme.colorScheme.onPrimary,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(_editing ? 'Saving...' : 'Creating...'),
                      ],
                    )
                  : Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }
}
