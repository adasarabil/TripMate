import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../ui/item_menu.dart';
import '../../app/step22_routes.dart';
import '../../data/trip_store.dart' show TripStore;
import '../../models/models.dart';
import '../../ui/app_theme.dart';
import '../../ui/async_state_view.dart';
import '../checklist/trip_checklist_screen.dart' as checklist;
import '../polls/trip_polls_screen.dart' as polls;
import 'trip_calendar.dart';
import 'trip_feedback.dart';
import 'trip_format.dart';
import 'trip_map_screen.dart';
import 'trip_weather_screen.dart';

/// 06 · Trip Detail – Route. Body only; the shared shell owns the app bar.
class RouteTab extends StatelessWidget {
  const RouteTab({super.key, required this.tripId});

  final String tripId;

  void _addCity(BuildContext context) => Navigator.pushNamed<void>(
    context,
    AppRoute.editCityStop,
    arguments: CityEditArgs(tripId),
  );

  // onReorderItem already reports the final index of the moved stop.
  // The store shows the new order at once and puts the old one back if
  // saving fails.
  Future<void> _onReorder(
    BuildContext context,
    int oldIndex,
    int newIndex,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    try {
      await context.read<TripStore>().moveStop(tripId, oldIndex, newIndex);
    } catch (error) {
      showTripError(messenger, error, colorScheme: colorScheme);
    }
  }

  void _openMap(BuildContext context) => Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => TripMapScreen(tripId: tripId)),
  );

  void _openWeather(BuildContext context) => Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => TripWeatherScreen(tripId: tripId)),
  );

  Future<void> _exportCalendar(BuildContext context) async {
    final store = context.read<TripStore>();
    final trip = store.byId(tripId);
    if (trip == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final box = context.findRenderObject() as RenderBox?;
    String? message;
    try {
      final shared = await shareTripCalendar(
        trip,
        store.legsOf(tripId),
        origin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      );
      if (!shared) message = 'Sharing is not available on this device.';
    } catch (_) {
      message = 'Could not share the calendar file. Please try again.';
    }
    if (message != null && messenger.mounted) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<TripStore>();
    final trip = store.byId(tripId);
    if (trip == null) {
      return AsyncStateView(
        isLoading: store.isLoading,
        errorMessage: store.errorMessage,
        isEmpty: true,
        emptyMessage: 'This trip could not be found.',
        onRetry: store.retryTrips,
        builder: (_) => const SizedBox.shrink(),
      );
    }
    final legs = store.legsOf(tripId);
    final summary = store.routeSummary(tripId);
    final routeError = store.errorMessage ?? store.transportError(tripId);

    final addCity = Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: OutlinedButton.icon(
        onPressed: () => _addCity(context),
        icon: const Icon(Icons.add),
        label: const Text('Add city'),
      ),
    );

    return AsyncStateView(
      isLoading: store.isLoading && trip.stops.isEmpty,
      errorMessage: routeError,
      isEmpty: false,
      emptyMessage: '',
      onRetry: () {
        if (store.errorMessage != null) {
          store.retryTrips();
        } else {
          store.retryTransport(tripId);
        }
      },
      builder: (context) {
        if (trip.stops.isEmpty) {
          return ListView(
            padding: const EdgeInsets.all(AppSpacing.page),
            children: [
              _RouteSummary(trip: trip, summary: summary),
              const SizedBox(height: AppSpacing.xxl),
              Icon(
                Icons.alt_route,
                size: 40,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'No cities yet',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: AppSpacing.xs),
              const Text(
                'Add the first city of your route to start planning.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.lg),
              addCity,
            ],
          );
        }

        final isLoadingTransport =
            trip.stops.length >= 2 && store.isTransportLoading(tripId);
        return ReorderableListView.builder(
          key: PageStorageKey('route-$tripId'),
          buildDefaultDragHandles: false,
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.lg,
            AppSpacing.page,
            AppSpacing.xxl,
          ),
          header: Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isLoadingTransport) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: AppSpacing.sm),
                ],
                _RouteSummary(
                  trip: trip,
                  summary: summary,
                  onOpenMap: () => _openMap(context),
                  onOpenWeather: () => _openWeather(context),
                  onExportCalendar: _exportCalendar,
                ),
              ],
            ),
          ),
          footer: addCity,
          itemCount: trip.stops.length,
          onReorderItem: (oldIndex, newIndex) =>
              _onReorder(context, oldIndex, newIndex),
          itemBuilder: (context, index) {
            final stop = trip.stops[index];
            return _StopItem(
              key: ValueKey(stop.id),
              trip: trip,
              stop: stop,
              index: index,
              leg: index < legs.length ? legs[index] : null,
            );
          },
        );
      },
    );
  }
}

