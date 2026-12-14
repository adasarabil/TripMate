import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/demo_session.dart';
import '../../app/step22_routes.dart';
import '../../data/demo_models.dart';
import '../../data/expense_store.dart' show ExpenseStore;
import '../../data/group_store.dart';
import '../../data/trip_store.dart';
import '../../models/expense.dart';
import '../../services/exchange_rate_service.dart';
import '../../services/service_exception.dart';
import '../../services/service_lookup.dart';
import '../../ui/app_theme.dart';
import '../trips/trip_format.dart';
import 'expenses_common.dart';

/// Shared by every Add Expense screen so fetched rates are cached.
final _defaultRates = FrankfurterExchangeRateService();

/// 13 · Add Expense for one trip.
class AddExpenseScreen extends StatelessWidget {
  const AddExpenseScreen({super.key, required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context) {
    final trip = context.read<TripStore>().byId(tripId);
    if (trip == null) {
      return const UnavailableScreen(message: 'This trip could not be found.');
    }
    final group = context.read<GroupStore>().byId(trip.groupId);
    final memberIds = [
      for (final id in group?.memberIds ?? const <String>[])
        if (demoUsers.containsKey(id)) id,
    ];
    return _AddExpenseForm(
      trip: trip,
      memberIds: memberIds,
      currentUserId: context.read<DemoSession>().currentUserId,
    );
  }
}

class _AddExpenseForm extends StatefulWidget {
  const _AddExpenseForm({
    required this.trip,
    required this.memberIds,
    required this.currentUserId,
  });

  final Trip trip;
  final List<String> memberIds;
  final String currentUserId;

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

  /// Currency the expense was paid in; the trip currency by default.
  late String _paidCurrency = _currency;
  final _rate = TextEditingController();
  var _loadingRate = false;
  String? _rateError;

  /// The trip currency, which balances and settle-up use.
  String get _currency => widget.trip.currencyCode;

  bool get _isForeign => _paidCurrency != _currency;

  /// Trip currency units per one unit of the paid currency, or null while
  /// the rate field is empty or invalid.
  double? get _rateValue => _isForeign ? parseExchangeRate(_rate.text) : 1;

  /// The amount in the trip currency, or null while it cannot be computed.
  int? get _tripAmountMinor {
    final amount = _amountMinor;
    final rate = _rateValue;
    if (amount == null || rate == null) return null;
    return convertMinor(amount, rate);
  }

