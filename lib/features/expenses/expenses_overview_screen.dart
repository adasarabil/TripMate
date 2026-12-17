import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/step22_routes.dart';
import '../../data/auth_provider.dart';
import '../../data/expense_store.dart' show ExpenseStore;
import '../../data/trip_store.dart';
import '../../models/models.dart';
import '../../ui/app_theme.dart';
import '../../ui/async_state_view.dart';
import '../../ui/list_skeleton.dart';
import '../../ui/pressable_card.dart';
import '../../ui/trip_cover.dart';
import 'expenses_common.dart';

/// Bottom tab with the signed-in user's money across all their trips:
/// what they owe and are owed in total, then each trip's share and balance.
class ExpensesOverviewScreen extends StatefulWidget {
  const ExpensesOverviewScreen({super.key});

  @override
  State<ExpensesOverviewScreen> createState() => _ExpensesOverviewScreenState();
}

class _ExpensesOverviewScreenState extends State<ExpensesOverviewScreen> {
  final _bound = <String>{};

  /// Starts loading the expenses of trips that are not loaded yet. Runs after
  /// the frame so the store is not changed during build.
  void _bindTrips(List<Trip> trips) {
    final missing = [
      for (final trip in trips)
        if (!_bound.contains(trip.id)) trip.id,
    ];
    if (missing.isEmpty) return;
    _bound.addAll(missing);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final store = context.read<ExpenseStore>();
      for (final id in missing) {
        store.bindTrip(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tripStore = context.watch<TripStore>();
    final trips = tripStore.trips;
    _bindTrips(trips);
    final store = context.watch<ExpenseStore>();
    final userId = context.select((AuthProvider auth) => auth.currentUid ?? '');

    // Totals are kept per currency, because trips can use different ones.
    final owe = <String, int>{};
    final owed = <String, int>{};
    for (final trip in trips) {
      final balance = store.balanceOf(trip.id, userId);
      final currency = trip.currencyCode;
      if (balance < 0) {
        owe.update(currency, (v) => v - balance, ifAbsent: () => -balance);
      } else if (balance > 0) {
        owed.update(currency, (v) => v + balance, ifAbsent: () => balance);
      }
    }
    String totals(Map<String, int> byCurrency) => byCurrency.isEmpty
        ? ExpenseFormat.money(
            0,
            trips.isEmpty ? 'EUR' : trips.first.currencyCode,
          )
        : [
            for (final entry in byCurrency.entries)
              ExpenseFormat.money(entry.value, entry.key),
          ].join(' · ');

    return Scaffold(
      appBar: AppBar(title: const Text('Expenses')),
      body: AsyncStateView(
        loadingPlaceholder: const Padding(
          padding: EdgeInsets.all(AppSpacing.page),
          child: ListSkeleton(),
        ),
        isLoading: tripStore.isLoading,
        errorMessage: tripStore.errorMessage,
        isEmpty: trips.isEmpty,
        emptyIcon: Icons.account_balance_wallet_outlined,
        emptyTitle: 'No expenses yet',
        emptyMessage: 'Create a trip to start sharing expenses.',
        onRetry: tripStore.retryTrips,
        builder: (_) => ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.lg,
            AppSpacing.page,
            AppSpacing.xxl,
          ),
          children: [
            _TotalsCard(owe: totals(owe), owed: totals(owed)),
            const SizedBox(height: AppSpacing.lg),
            const ExpenseSectionLabel('BY TRIP'),
            const SizedBox(height: AppSpacing.sm),
            for (final trip in trips)
              _TripMoneyCard(
                key: ValueKey('money-${trip.id}'),
                trip: trip,
                isLoading: store.isLoading(trip.id),
                share: ExpenseFormat.money(
                  store.shareOfMinor(trip.id, userId),
                  trip.currencyCode,
                ),
                balanceMinor: store.balanceOf(trip.id, userId),
              ),
            Text(
              'Totals are shown per currency. Open a trip to settle up.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TotalsCard extends StatelessWidget {
  const _TotalsCard({required this.owe, required this.owed});

  final String owe;
  final String owed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    Widget column(String title, String amount, Key key, CrossAxisAlignment a) {
      final color = a == CrossAxisAlignment.start
          ? colors.tertiary
          : colors.primary;
      return Column(
        crossAxisAlignment: a,
        spacing: 4,
        children: [
          Text(
            title,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              amount,
              key: key,
              style: theme.textTheme.headlineSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Row(
          children: [
            Expanded(
              child: column(
                'You owe',
                owe,
                const Key('overview-owe'),
                CrossAxisAlignment.start,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: column(
                "You're owed",
                owed,
                const Key('overview-owed'),
                CrossAxisAlignment.end,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TripMoneyCard extends StatelessWidget {
  const _TripMoneyCard({
    super.key,
    required this.trip,
    required this.isLoading,
    required this.share,
    required this.balanceMinor,
  });

  final Trip trip;
  final bool isLoading;
  final String share;
  final int balanceMinor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final balanceColor = balanceMinor > 0
        ? colors.primary
        : balanceMinor < 0
        ? colors.tertiary
        : colors.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: PressableCard(
        child: InkWell(
          onTap: () => Navigator.pushNamed<void>(
            context,
            AppRoute.tripExpenses,
            arguments: trip.id,
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 44,
                  child: TripCover(
                    seed: trip.id,
                    asset: trip.coverAsset,
                    imageUrl: trip.imageUrl,
                    radius: 12,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trip.title,
                        style: theme.textTheme.titleSmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        isLoading ? 'Loading…' : 'Your share $share',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isLoading)
                  Text(
                    ExpenseFormat.signedMoney(balanceMinor, trip.currencyCode),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: balanceColor,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
