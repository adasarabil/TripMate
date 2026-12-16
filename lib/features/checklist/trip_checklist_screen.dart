import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/step22_routes.dart';
import '../../data/auth_provider.dart';
import '../../data/checklist_store.dart';
import '../../data/trip_store.dart';
import '../../data/user_store.dart';
import '../../services/checklist_service.dart';
import '../../services/service_lookup.dart';
import '../../ui/app_feedback.dart';
import '../../ui/app_theme.dart';
import '../../ui/async_state_view.dart';
import '../expenses/expenses_common.dart';
import '../trips/trip_format.dart';

/// Opens the shared checklist of [tripId].
Widget tripChecklistScreen(String tripId) =>
    TripChecklistScreen(tripId: tripId);

/// Shared packing and to-do list of a trip. Each item is for everyone or
/// for one member, and anyone in the trip can tick it.
class TripChecklistScreen extends StatelessWidget {
  const TripChecklistScreen({super.key, required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (context) => ChecklistStore(
        service: readServiceOr<ChecklistService>(
          context,
          defaultChecklistService(),
        ),
      ),
      child: _ChecklistView(tripId: tripId),
    );
  }
}

enum _Filter { all, mine }

class _ChecklistView extends StatefulWidget {
  const _ChecklistView({required this.tripId});

  final String tripId;

  @override
  State<_ChecklistView> createState() => _ChecklistViewState();
}

class _ChecklistViewState extends State<_ChecklistView> {
  var _filter = _Filter.all;
  final _busyIds = <String>{};