  @override
  void dispose() {
    _description.dispose();
    _amount.dispose();
    _rate.dispose();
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
      ExpenseStore.equalShares(_tripAmountMinor ?? 0, [
        for (final id in widget.memberIds)
          if (_included.contains(id)) id,
      ]);

  /// "€0.01 doesn't split evenly: Ada pays one extra cent." — shown in
  /// Equal mode so it is clear who absorbs the rounding.
  String? get _leftoverNote {
    final amount = _tripAmountMinor;
    if (_split != SplitType.equal || amount == null || amount <= 0) {
      return null;
    }
    final payers = ExpenseStore.leftoverCentPayers(amount, [
      for (final id in widget.memberIds)
        if (_included.contains(id)) id,
    ]);
    if (payers.isEmpty) return null;
    final names = [for (final id in payers) memberName(id)];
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
    return 'Shares add up to ${ExpenseFormat.money(sum, _paidCurrency)} — '
        'must equal ${ExpenseFormat.money(amount, _paidCurrency)}';
  }

  String? _validateRate(String? text) {
    if (!_isForeign) return null;
    if ((text ?? '').trim().isEmpty) return 'Enter the rate';
    if (text!.contains(',')) return 'Use a dot, e.g. 1.0756';
    return parseExchangeRate(text) == null ? 'Enter a positive rate' : null;
  }

  Future<void> _changeCurrency(String code) async {
    if (code == _paidCurrency) return;
    setState(() {
      _paidCurrency = code;
      _rate.clear();
      _rateError = null;
    });
    if (_isForeign) await _loadRate();
  }

  /// Fills the rate field with today's reference rate. The user can still
  /// change it, for example to the rate on their card statement.
  Future<void> _loadRate() async {
    final from = _paidCurrency;
    final service = readServiceOr<ExchangeRateService>(context, _defaultRates);
    setState(() {
      _loadingRate = true;
      _rateError = null;
    });
    String? error;
    double? rate;
    try {
      rate = await service.rate(from, _currency);
    } on DataServiceException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Could not load the rate. Enter it yourself.';
    }
    // Ignore an answer for a currency that is no longer selected.
    if (!mounted || from != _paidCurrency) return;
    setState(() {
      _loadingRate = false;
      _rateError = error;
      if (rate != null) _rate.text = formatExchangeRate(rate);
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _autovalidate = AutovalidateMode.onUserInteraction);
    final fieldsValid = _formKey.currentState!.validate();
    if (!fieldsValid || _splitError != null) return;

    final paidAmount = _amountMinor!;
    final rate = _rateValue!;
    final amount = convertMinor(paidAmount, rate);
    if (amount <= 0) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'This is less than ${ExpenseFormat.money(1, _currency)} '
              'after conversion.',
            ),
          ),
        );
      return;
    }
    // Custom shares are typed in the paid currency; convert them so they
    // still add up to the converted amount.
    final shares = _split == SplitType.equal
        ? _equalShares
        : (_isForeign
              ? convertShares(_customShares!, rate, amount)
              : _customShares!);
    final description = _description.text.trim();
    final price = _isForeign
        ? '${ExpenseFormat.money(paidAmount, _paidCurrency)} '
              '(≈ ${ExpenseFormat.money(amount, _currency)})'
        : ExpenseFormat.money(amount, _currency);
    final confirmed = await confirmTripAction(
      context,
      title: 'Save expense?',
      message:
          'Add “$description” for $price, '
          'paid by ${memberName(_payer!)}?',
      confirmLabel: 'Save',
    );
    if (!confirmed || !mounted || _saving) return;
    _saving = true;
    context.read<ExpenseStore>().addExpense(
      tripId: widget.trip.id,
      description: description,
      amountMinor: amount,
      paidByUserId: _payer!,
      sharesMinorById: shares,
      splitType: _split,
      originalCurrencyCode: _isForeign ? _paidCurrency : null,
      originalAmountMinor: _isForeign ? paidAmount : null,
      exchangeRate: _isForeign ? rate : null,
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final symbol = TripFormat.currencySymbol(_paidCurrency).trim();
    final currencies = {...TripFormat.currencies, _currency}.toList();
    final noMembers = widget.memberIds.isEmpty;
    final splitError = _splitError;

    return Scaffold(
      appBar: AppBar(title: const Text('Add Expense')),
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
                              memberName(id),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: noMembers
                          ? null
                          : (id) => setState(() => _payer = id),
                      validator: (id) => id == null ? 'Choose who paid' : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              _currencyRow(context, currencies),
              const SizedBox(height: AppSpacing.lg),
              Text('Split', style: theme.textTheme.bodySmall),
              const SizedBox(height: AppSpacing.xs),
              SegmentedButton<SplitType>(
                showSelectedIcon: false,
                expandedInsets: EdgeInsets.zero,
                segments: const [
                  ButtonSegment(value: SplitType.equal, label: Text('Equal')),
                  ButtonSegment(value: SplitType.custom, label: Text('Custom')),
                ],
                selected: {_split},
                onSelectionChanged: (selection) =>
                    setState(() => _split = selection.first),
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
              if (_leftoverNote case final note?)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    note,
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
                onPressed: noMembers ? null : _save,
                child: const Text('Save Expense'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _currencyRow(BuildContext context, List<String> currencies) {
    final theme = Theme.of(context);
    final hint = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final converted = _tripAmountMinor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                key: const Key('expense-currency'),
                initialValue: _paidCurrency,
                decoration: const InputDecoration(labelText: 'Paid in'),
                items: [
                  for (final code in currencies)
                    DropdownMenuItem(value: code, child: Text(code)),
                ],
                onChanged: (code) {
                  if (code != null) _changeCurrency(code);
                },
              ),
            ),
            if (_isForeign) ...[
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: TextFormField(
                  key: const Key('expense-rate'),
                  controller: _rate,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: '1 $_paidCurrency in $_currency',
                    suffixIcon: _loadingRate
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : IconButton(
                            tooltip: 'Load today\'s rate',
                            onPressed: _loadRate,
                            icon: const Icon(Icons.refresh, size: 18),
                          ),
                  ),
                  validator: _validateRate,
                ),
              ),
            ],
          ],
        ),
        if (_isForeign) ...[
          const SizedBox(height: AppSpacing.xs),
          if (_rateError case final error?)
            Text(
              error,
              key: const Key('expense-rate-error'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            )
          else
            Text(
              converted == null || (_amountMinor ?? 0) <= 0
                  ? 'Converted to $_currency with this rate when you save.'
                  : '≈ ${ExpenseFormat.money(converted, _currency)} in '
                        '$_currency. The rate is fixed when you save.',
              key: const Key('expense-converted'),
              style: hint,
            ),
        ],
      ],
    );
  }

  Widget _memberRow(BuildContext context, String id) {
    final theme = Theme.of(context);
    final name = Text(memberName(id), overflow: TextOverflow.ellipsis);
    if (_split == SplitType.equal) {
      final share = _equalShares[id];
      return CheckboxListTile(
        key: Key('expense-include-$id'),
        contentPadding: EdgeInsets.zero,
        dense: true,
        value: _included.contains(id),
        onChanged: (checked) => setState(() {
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
              label: 'Share of ${memberName(id)}',
              child: TextFormField(
                key: Key('expense-share-$id'),
                controller: _shares[id],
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
