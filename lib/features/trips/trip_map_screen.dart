import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/step22_routes.dart';
import '../../models/models.dart';
import '../../data/places_store.dart';
import '../../data/trip_store.dart' show TripStore;
import '../../services/geocoding_service.dart';
import '../../services/service_lookup.dart';
import '../../ui/app_theme.dart';

/// Where map tiles come from. Tests provide [MapTileSource.none] so no
/// network images are loaded.
class MapTileSource {
  const MapTileSource(this.urlTemplate);

  final String? urlTemplate;

  static const openStreetMap = MapTileSource(
    'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  );
  static const none = MapTileSource(null);
}

/// The route of one trip on a map: numbered city stops joined in route
/// order, plus the group's logged places of the trip.
///
/// Stops without saved coordinates are looked up by hotel address or city
/// name and the result is saved, so the next visit is instant. Places are
/// looked up by their location text within their city and kept only for
/// this session.
class TripMapScreen extends StatefulWidget {
  const TripMapScreen({super.key, required this.tripId});

  final String tripId;

  @override
  State<TripMapScreen> createState() => _TripMapScreenState();
}

class _TripMapScreenState extends State<TripMapScreen> {
  late final GeocodingService _geocoder = readServiceOr<GeocodingService>(
    context,
    defaultGeocodingService,
  );

  /// Locations found during this visit, by stop ID and by place log ID.
  final _stopPoints = <String, GeoPoint>{};
  final _placePoints = <String, GeoPoint>{};
  final _missingStops = <String>{};
  var _locatingStops = true;
  var _placesTotal = 0;
  var _placesDone = 0;
  String? _error;

  /// Counts lookup runs. A retry starts a new run, and the lookups of an
  /// older run stop at their next step.
  var _run = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<PlacesStore>().ensureTripLogs(widget.tripId);
      _locate();
    });
  }

  /// Looks everything up again after a connection error. Points that were
  /// already found are kept.
  void _retry() {
    setState(() {
      _run++;
      _error = null;
      _missingStops.clear();
      _locatingStops = true;
      _placesTotal = 0;
      _placesDone = 0;
    });
    _locate();
  }

  Future<void> _locate() async {
    final run = _run;
    final store = context.read<TripStore>();
    final trip = store.byId(widget.tripId);
    if (trip == null) return;

    final unplaced = trip.stops.where(
      (s) => !s.hasLocation && !_stopPoints.containsKey(s.id),
    );
    for (final stop in unplaced.toList()) {
      final point = await _find([
        if (stop.hotelAddress.isNotEmpty) stop.hotelAddress,
        stop.name,
      ]);
      if (!mounted || run != _run) return;
      setState(() {
        if (point != null) {
          _stopPoints[stop.id] = point;
        } else if (_error == null) {
          // Only an answer without a match means the city is not on the
          // map. After a connection error the city was never looked up.
          _missingStops.add(stop.id);
        }
      });
    }
    if (!mounted || run != _run) return;
    setState(() => _locatingStops = false);
    if (_stopPoints.isNotEmpty) {
      // Saving is a bonus: the map already shows the points.
      store.saveStopLocations(widget.tripId, Map.of(_stopPoints)).ignore();
    }

    await _locatePlaces(run);
  }

  /// Waits until the trip's place logs have arrived (or failed), for at
  /// most ten seconds.
  Future<void> _logsReady(PlacesStore places) async {
    if (!places.isLogsLoading(widget.tripId)) return;
    final ready = Completer<void>();
    void check() {
      if (!places.isLogsLoading(widget.tripId) && !ready.isCompleted) {
        ready.complete();
      }
    }

    places.addListener(check);
    await ready.future.timeout(const Duration(seconds: 10), onTimeout: () {});
    places.removeListener(check);
  }

  /// Looks up the place logs of the trip in route order, at most 20.
  Future<void> _locatePlaces(int run) async {
    final places = context.read<PlacesStore>();
    await _logsReady(places);
    if (!mounted || run != _run) return;
    final trip = context.read<TripStore>().byId(widget.tripId);
    if (trip == null) return;
    final logs = [
      for (final stop in trip.stops)
        for (final log in places.logsFor(widget.tripId, stop.id))
          if (!_placePoints.containsKey(log.id)) (log: log, city: stop.name),
    ].take(20).toList();
    setState(() => _placesTotal = logs.length);
    for (final entry in logs) {
      final log = entry.log;
      final point = await _find([
        '${log.location ?? log.name}, ${entry.city}',
        if (log.location != null) '${log.name}, ${entry.city}',
      ]);
      if (!mounted || run != _run) return;
      setState(() {
        _placesDone++;
        if (point != null) _placePoints[log.id] = point;
      });
    }
  }

  /// The first query that finds a place. A network error stops the lookup
  /// and is shown once on the map.
  Future<GeoPoint?> _find(List<String> queries) async {
    if (_error != null) return null;
    for (final query in queries) {
      try {
        final point = await _geocoder.locate(query);
        if (point != null) return point;
      } catch (_) {
        if (mounted) {
          setState(
            () => _error =
                'Some places could not be found. Check your connection.',
          );
        }
        return null;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final trip = context.select((TripStore s) => s.byId(widget.tripId));
    if (trip == null) {
      return const UnavailableScreen(message: 'This trip could not be found.');
    }
    final logs = context.watch<PlacesStore>();

    final stops = [
      for (final stop in trip.stops)
        if (_pointOf(stop) case final point?) (stop: stop, point: point),
    ];
    final places = [
      for (final stop in trip.stops)
        for (final log in logs.logsFor(widget.tripId, stop.id))
          if (_placePoints[log.id] case final point?) (log: log, point: point),
    ];

    return Scaffold(
      appBar: AppBar(title: Text('${trip.title} · Map')),
      body: Column(
        children: [
          Expanded(
            child: _locatingStops && stops.length < trip.stops.length
                ? const Center(child: CircularProgressIndicator())
                : stops.isEmpty
                ? _NoLocations(
                    onRetry: _error == null ? null : _retry,
                  )
                : _TripMap(
                    stops: stops,
                    places: places,
                    tiles: readServiceOr<MapTileSource>(
                      context,
                      MapTileSource.openStreetMap,
                    ),
                  ),
          ),
          _MapStatus(
            missing: [
              for (final stop in trip.stops)
                if (_missingStops.contains(stop.id)) stop.name,
            ],
            placesDone: _placesDone,
            placesTotal: _placesTotal,
            error: _error,
            onRetry: stops.isEmpty ? null : _retry,
          ),
        ],
      ),
    );
  }

  GeoPoint? _pointOf(CityStop stop) => stop.hasLocation
      ? (latitude: stop.latitude!, longitude: stop.longitude!)
      : _stopPoints[stop.id];
}

class _TripMap extends StatelessWidget {
  const _TripMap({
    required this.stops,
    required this.places,
    required this.tiles,
  });

  final List<({CityStop stop, GeoPoint point})> stops;
  final List<({PlaceLog log, GeoPoint point})> places;
  final MapTileSource tiles;

  static LatLng _latLng(GeoPoint p) => LatLng(p.latitude, p.longitude);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final route = [for (final s in stops) _latLng(s.point)];
    final url = tiles.urlTemplate;
    return FlutterMap(
      key: const Key('trip-map'),
      options: MapOptions(
        initialCameraFit: route.length == 1
            ? null
            : CameraFit.coordinates(
                coordinates: route,
                padding: const EdgeInsets.all(56),
                maxZoom: 13,
              ),
        initialCenter: route.first,
        initialZoom: 11,
      ),
      children: [
        if (url != null)
          TileLayer(
            urlTemplate: url,
            userAgentPackageName: 'com.tripmate.tripmate',
          ),
        if (route.length > 1)
          PolylineLayer(
            polylines: [
              Polyline(points: route, strokeWidth: 4, color: scheme.primary),
            ],
          ),
        MarkerLayer(
          markers: [
            for (final place in places)
              Marker(
                point: _latLng(place.point),
                width: 28,
                height: 28,
                child: _PlacePin(
                  key: ValueKey('map-place-${place.log.id}'),
                  log: place.log,
                ),
              ),
            for (final (index, entry) in stops.indexed)
              Marker(
                point: _latLng(entry.point),
                width: 34,
                height: 34,
                child: _StopPin(
                  key: ValueKey('map-stop-${entry.stop.id}'),
                  number: index + 1,
                  stop: entry.stop,
                ),
              ),
          ],
        ),
        if (url != null)
          SimpleAttributionLayer(
            builder: (_) => const Text('© OpenStreetMap contributors'),
          ),
      ],
    );
  }
}

