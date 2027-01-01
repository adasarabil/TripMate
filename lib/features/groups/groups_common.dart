import 'package:material_ui/material_ui.dart';

import '../../models/models.dart';
import '../../ui/app_feedback.dart';
import '../../ui/app_theme.dart';

/// Colors a group can pick for its avatar, indexed by `Group.colorIndex`.
const groupColors = <Color>[
  Color(0xFF4C7BD9), // blue
  Color(0xFF2A9D8F), // teal
  Color(0xFF55A630), // green
  Color(0xFFE09F1F), // amber
  Color(0xFFE76F51), // orange
  Color(0xFFD64550), // red
  Color(0xFFC2549D), // pink
  Color(0xFF7B61C9), // purple
];

/// Emoji offered when creating or editing a group.
const groupEmojis = ['✈️', '🚆', '🏔️', '🏖️', '🏛️', '🍝', '🎒', '🌍'];

/// Rounded square showing a group's emoji, or the first letter of its name,
/// on the group's color. Without a color it uses the neutral surface.
class GroupAvatar extends StatelessWidget {
  const GroupAvatar({
    super.key,
    required this.name,
    this.emoji,
    this.colorIndex,
    this.size = 44,
  });

  GroupAvatar.of(Group group, {Key? key, double size = 44})
    : this(
        key: key,
        name: group.name,
        emoji: group.emoji,
        colorIndex: group.colorIndex,
        size: size,
      );

  final String name;
  final String? emoji;
  final int? colorIndex;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = colorIndex == null ? null : groupColors[colorIndex!];
    final letter = name.trim().isEmpty ? '?' : name.trim().characters.first;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color:
            color?.withValues(alpha: 0.18) ??
            theme.colorScheme.primaryContainer,
        border: color == null ? null : Border.all(color: color),
        borderRadius: BorderRadius.circular(size * 0.18),
      ),
      child: emoji != null
          ? Text(emoji!, style: TextStyle(fontSize: size * 0.5))
          : Text(
              letter.toUpperCase(),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                fontSize: size * 0.4,
                color: color ?? theme.colorScheme.onPrimaryContainer,
              ),
            ),
    );
  }
}

/// Emoji and color choices for a group. Tapping the selected emoji again
/// clears it, so the avatar shows the initial.
class GroupStylePicker extends StatelessWidget {
  const GroupStylePicker({
    super.key,
    required this.emoji,
    required this.colorIndex,
    required this.onEmojiChanged,
    required this.onColorChanged,
    this.enabled = true,
  });

  final String? emoji;
  final int? colorIndex;
  final ValueChanged<String?> onEmojiChanged;
  final ValueChanged<int?> onColorChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Emoji', style: label),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final option in groupEmojis)
              _ChoiceDot(
                tooltip: 'Emoji $option',
                selected: option == emoji,
                onTap: enabled
                    ? () => onEmojiChanged(option == emoji ? null : option)
                    : null,
                child: Text(option, style: const TextStyle(fontSize: 20)),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Text('Color', style: label),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (var i = 0; i < groupColors.length; i++)
              _ChoiceDot(
                tooltip: 'Color ${i + 1}',
                selected: i == colorIndex,
                onTap: enabled
                    ? () => onColorChanged(i == colorIndex ? null : i)
                    : null,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: groupColors[i],
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _ChoiceDot extends StatelessWidget {
  const _ChoiceDot({
    required this.tooltip,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final String tooltip;
  final bool selected;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? colors.primary : Colors.transparent,
                width: 2,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Text for a failed group action: the service message when there is one,
/// otherwise [fallback].
String groupErrorMessage(Object error, String fallback) =>
    appErrorMessage(error, fallback: fallback);

String memberLabel(int count) => '$count ${count == 1 ? 'member' : 'members'}';

String tripLabel(int count) => '$count ${count == 1 ? 'trip' : 'trips'}';

/// Shows a Cancel/Confirm dialog and returns whether the user confirmed.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return confirmed == true && context.mounted;
}

/// Leave confirmation shared by My Groups and Group Detail. The owner
/// cannot leave, so they are told how to hand the group over instead.
Future<bool> confirmLeaveGroup(
  BuildContext context,
  Group group, {
  required bool isOwner,
}) async {
  if (isOwner) {
    final alone = group.memberIds
        .where((id) => id != group.ownerId)
        .every(group.hiddenByUserIds.contains);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('You own this group'),
        content: Text(
          alone
              ? 'You are the only member of “${group.name}”. Delete the '
                    'group from its options instead of leaving it.'
              : 'Make another member the owner of “${group.name}” before '
                    'leaving, so someone can still manage it. Tap a member '
                    'and choose Make owner.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return false;
  }
  if (!context.mounted) return false;
  return confirmAction(
    context,
    title: 'Leave group?',
    message:
        'Leave “${group.name}”? It disappears from My Groups. Its trips '
        'and expenses stay, and you can join again with code '
        '${group.inviteCode}.',
    confirmLabel: 'Leave',
  );
}
