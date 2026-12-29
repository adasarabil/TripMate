import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/step22_routes.dart';
import '../../data/expense_store.dart' show ExpenseStore;
import '../../data/group_store.dart';
import '../../data/trip_store.dart';
import '../../data/user_store.dart';
import '../../models/models.dart';
import '../../ui/app_theme.dart';
import '../../ui/async_state_view.dart';
import 'expenses_common.dart';
import 'settlement_summary.dart';

/// 14 · Settle Up: the fewest "X pays Y" transfers and each net balance.
class SettleUpScreen extends StatefulWidget {
  const SettleUpScreen({super.key, required this.tripId});

  final String tripId;

  @override
  State<SettleUpScreen> createState() => _SettleUpScreenState();
}

class _SettleUpScreenState extends State<SettleUpScreen> {
  final Set<String> _requestedUserIds = {};
  String? _markingKey;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(covariant SettleUpScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tripId != widget.tripId) _bind();
  }

  void _bind() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<ExpenseStore>().bindTrip(widget.tripId);
    });
  }

  void _ensureUsers(Iterable<String> userIds) {
    final userStore = context.read<UserStore>();
    final missing = <String>[
      for (final id in userIds)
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

  Future<void> _markPaid(Settlement transfer) async {
    if (_markingKey != null) return;
    setState(() => _markingKey = transfer.key);
    final store = context.read<ExpenseStore>();
    final messenger = ScaffoldMessenger.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    try {
      await store.markPaid(widget.tripId, transfer);
      showExpenseSuccess(
        messenger,
        'Transfer marked as paid.',
        colorScheme: colorScheme,
      );
    } catch (error) {
      showExpenseError(messenger, error, colorScheme: colorScheme);
    } finally {
      if (mounted) setState(() => _markingKey = null);
    }
  }

  /// Opens the share sheet with who pays whom. Without a share sheet (for
  /// example on desktop) the text is copied instead.
  Future<void> _shareSummary(Trip trip) async {
    final store = context.read<ExpenseStore>();
    final messenger = ScaffoldMessenger.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final box = context.findRenderObject() as RenderBox?;
    final text = buildSettlementSummary(
      tripTitle: trip.title,
      currencyCode: trip.currencyCode,
      totalSpentMinor: store.totalSpentMinor(trip.id),
      transfers: store.settlementsFor(trip.id),
      isPaid: (transfer) => store.isPaid(trip.id, transfer),
      nameOf: (id) => memberName(context, id, listen: false),
    );
    var shared = false;
    try {
      final result = await SharePlus.instance.share(
        ShareParams(
          text: text,
          subject: '${trip.title}: settle up',
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
      shared = result.status != ShareResultStatus.unavailable;
    } catch (_) {
      shared = false;
    }
    if (shared) return;
    try {
      await Clipboard.setData(ClipboardData(text: text));
      showExpenseSuccess(
        messenger,
        'Summary copied. Paste it in your group chat.',
        colorScheme: colorScheme,
      );
    } catch (error) {
      showExpenseError(messenger, error, colorScheme: colorScheme);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tripId = widget.tripId;
    final tripStore = context.watch<TripStore>();
    final trip = tripStore.byId(tripId);
    if (trip == null) {
      if (tripStore.isLoading || tripStore.errorMessage != null) {
        return Scaffold(
          appBar: AppBar(title: const Text('Settle Up')),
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
    final group = context.watch<GroupStore>().byId(trip.groupId);
    final store = context.watch<ExpenseStore>();
    final expenses = store.expensesFor(tripId);
    final transfers = store.settlementsFor(tripId);
    final balances =
        store
            .balancesFor(tripId, memberIds: group?.memberIds ?? trip.memberIds)
            .entries
            .toList()
          ..sort((a, b) {
            final byValue = b.value.compareTo(a.value);
            return byValue != 0 ? byValue : a.key.compareTo(b.key);
          });
    _ensureUsers([
      for (final transfer in transfers) ...[
        transfer.fromUserId,
        transfer.toUserId,
      ],
      for (final entry in balances) entry.key,
    ]);
    final allPaid =
        transfers.isNotEmpty && transfers.every((t) => store.isPaid(tripId, t));
    final currency = trip.currencyCode;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    final loaded =
        !store.isLoading(tripId) && store.errorMessage(tripId) == null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settle Up'),
        actions: [
          IconButton(
            tooltip: 'Share summary',
            onPressed: loaded ? () => _shareSummary(trip) : null,
            icon: const Icon(Icons.share_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: AsyncStateView(
          isLoading: store.isLoading(tripId),
          errorMessage: store.errorMessage(tripId),
          isEmpty:
              (store.isLoading(tripId) || store.errorMessage(tripId) != null) &&
              expenses.isEmpty,
          emptyMessage: 'No expenses yet, so nobody owes anything.',
          onRetry: () => store.retry(tripId),
          builder: (_) => ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.lg,
              AppSpacing.page,
              AppSpacing.xxl,
            ),
            children: [
              Text(
                'Fewest transfers to settle all expenses of this trip.',
                style: muted,
              ),
              const SizedBox(height: AppSpacing.md),
              const ExpenseSectionLabel('WHO OWES WHOM'),
              const SizedBox(height: AppSpacing.sm),
              if (transfers.isEmpty)
                Text(
                  balances.isEmpty
                      ? 'No expenses yet, so nobody owes anything.'
                      : 'Everyone is settled up.',
                  style: muted,
                )
              else ...[
                for (final transfer in transfers)
                  Padding(
                    key: ValueKey(transfer.key),
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: _TransferCard(
                      transfer: transfer,
                      currencyCode: currency,
                      paid: store.isPaid(tripId, transfer),
                      isMarking: _markingKey == transfer.key,
                      onPaid: () => _markPaid(transfer),
                    ),
                  ),
                if (allPaid)
                  Text('All transfers are marked as paid.', style: muted),
              ],
              const SizedBox(height: AppSpacing.lg),
              const ExpenseSectionLabel('BALANCES'),
              const SizedBox(height: AppSpacing.sm),
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  child: Column(
                    children: [
                      for (final entry in balances)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpacing.xs,
                          ),
                          child: Row(
                            children: [
                              MemberAvatar(entry.key),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Text(
                                  memberName(context, entry.key),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Text(
                                ExpenseFormat.signedMoney(
                                  entry.value,
                                  currency,
                                ),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  // Owed money in indigo, debts in pink.
                                  color: entry.value > 0
                                      ? theme.colorScheme.primary
                                      : entry.value < 0
                                      ? theme.colorScheme.tertiary
                                      : theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (transfers.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Balances show the original split. Marking a transfer as '
                  'paid does not change them.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TransferCard extends StatelessWidget {
  const _TransferCard({
    required this.transfer,
    required this.currencyCode,
    required this.paid,
    required this.isMarking,
    required this.onPaid,
  });

  final Settlement transfer;
  final String currencyCode;
  final bool paid;
  final bool isMarking;
  final VoidCallback onPaid;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final from = memberName(context, transfer.fromUserId);
    final to = memberName(context, transfer.toUserId);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: [
            MemberAvatar(transfer.fromUserId),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                '$from → $to',
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  decoration: paid ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            // A big amount gets a smaller font instead of pushing the Paid
            // button off a small screen. It is never cut off.
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 112),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  ExpenseFormat.money(transfer.amountMinor, currencyCode),
                  maxLines: 1,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            if (paid)
              Semantics(
                label: '$from paid $to',
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                  child: Icon(Icons.check_circle_outline, size: 22),
                ),
              )
            else
              OutlinedButton(
                onPressed: isMarking ? null : onPaid,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                ),
                child: isMarking
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text('Paid', semanticsLabel: 'Mark $from → $to as paid'),
              ),
          ],
        ),
      ),
    );
  }
}
