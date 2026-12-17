import 'package:material_ui/material_ui.dart';

/// Keeps destructive actions away from the primary tap surface of a card.
class ItemMenu extends StatelessWidget {
  const ItemMenu({
    super.key,
    required this.name,
    required this.onRemove,
    this.onEdit,
    this.leaveGroup = false,
    this.iconColor,
  });

  final String name;
  final VoidCallback onRemove;
  final VoidCallback? onEdit;
  final bool leaveGroup;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final danger = Theme.of(context).colorScheme.error;
    return PopupMenuButton<void>(
      tooltip: 'Options for $name',
      icon: Icon(Icons.more_horiz_rounded, color: iconColor),
      itemBuilder: (_) => [
        if (onEdit != null)
          PopupMenuItem<void>(
            onTap: onEdit,
            child: const Row(
              spacing: 12,
              children: [Icon(Icons.edit_outlined, size: 19), Text('Edit')],
            ),
          ),
        PopupMenuItem<void>(
          onTap: onRemove,
          child: Row(
            spacing: 12,
            children: [
              Icon(
                leaveGroup
                    ? Icons.logout_rounded
                    : Icons.delete_outline_rounded,
                size: 19,
                color: danger,
              ),
              Text(
                leaveGroup ? 'Leave' : 'Remove',
                style: TextStyle(color: danger),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
