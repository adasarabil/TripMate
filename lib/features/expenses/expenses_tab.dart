import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/step22_routes.dart';
import '../../data/auth_provider.dart';
import '../../data/expense_store.dart' show ExpenseStore;
import '../../data/trip_store.dart';
import '../../data/user_store.dart';
import '../../models/models.dart';
import '../../ui/app_theme.dart';
import '../../ui/async_state_view.dart';
import '../trips/trip_format.dart';
import 'expenses_common.dart';
import 'trip_budget.dart';

/// 12 · Trip Detail – Expenses tab body.
class ExpensesTab extends StatefulWidget {
  const ExpensesTab({super.key, required this.tripId});

  final String tripId;

  @override
  State<ExpensesTab> createState() => _ExpensesTabState();
}

class _ExpensesTabState extends State<ExpensesTab> {
  final Set<String> _requestedUserIds = {};

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(covariant ExpensesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tripId != widget.tripId) _bind();
  }

  void _bind() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<ExpenseStore>().bindTrip(widget.tripId);
    });
  }

  void _ensureUsers(List<Expense> expenses) {
    final userStore = context.read<UserStore>();
    final missing = <String>[
      for (final expense in expenses)
        for (final id in [
          expense.paidByUserId,
          ...expense.sharesMinorById.keys,
        ])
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

  Future<void> _remove(Expense expense) async {
    final store = context.read<ExpenseStore>();
    final messenger = ScaffoldMessenger.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final confirmed = await confirmTripAction(
      context,
      title: 'Remove expense?',
      message: 'Remove “${expense.description}” from this trip?',
      confirmLabel: 'Remove',
    );
    if (!confirmed || !mounted) return;
    try {
      final removed = await store.removeExpense(expense.id);
      if (removed) {
        showExpenseSuccess(
          messenger,
          'Expense removed.',
          colorScheme: colorScheme,
        );
      }
    } catch (error) {
      showExpenseError(messenger, error, colorScheme: colorScheme);
    }
  }

  void _edit(Expense expense) {
    Navigator.pushNamed<void>(
      context,
      AppRoute.addExpense,
      arguments: ExpenseFormArgs(widget.tripId, expense.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tripId = widget.tripId;
    final trip = context.select((TripStore store) => store.byId(tripId));
    if (trip == null) {
      return const Center(child: Text('This trip could not be found.'));
    }
    final userId = context.select((AuthProvider auth) => auth.currentUid ?? '');
    final store = context.watch<ExpenseStore>();
    final expenses = store.expensesFor(tripId);
    _ensureUsers(expenses);
    final currency = trip.currencyCode;
    final spent = store.totalSpentMinor(tripId);

    return Scaffold(
      body: ListView(
        key: PageStorageKey('expenses-$tripId'),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.page,
          AppSpacing.lg,
          AppSpacing.page,
          96,
        ),
        children: [
          _SummaryCard(
            total: ExpenseFormat.money(spent, currency),
            yourShare: ExpenseFormat.money(
              store.shareOfMinor(tripId, userId),
              currency,
            ),
            youPaid: ExpenseFormat.money(
              store.paidByMinor(tripId, userId),
              currency,
            ),
            balance: ExpenseFormat.signedMoney(
              store.balanceOf(tripId, userId),
              currency,
            ),
            onSettleUp: () => Navigator.pushNamed<void>(
              context,
              AppRoute.settleUp,
              arguments: tripId,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          TripBudgetCard(trip: trip, spentMinor: spent),
          const SizedBox(height: AppSpacing.lg),
          const ExpenseSectionLabel('EXPENSES'),
          const SizedBox(height: AppSpacing.sm),
          AsyncStateView(
            isLoading: store.isLoading(tripId),
            errorMessage: store.errorMessage(tripId),
            isEmpty: expenses.isEmpty,
            emptyMessage: 'No expenses yet. Add one with +.',
            onRetry: () => store.retry(tripId),
            builder: (_) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final expense in expenses)
                  Padding(
                    key: ValueKey(expense.id),
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: _ExpenseCard(
                      expense: expense,
                      currencyCode: currency,
                      onEdit: () => _edit(expense),
                      onRemove: () => _remove(expense),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: SizedBox.square(
        dimension: 48,
        child: FloatingActionButton(
          heroTag: 'expenses-fab',
          tooltip: 'Add expense',
          onPressed: () => Navigator.pushNamed<void>(
            context,
            AppRoute.addExpense,
            arguments: ExpenseFormArgs(tripId),
          ),
          child: const Icon(Icons.add),
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.total,
    required this.yourShare,
    required this.youPaid,
    required this.balance,
    required this.onSettleUp,
  });

  final String total;
  final String yourShare;
  final String youPaid;
  final String balance;
  final VoidCallback onSettleUp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onPrimary.withValues(alpha: 0.8),
    );
    return Card(
      color: colors.primary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Total spent', style: muted),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          total,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: colors.onPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('Your share', style: muted),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          yourShare,
                          key: const Key('expenses-your-share'),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: colors.onPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            // What you paid and where that leaves you, on a lighter strip.
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: colors.onPrimary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        style: muted,
                        children: [
                          const TextSpan(text: 'You paid '),
                          TextSpan(
                            text: youPaid,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: colors.onPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Text.rich(
                    TextSpan(
                      style: muted,
                      children: [
                        const TextSpan(text: 'Balance '),
                        TextSpan(
                          text: balance,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: colors.onPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            FilledButton(
              onPressed: onSettleUp,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 40),
                backgroundColor: colors.onPrimary,
                foregroundColor: colors.primary,
              ),
              child: const Text('Settle up'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExpenseCard extends StatelessWidget {
  const _ExpenseCard({
    required this.expense,
    required this.currencyCode,
    required this.onEdit,
    required this.onRemove,
  });

  final Expense expense;
  final String currencyCode;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final split = switch (expense.splitType) {
      SplitType.equal => 'split equally (${expense.sharesMinorById.length})',
      SplitType.custom => 'custom split',
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.xs,
          AppSpacing.sm,
        ),
        child: Row(
          children: [
            _ExpenseIcon(description: expense.description),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    expense.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Paid by ${memberName(context, expense.paidByUserId)} · $split'
                    '${expense.isForeign ? ' · ${ExpenseFormat.money(expense.originalAmountMinor!, expense.originalCurrencyCode!)}' : ''}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 110),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  ExpenseFormat.money(expense.amountMinor, currencyCode),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Edit ${expense.description}',
              onPressed: onEdit,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              padding: const EdgeInsets.all(6),
              icon: const Icon(Icons.edit_outlined, size: 17),
            ),
            IconButton(
              tooltip: 'Remove ${expense.description}',
              onPressed: onRemove,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              padding: const EdgeInsets.all(6),
              icon: const Icon(Icons.close, size: 16),
            ),
          ],
        ),
      ),
    );
  }
}

/// Round icon that guesses the kind of expense from its description, so the
/// list is easier to scan. Unknown descriptions get a receipt icon.
class _ExpenseIcon extends StatelessWidget {
  const _ExpenseIcon({required this.description});

  final String description;

  static const _food = [
    'dinner',
    'lunch',
    'breakfast',
    'food',
    'restaurant',
    'cafe',
    'coffee',
    'pizza',
    'gelato',
    'drinks',
    'bar',
    'market',
    'grocer',
  ];
  static const _stay = ['hostel', 'hotel', 'airbnb', 'apartment', 'room'];
  static const _travel = [
    'train',
    'bus',
    'flight',
    'plane',
    'taxi',
    'uber',
    'metro',
    'ferry',
    'gondola',
    'ticket',
    'fuel',
    'car',
  ];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = description.toLowerCase();
    bool has(List<String> words) => words.any(text.contains);
    final (icon, background, foreground) = has(_food)
        ? (
            Icons.restaurant_outlined,
            colors.tertiaryContainer,
            colors.onTertiaryContainer,
          )
        : has(_stay)
        ? (
            Icons.hotel_outlined,
            colors.secondaryContainer,
            colors.onSecondaryContainer,
          )
        : has(_travel)
        ? (
            Icons.directions_transit_outlined,
            colors.secondaryContainer,
            colors.onSecondaryContainer,
          )
        : (
            Icons.receipt_long_outlined,
            colors.surfaceContainerHighest,
            colors.onSurfaceVariant,
          );
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, size: 20, color: foreground),
    );
  }
}