class _StopPin extends StatelessWidget {
  const _StopPin({super.key, required this.number, required this.stop});

  final int number;
  final CityStop stop;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: stop.hotelName.isEmpty
          ? stop.name
          : '${stop.name} · ${stop.hotelName}',
      child: Semantics(
        label: 'Stop $number, ${stop.name}',
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.primary,
            shape: BoxShape.circle,
            border: Border.all(color: scheme.onPrimary, width: 2),
          ),
          child: Center(
            child: Text(
              '$number',
              style: TextStyle(
                color: scheme.onPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlacePin extends StatelessWidget {
  const _PlacePin({super.key, required this.log});

  final PlaceLog log;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isFood = log.type == PlaceType.food;
    return Tooltip(
      message: '${log.name} · ${'★' * log.rating}',
      child: Semantics(
        label: 'Place ${log.name}',
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: isFood ? scheme.tertiary : scheme.secondary,
            shape: BoxShape.circle,
            border: Border.all(color: scheme.surface, width: 2),
          ),
          child: Icon(
            isFood ? Icons.restaurant : Icons.local_activity,
            size: 14,
            color: isFood ? scheme.onTertiary : scheme.onSecondary,
          ),
        ),
      ),
    );
  }
}

class _NoLocations extends StatelessWidget {
  const _NoLocations({required this.onRetry});

  /// Set when the lookup stopped because of a connection error, so the
  /// city names may be fine and the user can try again.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final offline = onRetry != null;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.page),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              offline
                  ? 'The map needs a connection to find the cities. '
                        'Check your connection and try again.'
                  : 'None of the cities could be found on the map yet. '
                        'Check the city names or hotel addresses.',
              textAlign: TextAlign.center,
            ),
            if (offline) ...[
              const SizedBox(height: AppSpacing.md),
              FilledButton(
                key: const Key('map-retry'),
                onPressed: onRetry,
                child: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MapStatus extends StatelessWidget {
  const _MapStatus({
    required this.missing,
    required this.placesDone,
    required this.placesTotal,
    required this.error,
    required this.onRetry,
  });

  final List<String> missing;
  final int placesDone;
  final int placesTotal;
  final String? error;

  /// Shown as a button next to [error]. Null when the empty map already
  /// offers one.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lines = [
      ?error,
      if (missing.isNotEmpty) 'Not found on the map: ${missing.join(', ')}.',
      if (placesDone < placesTotal && error == null)
        'Finding places… $placesDone of $placesTotal',
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final line in lines)
              Text(
                line,
                key: Key('map-status-${lines.indexOf(line)}'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            if (error != null && onRetry != null)
              TextButton(
                key: const Key('map-retry'),
                onPressed: onRetry,
                child: const Text('Try again'),
              ),
          ],
        ),
      ),
    );
  }
}
