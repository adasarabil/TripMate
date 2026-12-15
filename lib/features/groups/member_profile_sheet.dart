import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/step22_routes.dart';
import '../../data/auth_provider.dart';
import '../../data/expense_store.dart';
import '../../data/group_store.dart';
import '../../data/trip_store.dart';
import '../../data/user_store.dart';
import '../../models/models.dart';
import '../../ui/app_theme.dart';
import '../trips/trip_format.dart';

/// What the owner chose on a member's card.
enum MemberAction { makeOwner, remove }

/// What [memberId] and [currentUserId] still owe each other on [tripId],
/// from the unpaid transfers Settle Up suggests. Positive means the member
/// owes the current user; negative means the other way round.
int netWithMember(
  ExpenseStore expenses,
  String tripId, {
  required String currentUserId,
  required String memberId,
}) {
  var net = 0;
  for (final transfer in expenses.settlementsFor(tripId)) {
    if (expenses.isPaid(tripId, transfer)) continue;
    if (transfer.fromUserId == memberId && transfer.toUserId == currentUserId) {
      net += transfer.amountMinor;
    } else if (transfer.fromUserId == currentUserId &&
        transfer.toUserId == memberId) {
      net -= transfer.amountMinor;
    }
  }
  return net;
}

/// Bottom sheet about one member of a group: name, username, role, the
/// group's trips they are on and, for other members, who owes whom on each.
/// The owner also gets Make owner and Remove; the sheet pops with the
/// chosen [MemberAction] and Group Detail carries it out.
class MemberProfileSheet extends StatefulWidget {
  const MemberProfileSheet({
    super.key,
    required this.groupId,
    required this.userId,
  });

  final String groupId;
  final String userId;

  @override
  State<MemberProfileSheet> createState() => _MemberProfileSheetState();
}

class _MemberProfileSheetState extends State<MemberProfileSheet> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<UserStore>().ensureLoaded([widget.userId]);
      final expenses = context.read<ExpenseStore>();
      for (final trip in _sharedTrips(context.read<TripStore>())) {
        expenses.bindTrip(trip.id);
      }
    });
  }

  List<Trip> _sharedTrips(TripStore trips) => [
    for (final trip in trips.trips)
      if (trip.groupId == widget.groupId &&
          trip.memberIds.contains(widget.userId))
        trip,
  ];

  void _openTrip(String tripId) {
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.pushNamed<void>(AppRoute.tripDetail, arguments: tripId);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final group = context.watch<GroupStore>().byId(widget.groupId);
    final users = context.watch<UserStore>();
    final trips = _sharedTrips(context.watch<TripStore>());
    final expenses = context.watch<ExpenseStore>();
    final currentUserId = context.select(
      (AuthProvider auth) => auth.currentUid,
    );

    if (group == null) {
      return const SafeArea(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.page),
          child: Text('This group is no longer available.'),
        ),
      );
    }

    final user = users.byId(widget.userId);
    final firstName = users.firstNameOf(widget.userId);
    final name = user?.displayName ?? firstName;
    final isYou = widget.userId == currentUserId;
    final isOwner = widget.userId == group.ownerId;
    final hasLeft = group.hiddenByUserIds.contains(widget.userId);
    final viewerIsOwner =
        currentUserId != null && group.ownerId == currentUserId;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final section = theme.textTheme.labelMedium?.copyWith(
      fontWeight: FontWeight.w700,
    );

    String? balanceText(Trip trip) {
      if (isYou || currentUserId == null) return null;
      if (expenses.errorMessage(trip.id) != null) return null;
      if (expenses.isLoading(trip.id)) return 'Loading balance...';
      final net = netWithMember(
        expenses,
        trip.id,
        currentUserId: currentUserId,
        memberId: widget.userId,
      );
      final amount = TripFormat.money(net.abs(), trip.currencyCode);
      if (net > 0) return '$firstName owes you $amount';
      if (net < 0) return 'You owe $firstName $amount';
      return 'Settled up';
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.page,
          0,
          AppSpacing.page,
          AppSpacing.page,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  foregroundColor: theme.colorScheme.onSurface,
                  child: Text(
                    name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: theme.textTheme.titleLarge,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (user != null && user.username.isNotEmpty)
                        Text('@${user.username}', style: muted),
                    ],
                  ),
                ),
              ],
            ),
            if (isOwner || isYou || hasLeft) ...[
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  if (isOwner) const _Badge('Owner'),
                  if (isYou) const _Badge('You'),
                  if (hasLeft) const _Badge('Left the group'),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            Text(
              isYou ? 'YOUR TRIPS IN THIS GROUP' : 'TRIPS TOGETHER',
              style: section,
            ),
            const SizedBox(height: AppSpacing.xs),
            if (trips.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Text('No trips in this group yet.', style: muted),
              )
            else
              for (final trip in trips)
                ListTile(
                  key: ValueKey('member-trip-${trip.id}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(trip.title),
                  subtitle: Text(
                    [
                      TripFormat.dateRange(trip.start, trip.end),
                      ?balanceText(trip),
                    ].join(' · '),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _openTrip(trip.id),
                ),
            if (viewerIsOwner && !isYou) ...[
              const SizedBox(height: AppSpacing.lg),
              if (!hasLeft)
                FilledButton.icon(
                  onPressed: () =>
                      Navigator.pop(context, MemberAction.makeOwner),
                  icon: const Icon(Icons.workspace_premium_outlined, size: 18),
                  label: const Text('Make owner'),
                ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(context, MemberAction.remove),
                icon: const Icon(Icons.person_remove_outlined, size: 18),
                label: const Text('Remove from group'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(label, style: theme.textTheme.labelMedium),
    );
  }
}
