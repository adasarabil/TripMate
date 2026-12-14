import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/step22_routes.dart';
import '../../data/auth_provider.dart';
import '../../data/expense_store.dart' show ExpenseStore;
import '../../data/group_store.dart';
import '../../data/trip_store.dart';
import '../../data/user_store.dart';
import '../../models/models.dart';
import '../../ui/app_theme.dart';
import '../../ui/async_state_view.dart';
import '../trips/trip_format.dart';
import 'expenses_common.dart';

/// 13 · Add or Edit Expense for one trip.
class AddExpenseScreen extends StatefulWidget {
  const AddExpenseScreen({super.key, required this.tripId, this.expenseId});

  final String tripId;
  final String? expenseId;

  @override
  State<AddExpenseScreen> createState() => _AddExpenseScreenState();
}

class _AddExpenseScreenState extends State<AddExpenseScreen> {
  final Set<String> _requestedUserIds = {};

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(covariant AddExpenseScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tripId != widget.tripId) _bind();
  }

  void _bind() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<ExpenseStore>().bindTrip(widget.tripId);
    });
  }

  void _ensureUsers(List<String> memberIds) {
    final userStore = context.read<UserStore>();
    final missing = <String>[
      for (final id in memberIds)
        if (id.isNotEmpty &&
            userStore.byId(id) == null &&
            _requestedUserIds.add(id))
          id,
    ];
    if (missing.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<UserStore>().ensureLoaded(missing);
    });
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.expenseId != null ? 'Edit Expense' : 'Add Expense';
    final tripStore = context.watch<TripStore>();
    final trip = tripStore.byId(widget.tripId);
    if (trip == null) {
      if (tripStore.isLoading || tripStore.errorMessage != null) {
        return Scaffold(
          appBar: AppBar(title: Text(title)),
          body: AsyncStateView(
            isLoading: tripStore.isLoading,
            errorMessage: tripStore.errorMessage,
            isEmpty: true,
            emptyMessage: 'This trip could not be found.',
            onRetry: tripStore.retryTrips,
            builder: (_) => const SizedBox.shrink(),
          ),
        );
      }
      return const UnavailableScreen(message: 'This trip could not be found.');
    }

    final expenseStore = context.watch<ExpenseStore>();
    Expense? existing;
    if (widget.expenseId != null) {
      existing = expenseStore.expenseById(widget.tripId, widget.expenseId!);
      if (existing == null) {
        if (expenseStore.isLoading(widget.tripId) ||
            expenseStore.errorMessage(widget.tripId) != null) {
          return Scaffold(
            appBar: AppBar(title: Text(title)),
            body: AsyncStateView(
              isLoading: expenseStore.isLoading(widget.tripId),
              errorMessage: expenseStore.errorMessage(widget.tripId),
              isEmpty: true,
              emptyMessage: 'This expense could not be found.',
              onRetry: () => expenseStore.retry(widget.tripId),
              builder: (_) => const SizedBox.shrink(),
            ),
          );
        }
        return const UnavailableScreen(
          message: 'This expense could not be found.',
        );
      }
    }

    final groupStore = context.watch<GroupStore>();
    final group = groupStore.byId(trip.groupId);
    if (group == null &&
        trip.memberIds.isEmpty &&
        (groupStore.isLoading || groupStore.errorMessage != null)) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: AsyncStateView(
          isLoading: groupStore.isLoading,
          errorMessage: groupStore.errorMessage,
          isEmpty: true,
          emptyMessage: 'Could not load group members.',
          onRetry: groupStore.retry,
          builder: (_) => const SizedBox.shrink(),
        ),
      );
    }

    final memberIds = <String>[
      for (final id in group?.memberIds ?? trip.memberIds)
        if (id.trim().isNotEmpty) id,
    ];
    if (existing != null) {
      for (final id in [
        existing.paidByUserId,
        ...existing.sharesMinorById.keys,
      ]) {
        if (id.isNotEmpty && !memberIds.contains(id)) {
          memberIds.add(id);
        }
      }
    }
    _ensureUsers(memberIds);
    // Watch UserStore so newly fetched member names update the form live.
    context.watch<UserStore>();

    final currentUserId = context.select(
      (AuthProvider auth) => auth.currentUid ?? '',
    );

    return _AddExpenseForm(
      key: ValueKey('${existing?.id ?? 'new-expense'}:${memberIds.join(',')}'),
      trip: trip,
      memberIds: memberIds,
      currentUserId: currentUserId,
      existing: existing,
    );
  }
}

class _AddExpenseForm extends StatefulWidget {
  const _AddExpenseForm({
    super.key,
    required this.trip,
    required this.memberIds,
    required this.currentUserId,
    this.existing,
  });

  final Trip trip;
  final List<String> memberIds;
  final String currentUserId;
  final Expense? existing;

  @override
  State<_AddExpenseForm> createState() => _AddExpenseFormState();
}

