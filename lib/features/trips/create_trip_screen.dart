import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/auth_provider.dart';
import '../../data/group_store.dart';
import '../../data/settings_provider.dart';
import '../../data/trip_store.dart';
import '../../models/trip_draft.dart';
import '../../services/trip_draft_service.dart';
import '../../ui/app_theme.dart';
import '../../ui/app_widgets.dart';
import '../../ui/async_state_view.dart';
import '../../ui/trip_cover.dart';
import 'trip_feedback.dart';
import 'trip_format.dart';

/// 05 · Create Trip. Pops with the new trip ID after a confirmed submit.
///
/// What is typed is kept as a [TripDraft], so an unfinished form is filled in
/// again the next time, also after the app was closed.
class CreateTripScreen extends StatefulWidget {
  const CreateTripScreen({super.key});

  @override
  State<CreateTripScreen> createState() => _CreateTripScreenState();
}

class _CreateTripScreenState extends State<CreateTripScreen> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _endField = GlobalKey<FormFieldState<String>>();
  var _autovalidate = AutovalidateMode.disabled;
  String? _groupId;
  DateTime? _start;
  DateTime? _end;

  /// The currency picked in this form, or null while the default is used.
  String? _chosenCurrency;
  late final String _defaultCurrency;
  String? _coverAsset;
  String? _groupError;
  var _submitting = false;

  /// True while the confirmation dialog is open, so a second tap does not
  /// open another one. The button only shows progress once confirmed.
  var _confirming = false;

  late final TripDraftService _drafts;
  String? _uid;
  var _savedDraft = const TripDraft();

  /// True after the trip was created, so nothing writes the draft back.
  var _draftDone = false;

  /// True while the form shows a draft from an earlier visit.
  var _restored = false;

  String get _currency => _chosenCurrency ?? _defaultCurrency;

  /// Earliest and latest day the date pickers offer.
  DateTime get _firstDate => DateTime(context.read<TripStore>().today.year - 1);
  DateTime get _lastDate =>
      DateTime(context.read<TripStore>().today.year + 5, 12, 31);

  @override
  void initState() {
    super.initState();
    _defaultCurrency = context.read<SettingsProvider>().defaultCurrencyCode;
    _drafts = context.read<TripDraftService>();
    _uid = context.read<AuthProvider>().currentUid;
    _title.addListener(_saveDraft);
    _restoreDraft();
  }

  TripDraft get _draft => TripDraft(
    title: _title.text,
    groupId: _groupId,
    start: _start,
    end: _end,
    currencyCode: _chosenCurrency,
    coverAsset: _coverAsset,
  );

  /// Saves the form after every change, so closing the app loses nothing.
  void _saveDraft() {
    final uid = _uid;
    final draft = _draft;
    if (uid == null || _draftDone || draft == _savedDraft) return;
    _savedDraft = draft;
    unawaited(_drafts.save(uid, draft));
  }

  /// Fills the form from the saved draft. Values the form cannot offer any
  /// more are left empty.
  Future<void> _restoreDraft() async {
    final uid = _uid;
    if (uid == null) return;
    final draft = await _drafts.load(uid);
    // Anything already typed wins over the saved draft.
    if (draft == null || !mounted || !_draft.isEmpty) return;

    DateTime? offered(DateTime? day) =>
        day == null || day.isBefore(_firstDate) || day.isAfter(_lastDate)
        ? null
        : day;
    final restored = TripDraft(
      title: draft.title,
      groupId: draft.groupId,
      start: offered(draft.start),
      end: offered(draft.end),
      currencyCode: TripFormat.currencies.contains(draft.currencyCode)
          ? draft.currencyCode
          : null,
      coverAsset: draft.coverAsset == AppAssets.tripCover
          ? draft.coverAsset
          : null,
    );
    if (restored.isEmpty) return;
    setState(() {
      _groupId = restored.groupId;
      _start = restored.start;
      _end = restored.end;
      _chosenCurrency = restored.currencyCode;
      _coverAsset = restored.coverAsset;
      // Last, because changing the title saves the whole form.
      _title.text = restored.title;
      _restored = true;
    });
  }

  void _startOver() {
    _formKey.currentState?.reset();
    setState(() {
      _groupId = null;
      _groupError = null;
      _start = null;
      _end = null;
      _chosenCurrency = null;
      _coverAsset = null;
      _title.clear();
      _autovalidate = AutovalidateMode.disabled;
      _restored = false;
    });
    _saveDraft();
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  /// The end date rule depends on the start date. Once errors are showing,
  /// re-check the end date when the start moves so a stale "must be after"
  /// message clears (or a new one appears) without touching the end field.
  void _recheckEnd() {
    if (_autovalidate == AutovalidateMode.disabled) return;
    _endField.currentState?.validate();
  }

  Future<void> _pickCover() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.gradient_outlined),
              title: const Text('Use a colour cover'),
              onTap: () => Navigator.pop(sheetContext, AppAssets.tripCover),
            ),
            if (_coverAsset != null)
              ListTile(
                leading: const Icon(Icons.hide_image_outlined),
                title: const Text('Remove cover'),
                onTap: () => Navigator.pop(sheetContext, ''),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    setState(() => _coverAsset = choice.isEmpty ? null : choice);
    _saveDraft();
  }

  Future<void> _submit() async {
    if (_submitting || _confirming) return;
    setState(() {
      _groupError = null;
      _autovalidate = AutovalidateMode.onUserInteraction;
    });
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final groups = context.read<GroupStore>();
    final title = _title.text.trim();
    final groupName = groups.byId(_groupId!)?.name ?? 'your group';
    _confirming = true;
    final bool? confirmed;
    try {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Create trip?'),
          content: Text(
            'Create “$title” for $groupName, '
            '${TripFormat.dateRange(_start!, _end!)}, in $_currency?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      );
    } finally {
      _confirming = false;
    }
    if (confirmed != true || !mounted) return;

    setState(() => _submitting = true);
    try {
      // The group may have been removed while the dialog was open.
      if (groups.byId(_groupId!) == null) {
        setState(() {
          _groupId = null;
          _groupError = 'This group is no longer available. Pick another.';
        });
        _formKey.currentState?.validate();
        _saveDraft();
        return;
      }

      final group = groups.byId(_groupId!)!;
      final messenger = ScaffoldMessenger.of(context);
      final colorScheme = Theme.of(context).colorScheme;
      final String tripId;
      try {
        tripId = await context.read<TripStore>().addTrip(
          title: title,
          groupId: group.id,
          memberIds: group.memberIds,
          start: _start!,
          end: _end!,
          currencyCode: _currency,
          coverAsset: _coverAsset,
        );
      } catch (error) {
        showTripError(messenger, error, colorScheme: colorScheme);
        return;
      }
      _draftDone = true;
      final uid = _uid;
      // Not awaited: slow storage must not hold up the finished form.
      if (uid != null) unawaited(_drafts.clear(uid));
      showTripSuccess(messenger, 'Trip created.', colorScheme: colorScheme);
      if (mounted) Navigator.pop(context, tripId);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _openGroups() {
    context.read<SettingsProvider>().selectTab(AppMainTab.groups);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final groupStore = context.watch<GroupStore>();
    final groups = groupStore.visibleGroups;
    final today = context.read<TripStore>().today;
    final currencies = {...TripFormat.currencies, _currency}.toList();
    // A restored group stays selected while the groups are still loading.
    final groupsReady =
        !groupStore.isLoading && groupStore.errorMessage == null;
    final listed = groups.any((g) => g.id == _groupId);
    if (groupsReady && !listed) _groupId = null;

    return Scaffold(
      appBar: AppBar(title: const Text('New Trip')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          autovalidateMode: _autovalidate,
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.page),
            children: [
              // One child either way, so the fields below keep their state.
              _restored
                  ? _RestoredNotice(
                      onStartOver: _submitting ? null : _startOver,
                    )
                  : const SizedBox.shrink(),
              _CoverPicker(asset: _coverAsset, onTap: _pickCover),
              const SizedBox(height: AppSpacing.lg),
              TextFormField(
                key: const Key('trip-title'),
                controller: _title,
                enabled: !_submitting,
                textInputAction: TextInputAction.next,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Trip title'),
                validator: (value) =>
                    (value ?? '').trim().isEmpty ? 'Enter a trip title' : null,
              ),
              const SizedBox(height: AppSpacing.md),
              if (groupStore.isLoading && groups.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(AppSpacing.lg),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                )
              else if (groupStore.errorMessage != null && groups.isEmpty)
                Card(
                  child: AsyncStateView(
                    isLoading: false,
                    errorMessage: groupStore.errorMessage,
                    isEmpty: true,
                    emptyMessage: '',
                    onRetry: groupStore.retry,
                    builder: (_) => const SizedBox.shrink(),
                  ),
                )
              else if (groups.isEmpty)
                _NoGroups(onOpenGroups: _openGroups)
              else
                DropdownButtonFormField<String>(
                  // A changed group list rebuilds the field so a removed
                  // group can never stay selected.
                  key: ValueKey(
                    'trip-group:${groups.map((g) => g.id).join(',')}',
                  ),
                  initialValue: listed ? _groupId : null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Travel group'),
                  items: [
                    for (final group in groups)
                      DropdownMenuItem(
                        value: group.id,
                        child: Text(
                          group.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _submitting
                      ? null
                      : (value) {
                          setState(() {
                            _groupId = value;
                            _groupError = null;
                          });
                          _saveDraft();
                        },
                  validator: (value) =>
                      _groupError ??
                      (value == null ? 'Select a travel group' : null),
                ),
              const SizedBox(height: AppSpacing.md),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TripDateField(
                      key: const Key('trip-start'),
                      label: 'Start date',
                      value: _start,
                      firstDate: _firstDate,
                      lastDate: _lastDate,
                      initialPickerDate: today,
                      onChanged: (date) {
                        setState(() => _start = date);
                        _saveDraft();
                        _recheckEnd();
                      },
                      validator: (value) =>
                          value == null ? 'Select a start date' : null,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: TripDateField(
                      key: const Key('trip-end'),
                      fieldKey: _endField,
                      label: 'End date',
                      value: _end,
                      firstDate: _firstDate,
                      lastDate: _lastDate,
                      initialPickerDate: _start ?? today,
                      onChanged: (date) {
                        setState(() => _end = date);
                        _saveDraft();
                      },
                      validator: (value) {
                        if (value == null) return 'Select an end date';
                        final start = _start;
                        if (start != null && !value.isAfter(start)) {
                          return 'End date must be after start date';
                        }
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<String>(
                key: const Key('trip-currency'),
                initialValue: _currency,
                decoration: const InputDecoration(labelText: 'Currency'),
                items: [
                  for (final code in currencies)
                    DropdownMenuItem(
                      value: code,
                      child: Text('$code (${TripFormat.currencySymbol(code)})'),
                    ),
                ],
                onChanged: _submitting
                    ? null
                    : (value) {
                        if (value == null) return;
                        setState(() => _chosenCurrency = value);
                        _saveDraft();
                      },
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Your default from Profile. You can change it for this trip.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              FilledButton(
                onPressed: groups.isEmpty || _submitting ? null : _submit,
                child: _submitting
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
                          const Text('Creating Trip...'),
                        ],
                      )
                    : const Text('Create Trip'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RestoredNotice extends StatelessWidget {
  const _RestoredNotice({required this.onStartOver});

  final VoidCallback? onStartOver;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Row(
        children: [
          const Expanded(child: Text('Restored your unfinished trip.')),
          TextButton(onPressed: onStartOver, child: const Text('Start over')),
        ],
      ),
    );
  }
}

class _CoverPicker extends StatelessWidget {
  const _CoverPicker({required this.asset, required this.onTap});

  final String? asset;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = asset;
    return Semantics(
      button: true,
      label: selected == null ? 'Add cover photo' : 'Change cover photo',
      child: Material(
        color: theme.colorScheme.surfaceContainerHighest,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: theme.colorScheme.outline),
          borderRadius: BorderRadius.circular(7),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: AspectRatio(
            aspectRatio: 16 / 7,
            child: selected != null
                ? TripCover(seed: 'new-trip', asset: selected, radius: 0)
                : ExcludeSemantics(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.add_photo_alternate_outlined,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Add cover (optional)',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _NoGroups extends StatelessWidget {
  const _NoGroups({required this.onOpenGroups});

  final VoidCallback onOpenGroups;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'You are not in a travel group yet',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: AppSpacing.xs),
            const Text('Create or join a group first, then plan a trip.'),
            const SizedBox(height: AppSpacing.md),
            OutlinedButton(
              onPressed: onOpenGroups,
              child: const Text('Go to Groups'),
            ),
          ],
        ),
      ),
    );
  }
}
