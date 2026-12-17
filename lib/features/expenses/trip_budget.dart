import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/trip_store.dart';
import '../../models/models.dart';
import '../../ui/app_theme.dart';
import '../trips/trip_format.dart';
import 'expenses_common.dart';

/// Share of the budget from which the bar turns into a warning colour.
const budgetWarningShare = 0.8;

/// How far a trip's spending is from its budget.
enum BudgetLevel { onTrack, nearLimit, over }

/// The [BudgetLevel] of [spentMinor] against [budgetMinor].
BudgetLevel budgetLevel(int spentMinor, int budgetMinor) {
  if (spentMinor > budgetMinor) return BudgetLevel.over;
  if (spentMinor >= budgetMinor * budgetWarningShare) {
    return BudgetLevel.nearLimit;
  }
  return BudgetLevel.onTrack;
}

/// Budget card on the Expenses tab: spent against the trip's budget, or a
/// button to set one.
class TripBudgetCard extends StatelessWidget {
  const TripBudgetCard({
    super.key,
    required this.trip,
    required this.spentMinor,
  });

  final Trip trip;

  /// Total of the trip's expenses in its currency.
  final int spentMinor;

  @override
  Widget build(BuildContext context) {
    final budget = trip.budgetMinor;
    if (budget == null) {
      return OutlinedButton.icon(
        key: const Key('budget-set'),
        onPressed: () => showBudgetDialog(context, trip),
        icon: const Icon(Icons.savings_outlined),
        label: const Text('Set a trip budget'),
      );
    }

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final currency = trip.currencyCode;
    final level = budgetLevel(spentMinor, budget);
    final barColor = switch (level) {
      BudgetLevel.onTrack => colors.primary,
      BudgetLevel.nearLimit => colors.tertiary,
      BudgetLevel.over => colors.error,
    };
    final left = budget - spentMinor;
    final status = left >= 0
        ? '${ExpenseFormat.money(left, currency)} left'
        : '${ExpenseFormat.money(-left, currency)} over budget';
    final members = trip.memberIds.length;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );

    return Card(
      key: const Key('budget-card'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.xs,
          AppSpacing.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('Budget', style: muted)),
                IconButton(
                  key: const Key('budget-edit'),
                  tooltip: 'Edit budget',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => showBudgetDialog(context, trip),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${ExpenseFormat.money(spentMinor, currency)} of '
                    '${ExpenseFormat.money(budget, currency)}',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Semantics(
                    label: 'Budget used',
                    value: '${(spentMinor * 100 / budget).round()}%',
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: TweenAnimationBuilder<double>(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 380),
                        curve: Curves.easeOutCubic,
                        tween: Tween(
                          begin: 0,
                          end: (spentMinor / budget).clamp(0.0, 1.0),
                        ),
                        builder: (context, progress, _) =>
                            LinearProgressIndicator(
                              key: const Key('budget-bar'),
                              value: progress,
                              minHeight: 8,
                              color: barColor,
                              backgroundColor: colors.surfaceContainerHighest,
                            ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    status,
                    key: const Key('budget-status'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: level == BudgetLevel.over ? colors.error : null,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (left > 0 && members > 1)
                    Text(
                      '≈ ${ExpenseFormat.money(left ~/ members, currency)} '
                      'per person',
                      style: muted,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for the trip's budget and saves it. Also lets the user remove an
/// existing budget.
Future<void> showBudgetDialog(BuildContext context, Trip trip) async {
  final result = await showDialog<_BudgetResult>(
    context: context,
    builder: (_) => _BudgetDialog(trip: trip),
  );
  if (result == null || !context.mounted) return;
  final store = context.read<TripStore>();
  final messenger = ScaffoldMessenger.of(context);
  final colorScheme = Theme.of(context).colorScheme;
  try {
    await store.setBudget(trip.id, result.budgetMinor);
    showExpenseSuccess(
      messenger,
      result.budgetMinor == null ? 'Budget removed.' : 'Budget saved.',
      colorScheme: colorScheme,
    );
  } catch (error) {
    showExpenseError(messenger, error, colorScheme: colorScheme);
  }
}

class _BudgetResult {
  const _BudgetResult(this.budgetMinor);

  /// Null removes the budget.
  final int? budgetMinor;
}

class _BudgetDialog extends StatefulWidget {
  const _BudgetDialog({required this.trip});

  final Trip trip;

  @override
  State<_BudgetDialog> createState() => _BudgetDialogState();
}

class _BudgetDialogState extends State<_BudgetDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: widget.trip.budgetMinor == null
        ? ''
        : ExpenseFormat.editableAmount(widget.trip.budgetMinor!),
  );

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  String? _validate(String? text) {
    final value = (text ?? '').trim();
    if (value.isEmpty) return 'Please enter an amount';
    if (value.contains(',')) return 'Use a dot for decimals, e.g. 1500.50';
    final minor = parseMoneyMinor(value);
    if (minor == null) return 'Enter a number like 1500 or 1500.50';
    if (minor <= 0) return 'Amount must be more than 0';
    return null;
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(context, _BudgetResult(parseMoneyMinor(_amount.text)));
  }

  @override
  Widget build(BuildContext context) {
    final symbol = TripFormat.currencySymbol(widget.trip.currencyCode).trim();
    final hasBudget = widget.trip.budgetMinor != null;
    return AlertDialog(
      title: const Text('Trip budget'),
      content: Form(
        key: _formKey,
        child: TextFormField(
          key: const Key('budget-amount'),
          controller: _amount,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Budget for the whole trip ($symbol)',
            hintText: '1500.00',
          ),
          validator: _validate,
          onFieldSubmitted: (_) => _save(),
        ),
      ),
      actions: [
        if (hasBudget)
          TextButton(
            key: const Key('budget-remove'),
            onPressed: () => Navigator.pop(context, const _BudgetResult(null)),
            child: const Text('Remove'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('budget-save'),
          onPressed: _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