class _AddExpenseFormState extends State<_AddExpenseForm> {
  final _formKey = GlobalKey<FormState>();
  final _description = TextEditingController();
  final _amount = TextEditingController();
  late final Map<String, TextEditingController> _shares = {
    for (final id in widget.memberIds) id: TextEditingController(),
  };
  late final Set<String> _included = {...widget.memberIds};
  late String? _payer = widget.memberIds.contains(widget.currentUserId)
      ? widget.currentUserId
      : (widget.memberIds.isEmpty ? null : widget.memberIds.first);
  var _split = SplitType.equal;
  var _autovalidate = AutovalidateMode.disabled;
  var _saving = false;

  bool get _isEditing => widget.existing != null;

  String get _currency => widget.trip.currencyCode;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _description.text = existing.description;
      _amount.text = ExpenseFormat.editableAmount(existing.amountMinor);
      _payer = widget.memberIds.contains(existing.paidByUserId)
          ? existing.paidByUserId
          : _payer;
      _split = existing.splitType;
      if (existing.sharesMinorById.isNotEmpty) {
        _included
          ..clear()
          ..addAll(
            existing.sharesMinorById.keys.where(widget.memberIds.contains),
          );
      }
      for (final entry in existing.sharesMinorById.entries) {
        final controller = _shares[entry.key];
        if (controller != null && entry.value > 0) {
          controller.text = ExpenseFormat.editableAmount(entry.value);
        }
      }
    }
  }

  @override
  void dispose() {
    _description.dispose();
    _amount.dispose();
    for (final controller in _shares.values) {
      controller.dispose();
    }
    super.dispose();
  }

  int? get _amountMinor => parseMoneyMinor(_amount.text);

  static String? _moneyError(String text, {required bool allowZero}) {
    final value = text.trim();
    if (value.contains(',')) return 'Use a dot for decimals, e.g. 12.50';
    final minor = parseMoneyMinor(value);
    if (minor == null) return 'Enter a number like 60 or 60.50';
    if (!allowZero && minor <= 0) return 'Amount must be more than 0';
    return null;
  }

  String? _validateAmount(String? text) {
    if ((text ?? '').trim().isEmpty) return 'Please enter an amount';
    return _moneyError(text!, allowZero: false);
  }

  String? _validateShare(String? text) {
    if ((text ?? '').trim().isEmpty) return null; // empty = 0
    return _moneyError(text!, allowZero: true);
  }

  /// Custom shares in minor units, or null while a field is invalid.
  Map<String, int>? get _customShares {
    final shares = <String, int>{};
    for (final entry in _shares.entries) {
      final text = entry.value.text.trim();
      if (text.isEmpty) continue;
      final minor = parseMoneyMinor(text);
      if (minor == null) return null;
      shares[entry.key] = minor;
    }
    return shares;
  }

  Map<String, int> get _equalShares =>
      ExpenseStore.equalShares(_amountMinor ?? 0, [
        for (final id in widget.memberIds)
          if (_included.contains(id)) id,
      ]);

  /// "€0.01 doesn't split evenly: Ada pays one extra cent." — shown in
  /// Equal mode so it is clear who absorbs the rounding.
  String? _leftoverNote(BuildContext context) {
    final amount = _amountMinor;
    if (_split != SplitType.equal || amount == null || amount <= 0) {
      return null;
    }
    final payers = ExpenseStore.leftoverCentPayers(amount, [
      for (final id in widget.memberIds)
        if (_included.contains(id)) id,
    ]);
    if (payers.isEmpty) return null;
    final names = [for (final id in payers) memberName(context, id)];
    final who = names.length == 1
        ? names.single
        : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
    final verb = names.length == 1 ? 'pays' : 'each pay';
    return '${ExpenseFormat.money(payers.length, _currency)} doesn\'t split '
        'evenly: $who $verb one extra cent.';
  }

  /// The error shown under the member list, if any.
  String? get _splitError {
    if (_autovalidate == AutovalidateMode.disabled) return null;
    final amount = _amountMinor;
    if (_split == SplitType.equal) {
      return _included.isEmpty ? 'Select at least one member' : null;
    }
    final shares = _customShares;
    if (shares == null || amount == null || amount <= 0) return null;
    final sum = shares.values.fold(0, (total, share) => total + share);
    if (sum == amount) return null;
    return 'Shares add up to ${ExpenseFormat.money(sum, _currency)} — '
        'must equal ${ExpenseFormat.money(amount, _currency)}';
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _autovalidate = AutovalidateMode.onUserInteraction);
    final fieldsValid = _formKey.currentState!.validate();
    if (!fieldsValid || _splitError != null) return;

    final amount = _amountMinor!;
    final shares = _split == SplitType.equal ? _equalShares : _customShares!;
    final description = _description.text.trim();
    final existing = widget.existing;
    final payerName = memberName(context, _payer!, listen: false);
    final confirmed = await confirmTripAction(
      context,
      title: _isEditing ? 'Update expense?' : 'Save expense?',
      message: _isEditing
          ? 'Update “$description” for '
                '${ExpenseFormat.money(amount, _currency)}, '
                'paid by $payerName?'
          : 'Add “$description” for '
                '${ExpenseFormat.money(amount, _currency)}, '
                'paid by $payerName?',
      confirmLabel: 'Save',
    );
    if (!confirmed || !mounted || _saving) return;
    setState(() => _saving = true);
    final store = context.read<ExpenseStore>();
    final messenger = ScaffoldMessenger.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    try {
      if (existing != null) {
        await store.updateExpense(
          existing.copyWith(
            description: description,
            amountMinor: amount,
            paidByUserId: _payer!,
            sharesMinorById: shares,
            splitType: _split,
          ),
        );
      } else {
        await store.addExpense(
          tripId: widget.trip.id,
          description: description,
          amountMinor: amount,
          paidByUserId: _payer!,
          sharesMinorById: shares,
          splitType: _split,
        );
      }
    } catch (error) {
      if (mounted) setState(() => _saving = false);
      showExpenseError(messenger, error, colorScheme: colorScheme);
      return;
    }
    showExpenseSuccess(
      messenger,
      existing != null ? 'Expense updated.' : 'Expense saved.',
      colorScheme: colorScheme,
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final symbol = TripFormat.currencySymbol(_currency).trim();
    final noMembers = widget.memberIds.isEmpty;
    final splitError = _splitError;
    final leftoverNote = _leftoverNote(context);

    return Scaffold(
      appBar: AppBar(title: Text(_isEditing ? 'Edit Expense' : 'Add Expense')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          autovalidateMode: _autovalidate,
          onChanged: () => setState(() {}),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.lg,
              AppSpacing.page,
              AppSpacing.xxl,
            ),
            children: [
              TextFormField(
                key: const Key('expense-description'),
                controller: _description,
                enabled: !_saving,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  hintText: 'Hostel Florence',
                ),
                validator: (text) => (text ?? '').trim().isEmpty
                    ? 'Please enter a description'
                    : null,
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      key: const Key('expense-amount'),
                      controller: _amount,
                      enabled: !_saving,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Amount ($symbol)',
                        hintText: '300.00',
                      ),
                      validator: _validateAmount,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: const Key('expense-payer'),
                      initialValue: _payer,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Paid by'),
                      items: [
                        for (final id in widget.memberIds)
                          DropdownMenuItem(
                            value: id,
                            child: Text(
                              memberName(context, id),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: noMembers || _saving
                          ? null
                          : (id) => setState(() => _payer = id),
                      validator: (id) => id == null ? 'Choose who paid' : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              Text('Split', style: theme.textTheme.bodySmall),
              const SizedBox(height: AppSpacing.xs),
              SegmentedButton<SplitType>(
                showSelectedIcon: false,
                expandedInsets: EdgeInsets.zero,
                segments: [
                  ButtonSegment(
                    value: SplitType.equal,
                    enabled: !_saving,
                    label: const Text('Equal'),
                  ),
                  ButtonSegment(
                    value: SplitType.custom,
                    enabled: !_saving,
                    label: const Text('Custom'),
                  ),
                ],
                selected: {_split},
                onSelectionChanged: _saving
                    ? null
                    : (selection) => setState(() => _split = selection.first),
              ),
              const SizedBox(height: AppSpacing.md),
              if (noMembers)
                Text(
                  'This trip has no group members to split with. '
                  'Add members to the trip group first.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                )
              else
                for (final id in widget.memberIds) _memberRow(context, id),
              if (leftoverNote != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    leftoverNote,
                    key: const Key('expense-leftover-note'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              if (splitError != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    splitError,
                    key: const Key('expense-split-error'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              const SizedBox(height: AppSpacing.xl),
              FilledButton(
                onPressed: noMembers || _saving ? null : _save,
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
                          const Text('Saving...'),
                        ],
                      )
                    : Text(_isEditing ? 'Save Changes' : 'Save Expense'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _memberRow(BuildContext context, String id) {
    final theme = Theme.of(context);
    final label = memberName(context, id);
    final name = Text(label, overflow: TextOverflow.ellipsis);
    if (_split == SplitType.equal) {
      final share = _equalShares[id];
      return CheckboxListTile(
        key: Key('expense-include-$id'),
        contentPadding: EdgeInsets.zero,
        dense: true,
        value: _included.contains(id),
        onChanged: _saving
            ? null
            : (checked) => setState(() {
                if (checked == true) {
                  _included.add(id);
                } else {
                  _included.remove(id);
                }
              }),
        secondary: MemberAvatar(id),
        title: Row(
          children: [
            Expanded(child: name),
            if (share != null && (_amountMinor ?? 0) > 0)
              Text(
                ExpenseFormat.money(share, _currency),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      );
    }
    final hasSumError = _splitError != null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: MemberAvatar(id),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: name,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          SizedBox(
            width: 110,
            child: Semantics(
              label: 'Share of $label',
              child: TextFormField(
                key: Key('expense-share-$id'),
                controller: _shares[id],
                enabled: !_saving,
                textAlign: TextAlign.end,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  hintText: '0.00',
                  enabledBorder: hasSumError
                      ? OutlineInputBorder(
                          borderRadius: BorderRadius.circular(5),
                          borderSide: BorderSide(
                            color: theme.colorScheme.error,
                          ),
                        )
                      : null,
                ),
                validator: _validateShare,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
