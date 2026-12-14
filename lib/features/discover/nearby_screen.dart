import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/step22_routes.dart';
import '../../data/places_store.dart' show PlacesStore;
import '../../data/trip_store.dart';
import '../../data/user_store.dart';
import '../../models/models.dart';
import '../../services/geocoding_service.dart';
import '../../services/service_lookup.dart';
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
  late final GeocodingService _geocoder = readServiceOr<GeocodingService>(
    context,
    defaultGeocodingService,
  );

  PlaceType? _type;
  String? _requestedCityKey;
  final Set<String> _requestedAuthors = {};

  /// The hotel being looked up, as the list of search texts tried in order.
  /// When it changes (another stop, a new hotel), the hotel is looked up
  /// again.
  List<String>? _hotelQueries;
  GeoPoint? _hotelPoint;
  bool _locatingHotel = false;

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

  /// Search texts for the stop's hotel, most precise first. Hotel names are
  /// often misspelled or unknown to the map, so the address alone and the
  /// hotel name with the city are tried too.
  static List<String> _hotelQueriesFor(CityStop stop) {
    final address = stop.hotelAddress.trim();
    final hotel = stop.hotelName.trim();
    return [
      if (address.isNotEmpty) '$hotel, $address',
      if (address.isNotEmpty) address,
      '$hotel, ${stop.name}',
    ];
  }

  void _ensureHotelLocated(CityStop stop) {
    final queries = _hotelQueriesFor(stop);
    if (listEquals(queries, _hotelQueries)) return;
    _hotelQueries = queries;
    _hotelPoint = null;
    _locatingHotel = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _locate(queries));
  }

  /// Looks up the hotel. If the stop changes while waiting, the answer is
  /// dropped because it belongs to the old hotel.
  Future<void> _locate(List<String> queries) async {
    GeoPoint? point;
    for (final query in queries) {
      try {
        point = await _geocoder.locate(query);
      } catch (_) {
        // No connection: keep the saved distances.
        break;
      }
      if (point != null) break;
    }
    if (!mounted || !identical(queries, _hotelQueries)) return;
    setState(() {
      _hotelPoint = point;
      _locatingHotel = false;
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
    if (trip == null && (tripStore.isLoading || tripStore.errorMessage != null)) {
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
    final hasHotel = stop.hotelName.isNotEmpty;
    if (hasHotel) _ensureHotelLocated(stop);
    final store = context.watch<PlacesStore>();
    final error = store.nearbyError(stop.name);
    final from = _hotelPoint;
    final places = store.nearbyForCity(stop.name, type: _type, from: from);
    _ensureAuthors([
      for (final place in places) store.logForPlace(args.tripId, place.id),
    ]);
    final theme = Theme.of(context);
    final meta = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final sortNote = from != null
        ? 'Sorted by straight-line distance from your hotel.'
        : _locatingHotel
        ? 'Finding your hotel on the map...'
        : 'Hotel not found on the map, showing saved distances.';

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
              Card(
                child: ListTile(
                  leading: const Icon(Icons.hotel_outlined),
                  title: Text(stop.hotelName),
                  subtitle: stop.hotelAddress.isEmpty
                      ? null
                      : Text(stop.hotelAddress),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              PlaceTypeFilter(
                selected: _type,
                onChanged: (type) => setState(() => _type = type),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(sortNote, style: meta),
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
                        distanceMeters: PlacesStore.distanceOf(
                          place,
                          from: from,
                        ),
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
    required this.distanceMeters,
    required this.log,
    required this.onLog,
  });

  final NearbyPlace place;
  final int distanceMeters;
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
              Icon(
                place.type == PlaceType.food
                    ? Icons.restaurant_outlined
                    : Icons.local_activity_outlined,
                size: 20,
              ),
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
                        '${'★' * logged.rating} logged'
                        '${author == null || author.isEmpty ? '' : ' by $author'}',
                        style: meta,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    DiscoverFormat.distance(distanceMeters),
                    style: theme.textTheme.labelLarge,
                  ),
                  if (logged == null)
                    IconButton(
                      tooltip: 'Log ${place.name}',
                      icon: const Icon(Icons.add_comment_outlined, size: 20),
                      onPressed: onLog,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
