import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/step22_routes.dart';
import '../../data/places_store.dart' show PlacesStore;
import '../../data/trip_store.dart';
import '../../data/user_store.dart';
import '../../models/models.dart';
import '../../ui/app_theme.dart';
import '../../ui/async_state_view.dart';
import 'discover_common.dart';

class NearbyScreen extends StatefulWidget {
  const NearbyScreen({super.key, required this.args});

  final CityStopArgs args;

  @override
  State<NearbyScreen> createState() => _NearbyScreenState();
}

class _NearbyScreenState extends State<NearbyScreen> {
  PlaceType? _type;
  String? _requestedCityKey;
  final Set<String> _requestedAuthors = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant NearbyScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.args.tripId != widget.args.tripId ||
        oldWidget.args.stopId != widget.args.stopId) {
      _requestedCityKey = null;
      _load();
    }
  }

  void _load() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final args = widget.args;
      final trip = context.read<TripStore>().byId(args.tripId);
      final stop = findStop(trip, args.stopId);
      final store = context.read<PlacesStore>()..ensureTripLogs(args.tripId);
      if (stop != null) {
        _requestedCityKey = NearbyPlace.normalizeCityKey(stop.name);
        store.loadNearby(stop.name);
      }
    });
  }

  void _ensureNearbyLoaded(String cityName) {
    final key = NearbyPlace.normalizeCityKey(cityName);
    if (_requestedCityKey == key) return;
    _requestedCityKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<PlacesStore>().loadNearby(cityName);
    });
  }

  void _ensureAuthors(Iterable<PlaceLog?> logs) {
    final userStore = context.read<UserStore>();
    final missing = <String>[
      for (final log in logs)
        if (log != null &&
            log.authorId.isNotEmpty &&
            userStore.byId(log.authorId) == null &&
            _requestedAuthors.add(log.authorId))
          log.authorId,
    ];
    if (missing.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<UserStore>().ensureLoaded(missing);
    });
  }

  @override
  Widget build(BuildContext context) {
    final args = widget.args;
    final tripStore = context.watch<TripStore>();
    final trip = tripStore.byId(args.tripId);
    if (trip == null &&
        (tripStore.isLoading || tripStore.errorMessage != null)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Nearby')),
        body: AsyncStateView(
          isLoading: tripStore.isLoading,
          errorMessage: tripStore.errorMessage,
          isEmpty: true,
          emptyMessage: 'This city stop is no longer part of the trip.',
          onRetry: tripStore.retryTrips,
          builder: (_) => const SizedBox.shrink(),
        ),
      );
    }
    final stop = findStop(trip, args.stopId);
    if (stop == null) {
      return const UnavailableScreen(
        message: 'This city stop is no longer part of the trip.',
      );
    }
    _ensureNearbyLoaded(stop.name);
    final store = context.watch<PlacesStore>();
    final error = store.nearbyError(stop.name);
    final places = store.nearbyForCity(stop.name, type: _type);
    _ensureAuthors([
      for (final place in places) store.logForPlace(args.tripId, place.id),
    ]);
    final theme = Theme.of(context);
    final meta = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final hasHotel = stop.hotelName.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text('Nearby · ${stop.name}', overflow: TextOverflow.ellipsis),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.lg,
            AppSpacing.page,
            AppSpacing.xl,
          ),
          children: [
            if (!hasHotel)
              DiscoverEmptyState(
                message: 'Add a hotel to ${stop.name} to see places around it.',
                actionLabel: 'Edit city stop',
                onAction: () => Navigator.pushNamed<void>(
                  context,
                  AppRoute.editCityStop,
                  arguments: CityEditArgs(args.tripId, stop.id),
                ),
              )
            else ...[
              HotelSummary(stop: stop, showDates: false),
              const SizedBox(height: AppSpacing.md),
              PlaceTypeFilter(
                selected: _type,
                onChanged: (type) => setState(() => _type = type),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Curated recommendations sorted by distance from your hotel.',
                style: meta,
              ),
              const SizedBox(height: AppSpacing.md),
              AsyncStateView(
                isLoading: store.isNearbyLoading(stop.name),
                errorMessage: error,
                isEmpty: places.isEmpty,
                emptyMessage: _type == null
                    ? 'No recommendations for ${stop.name} yet.'
                    : 'No ${_type!.label.toLowerCase()} places nearby.',
                onRetry: () => store.retryNearby(stop.name),
                builder: (_) => Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final place in places)
                      _NearbyCard(
                        key: ValueKey(place.id),
                        place: place,
                        log: store.logForPlace(args.tripId, place.id),
                        onLog: () => Navigator.pushNamed<Object?>(
                          context,
                          AppRoute.addPlaceLog,
                          arguments: PlaceFormArgs(args.tripId, stop.id, place),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _NearbyCard extends StatelessWidget {
  const _NearbyCard({
    super.key,
    required this.place,
    required this.log,
    required this.onLog,
  });

  final NearbyPlace place;
  final PlaceLog? log;
  final VoidCallback onLog;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meta = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final logged = log;
    final author = logged == null
        ? null
        : context.watch<UserStore>().firstNameOf(logged.authorId, fallback: '');
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(placeTypeIcon(place.type), size: 20),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(place.name, style: theme.textTheme.titleSmall),
                    Text(
                      '${place.type.label} · ${place.description}',
                      style: meta,
                    ),
                    if (logged != null)
                      Text(
                        '${ratingStars(logged.rating)} logged'
                        '${author == null || author.isEmpty ? '' : ' by $author'}',
                        style: meta,
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: Tooltip(
                          message: 'Log ${place.name}',
                          child: TextButton.icon(
                            onPressed: onLog,
                            style: TextButton.styleFrom(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(0, 32),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              visualDensity: VisualDensity.compact,
                            ),
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('Log this place'),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                DiscoverFormat.distance(place.distanceMeters),
                style: theme.textTheme.labelLarge,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
