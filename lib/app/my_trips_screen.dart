import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../ui/item_menu.dart';
import '../data/auth_provider.dart';
import '../data/group_store.dart';
import '../data/settings_provider.dart';
import '../data/trip_store.dart';
import '../data/user_store.dart';
import '../features/notifications/notification_bell.dart';
import '../models/models.dart';
import '../ui/app_theme.dart';
import '../ui/pressable_card.dart';
import '../ui/list_skeleton.dart';
import '../ui/trip_cover.dart';
import '../ui/async_state_view.dart';
import '../ui/person_avatar.dart';
import 'step22_routes.dart';
import 'trip_actions.dart';

class MyTripsScreen extends StatefulWidget {
  const MyTripsScreen({super.key});

  @override
  State<MyTripsScreen> createState() => _MyTripsScreenState();
}

class _MyTripsScreenState extends State<MyTripsScreen> {
  var _openingCreateTrip = false;

  Future<void> _createTrip() async {
    if (_openingCreateTrip) return;
    _openingCreateTrip = true;
    try {
      final tripId = await Navigator.pushNamed<String>(
        context,
        AppRoute.createTrip,
      );
      if (!mounted || tripId == null) return;
      if (context.read<TripStore>().byId(tripId) == null) return;
      await Navigator.pushNamed<void>(
        context,
        AppRoute.tripDetail,
        arguments: tripId,
      );
    } finally {
      _openingCreateTrip = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.select((AuthProvider auth) => auth.currentUser);
    final firstName = user?.firstName;
    final store = context.watch<TripStore>();
    final groups = context.watch<GroupStore>();
    final upcoming = <Trip>[];
    final past = <Trip>[];
    for (final trip in store.trips) {
      final end = DateUtils.dateOnly(trip.end);
      (end.isBefore(store.today) ? past : upcoming).add(trip);
    }
    final count = upcoming.length;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Trips'),
        actions: [
          const NotificationBell(),
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: IconButton(
              tooltip: 'Open Profile',
              onPressed: () => context.read<SettingsProvider>().selectTab(
                AppMainTab.profile,
              ),
              icon: PersonAvatar(
                seed: user?.id ?? '',
                label: user?.initial ?? '?',
                radius: 15,
              ),
            ),
          ),
        ],
      ),
      body: AsyncStateView(
        loadingPlaceholder: const Padding(
          padding: EdgeInsets.all(AppSpacing.page),
          child: ListSkeleton(),
        ),
        isLoading: store.isLoading,
        errorMessage: store.errorMessage,
        isEmpty: store.trips.isEmpty,
        emptyIcon: Icons.luggage_outlined,
        emptyTitle: 'No trips yet',
        emptyMessage: 'No trips yet. Tap + to create your first trip.',
        emptyActionLabel: 'Create trip',
        onEmptyAction: _createTrip,
        onRetry: store.retryTrips,
        builder: (context) => ListView(
          key: const PageStorageKey('my-trips-list'),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.lg,
            AppSpacing.page,
            88,
          ),
          children: [
            Text(
              firstName == null ? 'Hi!' : 'Hi, $firstName!',
              style: theme.textTheme.headlineSmall?.copyWith(fontSize: 24),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '$count upcoming ${count == 1 ? 'trip' : 'trips'}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            if (upcoming.isNotEmpty)
              _FeaturedTrip(
                trip: upcoming.first,
                today: store.today,
                members:
                    groups.byId(upcoming.first.groupId)?.memberIds ??
                    upcoming.first.memberIds,
              ),
            for (final trip in upcoming.skip(1))
              _TripCard(
                key: ValueKey(trip.id),
                trip: trip,
                memberCount: groups.byId(trip.groupId)?.memberIds.length,
                isPast: false,
              ),
            if (past.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                'PAST TRIPS',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              for (final trip in past)
                _TripCard(
                  key: ValueKey(trip.id),
                  trip: trip,
                  memberCount: groups.byId(trip.groupId)?.memberIds.length,
                  isPast: true,
                ),
            ],
          ],
        ),
      ),
      floatingActionButton: SizedBox.square(
        dimension: 48,
        child: FloatingActionButton(
          tooltip: 'Create trip',
          onPressed: _createTrip,
          child: const Icon(Icons.add),
        ),
      ),
    );
  }
}

