import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/step22_routes.dart';
import '../../data/auth_provider.dart';
import '../../data/poll_store.dart';
import '../../data/trip_store.dart';
import '../../data/user_store.dart';
import '../../services/poll_service.dart';
import '../../services/service_lookup.dart';
import '../../ui/app_feedback.dart';
import '../../ui/app_theme.dart';
import '../../ui/async_state_view.dart';
import '../expenses/expenses_common.dart';
import '../trips/trip_format.dart';
import 'new_poll_screen.dart';

/// Opens the polls of [tripId].
Widget tripPollsScreen(String tripId) => TripPollsScreen(tripId: tripId);

/// Group polls of a trip, such as "Which hostel in Florence?". Every member
/// has one vote per poll and can change it until the poll is closed.
class TripPollsScreen extends StatelessWidget {
  const TripPollsScreen({super.key, required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (context) => PollStore(
        service: readServiceOr<PollService>(context, defaultPollService()),
      ),
      child: _PollsView(tripId: tripId),
    );
  }
}

class _PollsView extends StatefulWidget {
  const _PollsView({required this.tripId});

  final String tripId;

  @override
  State<_PollsView> createState() => _PollsViewState();
}

class _PollsViewState extends State<_PollsView> {
  final _busyIds = <String>{};

  String get _tripId => widget.tripId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<PollStore>().bindTrip(_tripId);
      final trip = context.read<TripStore>().byId(_tripId);
      if (trip != null) context.read<UserStore>().ensureLoaded(trip.memberIds);
    });
  }

  /// Runs [action] for [poll] while showing it as busy, then shows
  /// [success] or the error in a SnackBar.
  Future<void> _run(
    String pollId,
    Future<void> Function() action, {
    String? success,
    required String fallback,
  }) async {
    if (_busyIds.contains(pollId)) return;
    setState(() => _busyIds.add(pollId));
    final messenger = ScaffoldMessenger.of(context);
    final colors = Theme.of(context).colorScheme;
    try {
      await action();
      if (success != null) {
        showAppSnackBarOn(messenger, success, colorScheme: colors);
      }
    } catch (error) {
      showAppSnackBarOn(
        messenger,
        appErrorMessage(error, fallback: fallback),
        isError: true,
        colorScheme: colors,
      );
    } finally {
      if (mounted) setState(() => _busyIds.remove(pollId));
    }
  }

  Future<void> _create() async {
    final result = await Navigator.push<NewPollInput>(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const NewPollScreen(),
      ),
    );
    if (result == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final colors = Theme.of(context).colorScheme;
    try {
      await context.read<PollStore>().createPoll(
        tripId: _tripId,
        question: result.question,
        options: result.options,
        createdBy: context.read<AuthProvider>().currentUid ?? '',
      );
      showAppSnackBarOn(messenger, 'Poll created.', colorScheme: colors);
    } catch (error) {
      showAppSnackBarOn(
        messenger,
        appErrorMessage(error, fallback: 'Could not create the poll.'),
        isError: true,
        colorScheme: colors,
      );
    }
  }

  void _vote(TripPoll poll, String userId, int index) => _run(
    poll.id,
    () => context.read<PollStore>().vote(poll, userId, index),
    fallback: 'Could not save your vote.',
  );

  void _setClosed(TripPoll poll, bool closed) => _run(
    poll.id,
    () => context.read<PollStore>().setClosed(poll, closed),
    success: closed ? 'Poll closed.' : 'Poll reopened.',
    fallback: 'Could not update the poll.',
  );

  Future<void> _delete(TripPoll poll) async {
    final confirmed = await confirmTripAction(
      context,
      title: 'Delete poll?',
      message: 'Delete “${poll.question}” and all of its votes?',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) return;
    await _run(
      poll.id,
      () => context.read<PollStore>().removePoll(poll.id),
      success: 'Poll deleted.',
      fallback: 'Could not delete the poll.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final trip = context.select((TripStore store) => store.byId(_tripId));
    if (trip == null) {
      return const UnavailableScreen(message: 'This trip could not be found.');
    }
    final userId = context.select((AuthProvider auth) => auth.currentUid ?? '');
    final store = context.watch<PollStore>();

    return Scaffold(
      appBar: AppBar(title: const Text('Polls')),
      floatingActionButton: FloatingActionButton(
        heroTag: 'polls-fab',
        tooltip: 'New poll',
        onPressed: _create,
        child: const Icon(Icons.add),
      ),
      body: SafeArea(
        child: AsyncStateView(
          isLoading: store.isLoading,
          errorMessage: store.errorMessage,
          isEmpty: store.polls.isEmpty,
          emptyIcon: Icons.how_to_vote_outlined,
          emptyTitle: 'No polls yet',
          emptyMessage:
              'Ask the group, like which hostel to book or which day to '
              'leave.',
          emptyActionLabel: 'New poll',
          onEmptyAction: _create,
          onRetry: store.retry,
          builder: (context) => ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.lg,
              AppSpacing.page,
              96,
            ),
            children: [
              for (final poll in store.polls)
                Padding(
                  key: ValueKey(poll.id),
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: _PollCard(
                    poll: poll,
                    userId: userId,
                    memberCount: trip.memberIds.length,
                    busy: _busyIds.contains(poll.id),
                    onVote: (index) => _vote(poll, userId, index),
                    onSetClosed: (closed) => _setClosed(poll, closed),
                    onDelete: () => _delete(poll),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PollCard extends StatelessWidget {
  const _PollCard({
    required this.poll,
    required this.userId,
    required this.memberCount,
    required this.busy,
    required this.onVote,
    required this.onSetClosed,
    required this.onDelete,
  });

  final TripPoll poll;
  final String userId;
  final int memberCount;
  final bool busy;
  final ValueChanged<int> onVote;
  final ValueChanged<bool> onSetClosed;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final counts = poll.voteCounts;
    final leading = poll.leadingOptions;
    final isMine = poll.createdBy == userId;
    final status = poll.closed
        ? 'Closed · ${poll.totalVotes} votes'
        : '${poll.totalVotes} of $memberCount voted';

    return Card(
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          poll.question,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Asked by ${memberName(context, poll.createdBy)} · '
                          '$status',
                          key: Key('poll-status-${poll.id}'),
                          style: muted,
                        ),
                      ],
                    ),
                  ),
                ),
                if (isMine)
                  PopupMenuButton<void>(
                    tooltip: 'Poll options',
                    enabled: !busy,
                    itemBuilder: (_) => [
                      PopupMenuItem<void>(
                        onTap: () => onSetClosed(!poll.closed),
                        child: Text(poll.closed ? 'Reopen poll' : 'Close poll'),
                      ),
                      PopupMenuItem<void>(
                        onTap: onDelete,
                        child: const Text('Delete poll'),
                      ),
                    ],
                  )
                else
                  const SizedBox(height: 40),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            for (var i = 0; i < poll.options.length; i++)
              Padding(
                padding: const EdgeInsets.only(
                  right: AppSpacing.sm,
                  bottom: AppSpacing.xs,
                ),
                child: _OptionRow(
                  key: Key('poll-option-${poll.id}-$i'),
                  label: poll.options[i],
                  votes: counts[i],
                  share: poll.totalVotes == 0 ? 0 : counts[i] / poll.totalVotes,
                  voters: [
                    for (final id in poll.votersFor(i)) memberName(context, id),
                  ],
                  chosen: poll.voteOf(userId) == i,
                  winner: poll.closed && leading.contains(i),
                  onTap: poll.closed || busy ? null : () => onVote(i),
                ),
              ),
            if (!poll.closed)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  poll.voteOf(userId) == null
                      ? 'Tap an option to vote.'
                      : 'Tap your choice again to take your vote back.',
                  style: muted,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    super.key,
    required this.label,
    required this.votes,
    required this.share,
    required this.voters,
    required this.chosen,
    required this.winner,
    required this.onTap,
  });

  final String label;
  final int votes;
  final double share;
  final List<String> voters;
  final bool chosen;
  final bool winner;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final highlight = chosen || winner;
    final percent = (share * 100).round();

    return Semantics(
      button: onTap != null,
      selected: chosen,
      label: '$label, $votes ${votes == 1 ? 'vote' : 'votes'}',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: highlight ? colors.primary : colors.outlineVariant,
                width: highlight ? 1.5 : 1,
              ),
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: share,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.primaryContainer.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(7),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  child: Row(
                    children: [
                      if (winner) ...[
                        Icon(
                          Icons.emoji_events_outlined,
                          size: 18,
                          color: colors.primary,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                      ] else if (chosen) ...[
                        Icon(
                          Icons.check_circle,
                          size: 18,
                          color: colors.primary,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              label,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                fontWeight: highlight ? FontWeight.w600 : null,
                              ),
                            ),
                            if (voters.isNotEmpty)
                              Text(
                                voters.join(', '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Text(
                        '$percent%',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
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