class _RouteSummary extends StatelessWidget {
  const _RouteSummary({
    required this.trip,
    required this.summary,
    this.onOpenMap,
    this.onOpenWeather,
    this.onExportCalendar,
  });

  final Trip trip;
  final RouteCostSummary summary;

  /// Shown as icon buttons once the route has cities.
  final VoidCallback? onOpenMap;
  final VoidCallback? onOpenWeather;
  final Future<void> Function(BuildContext buttonContext)? onExportCalendar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = trip.stops.length;
    final meta = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final String total;
    if (summary.legCount == 0) {
      total = 'No transport legs yet';
    } else if (summary.isComplete) {
      total = TripFormat.money(summary.totalMinor, trip.currencyCode);
    } else if (summary.missingLegCount == summary.legCount) {
      total = 'Incomplete · no options yet';
    } else {
      final missing = summary.missingLegCount;
      total =
          '${TripFormat.money(summary.totalMinor, trip.currencyCode)} so far · '
          '$missing ${missing == 1 ? 'leg' : 'legs'} missing';
    }
    return Card(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$count ${count == 1 ? 'city' : 'cities'} · '
                    '${TripFormat.dateRange(trip.start, trip.end)}',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text.rich(
              key: const Key('route-total'),
              TextSpan(
                children: [
                  const TextSpan(text: 'Cheapest transport total: '),
                  TextSpan(
                    text: total,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              style: meta,
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                if (onOpenMap case final open?)
                  _Shortcut(
                    key: const Key('route-open-map'),
                    label: 'Map',
                    tooltip: 'Show route on map',
                    icon: Icons.map_outlined,
                    onTap: open,
                  ),
                if (onOpenWeather case final open?)
                  _Shortcut(
                    key: const Key('route-open-weather'),
                    label: 'Weather',
                    tooltip: 'Weather for each city',
                    icon: Icons.wb_sunny_outlined,
                    onTap: open,
                  ),
                if (onExportCalendar case final export?)
                  Builder(
                    builder: (buttonContext) => _Shortcut(
                      key: const Key('route-export-calendar'),
                      label: 'Calendar',
                      tooltip: 'Add trip to calendar',
                      icon: Icons.event_outlined,
                      onTap: () => export(buttonContext),
                    ),
                  ),
                _Shortcut(
                  label: 'Checklist',
                  tooltip: 'Open checklist',
                  icon: Icons.checklist_rounded,
                  onTap: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => checklist.tripChecklistScreen(trip.id),
                    ),
                  ),
                ),
                _Shortcut(
                  label: 'Polls',
                  tooltip: 'Open polls',
                  icon: Icons.poll_outlined,
                  onTap: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => polls.tripPollsScreen(trip.id),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({
    super.key,
    required this.label,
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });
  final String label;
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Expanded(
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
            child: Column(
              spacing: 4,
              children: [
                Icon(icon, size: 21, color: colors.primary),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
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

class _StopItem extends StatelessWidget {
  const _StopItem({
    super.key,
    required this.trip,
    required this.stop,
    required this.index,
    required this.leg,
  });

  final Trip trip;
  final CityStop stop;
  final int index;
  final RouteLeg? leg;

  void _openItinerary(BuildContext context) => Navigator.pushNamed<void>(
    context,
    AppRoute.itinerary,
    arguments: CityStopArgs(trip.id, stop.id),
  );

  void _edit(BuildContext context) => Navigator.pushNamed<void>(
    context,
    AppRoute.editCityStop,
    arguments: CityEditArgs(trip.id, stop.id),
  );

  Future<void> _remove(BuildContext context) async {
    final store = context.read<TripStore>();
    final messenger = ScaffoldMessenger.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    if (await confirmTripAction(
      context,
      title: 'Remove city?',
      message:
          'Remove ${stop.name} from the route? Its transport options are '
          'removed too.',
      confirmLabel: 'Remove',
    )) {
      try {
        final removed = await store.removeStop(trip.id, stop.id);
        if (removed) {
          showTripSuccess(messenger, 'Stop removed.', colorScheme: colorScheme);
        }
      } catch (error) {
        showTripError(messenger, error, colorScheme: colorScheme);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentLeg = leg;
    final colors = theme.colorScheme;
    return Stack(
      children: [
        if (index > 0 || currentLeg != null)
          Positioned(
            left: 13,
            top: index == 0 ? 30 : 0,
            bottom: currentLeg == null ? null : 0,
            height: currentLeg == null ? 30 : null,
            child: ColoredBox(
              color: colors.primary.withValues(alpha: .28),
              child: const SizedBox(width: 2),
            ),
          ),
        Positioned(
          left: 0,
          top: 16,
          child: CircleAvatar(
            radius: 14,
            backgroundColor: colors.primaryContainer,
            foregroundColor: colors.onPrimaryContainer,
            child: Text(
              '${index + 1}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 38),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                clipBehavior: Clip.antiAlias,
                child: Row(
                  children: [
                    ReorderableDragStartListener(
                      index: index,
                      child: Tooltip(
                        message: 'Drag to reorder ${stop.name}',
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: AppSpacing.lg,
                          ),
                          child: Icon(Icons.drag_indicator, size: 20),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Semantics(
                        button: true,
                        hint: 'Long press to edit',
                        child: InkWell(
                          onTap: () => _openItinerary(context),
                          onLongPress: () => _edit(context),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.md,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  stop.name,
                                  style: theme.textTheme.titleSmall,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  '${TripFormat.dateRange(stop.arrival, stop.departure)}'
                                  ' · ${stop.hotelName}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    ItemMenu(
                      name: stop.name,
                      onRemove: () => _remove(context),
                      onEdit: () => _edit(context),
                    ),
                  ],
                ),
              ),
              if (currentLeg != null)
                _LegRow(trip: trip, leg: currentLeg)
              else
                const SizedBox(height: AppSpacing.md),
            ],
          ),
        ),
      ],
    );
  }
}

class _LegRow extends StatelessWidget {
  const _LegRow({required this.trip, required this.leg});

  final Trip trip;
  final RouteLeg leg;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cheapest = leg.cheapest;
    final args = LegArgs(trip.id, leg.from.id, leg.to.id);
    final label = cheapest == null
        ? 'Add transport option'
        : '${cheapest.mode.label} · '
              '${TripFormat.money(cheapest.priceMinor, trip.currencyCode)} · '
              '${TripFormat.duration(cheapest.durationMinutes)}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Semantics(
        button: true,
        label: '${leg.from.name} to ${leg.to.name} transport',
        child: InkWell(
          key: ValueKey('leg-${leg.from.id}-${leg.to.id}'),
          borderRadius: BorderRadius.circular(5),
          onTap: () => Navigator.pushNamed<void>(
            context,
            cheapest == null
                ? AppRoute.addTransportOption
                : AppRoute.transportOptions,
            arguments: args,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              children: [
                Icon(
                  cheapest == null
                      ? Icons.add_circle_outline
                      : TripFormat.modeIcon(cheapest.mode),
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: cheapest == null ? FontWeight.w600 : null,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