class _TripCard extends StatelessWidget {
  const _TripCard({
    super.key,
    required this.trip,
    required this.memberCount,
    required this.isPast,
  });

  final Trip trip;
  final int? memberCount;
  final bool isPast;

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static String dateLabel(Trip trip, {bool isPast = false}) {
    final start = trip.start;
    final end = trip.end;
    final startMonth = _months[start.month - 1];
    final endMonth = _months[end.month - 1];
    if (start.year != end.year) {
      return '${start.day} $startMonth ${start.year}–${end.day} $endMonth ${end.year}';
    }
    if (start.month != end.month) {
      return '${start.day} $startMonth–${end.day} $endMonth';
    }
    if (isPast) return startMonth;
    if (start.day == end.day) return '${start.day} $startMonth';
    return '${start.day}–${end.day} $startMonth';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meta = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final count = memberCount;
    final details = count == null
        ? dateLabel(trip, isPast: isPast)
        : '${dateLabel(trip, isPast: isPast)} · $count ${count == 1 ? 'member' : 'members'}';
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: PressableCard(
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                button: true,
                child: InkWell(
                  onTap: () => Navigator.pushNamed<void>(
                    context,
                    AppRoute.tripDetail,
                    arguments: trip.id,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(
                      children: [
                        SizedBox.square(
                          dimension: isPast ? 44 : 58,
                          child: TripCover(
                            seed: trip.id,
                            asset: trip.coverAsset,
                            imageUrl: trip.imageUrl,
                            icon: trip.stops.length > 1
                                ? Icons.route_rounded
                                : Icons.place_outlined,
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
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (trip.stops.isNotEmpty)
                                Text(
                                  trip.stops
                                      .map((stop) => stop.name)
                                      .join(' → '),
                                  style: meta,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              Text(details, style: meta),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            ItemMenu(
              name: trip.title,
              onRemove: () => confirmTripRemoval(context, trip),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeaturedTrip extends StatelessWidget {
  const _FeaturedTrip({
    required this.trip,
    required this.today,
    required this.members,
  });

  final Trip trip;
  final DateTime today;
  final List<String> members;

  String get _countdown {
    // Compare calendar dates across daylight saving changes.
    DateTime day(DateTime d) => DateTime.utc(d.year, d.month, d.day);
    final days = day(trip.start).difference(day(today)).inDays;
    return switch (days) {
      < 0 => 'In progress',
      0 => 'Starts today',
      1 => 'Starts tomorrow',
      _ => '$days days left',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final users = context.watch<UserStore>();
    final count = members.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: PressableCard(
        child: Stack(
          children: [
            Positioned.fill(child: TripPhoto(trip: trip)),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x34111229),
                      Color(0x22111229),
                      Color(0xEE101128),
                    ],
                    stops: [0, 0.22, 1],
                  ),
                ),
              ),
            ),
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () => Navigator.pushNamed<void>(
                  context,
                  AppRoute.tripDetail,
                  arguments: trip.id,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 12, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: DecoratedBox(
                              decoration: const ShapeDecoration(
                                color: Colors.white,
                                shape: StadiumBorder(),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 7,
                                ),
                                child: Text(
                                  _countdown,
                                  style: const TextStyle(
                                    color: AppColors.indigo,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          DecoratedBox(
                            decoration: const BoxDecoration(
                              color: Colors.black38,
                              shape: BoxShape.circle,
                            ),
                            child: ItemMenu(
                              name: trip.title,
                              iconColor: Colors.white,
                              onRemove: () => confirmTripRemoval(context, trip),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 54),
                      Text(
                        trip.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (trip.stops.isNotEmpty)
                        Text(
                          trip.stops.map((stop) => stop.name).join(' → '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${_TripCard.dateLabel(trip)} · $count ${count == 1 ? 'member' : 'members'}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          if (members.isNotEmpty)
                            ExcludeSemantics(
                              child: Stack(
                                children: [
                                  for (final (i, id) in members.take(4).indexed)
                                    Padding(
                                      padding: EdgeInsets.only(left: i * 19.0),
                                      child: CircleAvatar(
                                        radius: 13,
                                        backgroundColor: Colors.white,
                                        child: PersonAvatar(
                                          seed: id,
                                          label: users.byId(id)?.initial ?? '?',
                                          radius: 11.5,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