  String get _tripId => widget.tripId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<ChecklistStore>().bindTrip(_tripId);
      final trip = context.read<TripStore>().byId(_tripId);
      if (trip != null) context.read<UserStore>().ensureLoaded(trip.memberIds);
    });
  }

  Future<void> _add() async {
    final trip = context.read<TripStore>().byId(_tripId);
    if (trip == null) return;
    final result = await showDialog<_ItemInput>(
      context: context,
      builder: (_) => _ItemDialog(memberIds: trip.memberIds),
    );
    if (result == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final colors = Theme.of(context).colorScheme;
    try {
      await context.read<ChecklistStore>().addItem(
        tripId: _tripId,
        title: result.title,
        createdBy: context.read<AuthProvider>().currentUid ?? '',
        assigneeId: result.assigneeId,
      );
      showAppSnackBarOn(messenger, 'Item added.', colorScheme: colors);
    } catch (error) {
      showAppSnackBarOn(
        messenger,
        appErrorMessage(error, fallback: 'Could not save the item.'),
        isError: true,
        colorScheme: colors,
      );
    }
  }

  Future<void> _edit(ChecklistItem item) async {
    final trip = context.read<TripStore>().byId(_tripId);
    if (trip == null) return;
    final result = await showDialog<_ItemInput>(
      context: context,
      builder: (_) => _ItemDialog(memberIds: trip.memberIds, initial: item),
    );
    if (result == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final colors = Theme.of(context).colorScheme;
    try {
      await context.read<ChecklistStore>().updateItem(
        item,
        title: result.title,
        assigneeId: result.assigneeId,
      );
      showAppSnackBarOn(messenger, 'Item updated.', colorScheme: colors);
    } catch (error) {
      showAppSnackBarOn(
        messenger,
        appErrorMessage(error, fallback: 'Could not update the item.'),
        isError: true,
        colorScheme: colors,
      );
    }
  }

  Future<void> _remove(ChecklistItem item) async {
    final confirmed = await confirmTripAction(
      context,
      title: 'Remove item?',
      message: 'Remove “${item.title}” from the checklist?',
      confirmLabel: 'Remove',
    );
    if (!confirmed || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final colors = Theme.of(context).colorScheme;
    try {
      await context.read<ChecklistStore>().removeItem(item.id);
      showAppSnackBarOn(messenger, 'Item removed.', colorScheme: colors);
    } catch (error) {
      showAppSnackBarOn(
        messenger,
        appErrorMessage(error, fallback: 'Could not remove the item.'),
        isError: true,
        colorScheme: colors,
      );
    }
  }

  Future<void> _toggle(ChecklistItem item, bool done) async {
    if (_busyIds.contains(item.id)) return;
    setState(() => _busyIds.add(item.id));
    final messenger = ScaffoldMessenger.of(context);
    final colors = Theme.of(context).colorScheme;
    try {
      await context.read<ChecklistStore>().setDone(item, done);
    } catch (error) {
      showAppSnackBarOn(
        messenger,
        appErrorMessage(error, fallback: 'Could not update the item.'),
        isError: true,
        colorScheme: colors,
      );
    } finally {
      if (mounted) setState(() => _busyIds.remove(item.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final trip = context.select((TripStore store) => store.byId(_tripId));
    if (trip == null) {
      return const UnavailableScreen(message: 'This trip could not be found.');
    }
    final userId = context.select(
      (AuthProvider auth) => auth.currentUid ?? '',
    );
    final store = context.watch<ChecklistStore>();
    final items = _filter == _Filter.all
        ? store.items
        : store.itemsFor(userId);

    return Scaffold(
      appBar: AppBar(title: const Text('Checklist')),
      floatingActionButton: FloatingActionButton(
        heroTag: 'checklist-fab',
        tooltip: 'Add item',
        onPressed: _add,
        child: const Icon(Icons.add),
      ),
      body: SafeArea(
        child: AsyncStateView(
          isLoading: store.isLoading,
          errorMessage: store.errorMessage,
          isEmpty: store.items.isEmpty,
          emptyIcon: Icons.checklist,
          emptyTitle: 'Nothing on the list yet',
          emptyMessage:
              'Add what the group should not forget, like passports or '
              'the Interrail pass.',
          emptyActionLabel: 'Add item',
          onEmptyAction: _add,
          onRetry: store.retry,
          builder: (context) => ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.lg,
              AppSpacing.page,
              96,
            ),
            children: [
              _ProgressCard(done: store.doneCount, total: store.items.length),
              const SizedBox(height: AppSpacing.md),
              SegmentedButton<_Filter>(
                showSelectedIcon: false,
                expandedInsets: EdgeInsets.zero,
                segments: const [
                  ButtonSegment(value: _Filter.all, label: Text('All')),
                  ButtonSegment(value: _Filter.mine, label: Text('For me')),
                ],
                selected: {_filter},
                onSelectionChanged: (selection) =>
                    setState(() => _filter = selection.first),
              ),
              const SizedBox(height: AppSpacing.sm),
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                  child: Text(
                    'Nothing assigned to you.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                for (final item in items)
                  _ItemTile(
                    key: ValueKey(item.id),
                    item: item,
                    busy: _busyIds.contains(item.id),
                    onChanged: (done) => _toggle(item, done),
                    onEdit: () => _edit(item),
                    onRemove: () => _remove(item),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.done, required this.total});

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '$done of $total done',
              key: const Key('checklist-progress'),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            LinearProgressIndicator(value: total == 0 ? 0 : done / total),
          ],
        ),
      ),
    );
  }
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({
    super.key,
    required this.item,
    required this.busy,
    required this.onChanged,
    required this.onEdit,
    required this.onRemove,
  });

  final ChecklistItem item;
  final bool busy;
  final ValueChanged<bool> onChanged;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final assignee = item.assigneeId;
    final who = assignee == null
        ? 'For everyone'
        : 'For ${memberName(context, assignee)}';
    return Card(
      child: Row(
        children: [
          Checkbox(
            key: Key('checklist-done-${item.id}'),
            value: item.done,
            onChanged: busy ? null : (value) => onChanged(value ?? false),
            semanticLabel: item.title,
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      decoration: item.done ? TextDecoration.lineThrough : null,
                      color: item.done
                          ? theme.colorScheme.onSurfaceVariant
                          : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    who,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Edit ${item.title}',
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined, size: 18),
          ),
          IconButton(
            tooltip: 'Remove ${item.title}',
            onPressed: onRemove,
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
    );
  }
}

/// What the add and edit dialog returns.
typedef _ItemInput = ({String title, String? assigneeId});

class _ItemDialog extends StatefulWidget {
  const _ItemDialog({required this.memberIds, this.initial});

  final List<String> memberIds;
  final ChecklistItem? initial;

  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends State<_ItemDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.initial?.title);
  late String? _assignee = widget.initial?.assigneeId;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop<_ItemInput>(context, (
      title: _title.text.trim(),
      assigneeId: _assignee,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final memberIds = [
      ...widget.memberIds,
      if (_assignee != null && !widget.memberIds.contains(_assignee))
        _assignee!,
    ];
    return AlertDialog(
      title: Text(widget.initial == null ? 'Add item' : 'Edit item'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              key: const Key('checklist-title'),
              controller: _title,
              autofocus: true,
              maxLength: 120,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _submit(),
              decoration: const InputDecoration(
                labelText: 'Item',
                hintText: 'Passport',
              ),
              validator: (text) => (text ?? '').trim().isEmpty
                  ? 'Please enter an item'
                  : null,
            ),
            const SizedBox(height: AppSpacing.sm),
            DropdownButtonFormField<String?>(
              key: const Key('checklist-assignee'),
              initialValue: _assignee,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'For'),
              items: [
                const DropdownMenuItem<String?>(child: Text('Everyone')),
                for (final id in memberIds)
                  DropdownMenuItem<String?>(
                    value: id,
                    child: Text(
                      memberName(context, id),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (id) => setState(() => _assignee = id),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}
