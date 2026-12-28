import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/step22_routes.dart';
import '../../data/connection_store.dart';
import '../../data/trip_store.dart' show TripStore;
import '../../models/models.dart';
import '../../services/geocoding_service.dart';
import '../../services/service_exception.dart';
import '../../services/service_lookup.dart';
import '../../services/weather_service.dart';
import '../../ui/app_theme.dart';
import 'trip_format.dart';

/// Daily weather for every city stop of a trip: the forecast when the stop
/// is close enough, otherwise the weather on the same dates last year.
///
/// Stops without saved coordinates are looked up by hotel address or city
/// name first, and the result is saved like on the map.
class TripWeatherScreen extends StatefulWidget {
  const TripWeatherScreen({super.key, required this.tripId});

  final String tripId;

  @override
  State<TripWeatherScreen> createState() => _TripWeatherScreenState();
}

class _StopState {
  bool loading = true;
  StopWeather? weather;
  String? error;
}

class _TripWeatherScreenState extends State<TripWeatherScreen> {
  late final GeocodingService _geocoder = readServiceOr<GeocodingService>(
    context,
    defaultGeocodingService,
  );
  late final WeatherService _weather = readServiceOr<WeatherService>(
    context,
    defaultWeatherService,
  );

  final _states = <String, _StopState>{};
  var _wasOffline = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  /// Loads the weather again when the connection is back and some of it is
  /// missing or was saved earlier.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final offline = Provider.of<ConnectionStore>(context).isOffline;
    if (_wasOffline && !offline) {
      final outdated = _states.values.any(
        (state) => state.error != null || state.weather?.savedAt != null,
      );
      if (outdated) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _load();
        });
      }
    }
    _wasOffline = offline;
  }

  Future<void> _load() async {
    final store = context.read<TripStore>();
    final trip = store.byId(widget.tripId);
    if (trip == null) return;
    setState(() {
      for (final stop in trip.stops) {
        _states[stop.id] = _StopState();
      }
    });

    final found = <String, GeoPoint>{};
    var reachable = true;
    for (final stop in trip.stops) {
      var point = stop.hasLocation
          ? (latitude: stop.latitude!, longitude: stop.longitude!)
          : null;
      if (point == null && reachable) {
        for (final query in [
          if (stop.hotelAddress.isNotEmpty) stop.hotelAddress,
          stop.name,
        ]) {
          try {
            point = await _geocoder.locate(query);
          } catch (_) {
            reachable = false;
            break;
          }
          if (point != null) break;
        }
        if (point != null) found[stop.id] = point;
      }
      if (!mounted) return;
      if (point == null) {
        setState(() {
          _states[stop.id]!
            ..loading = false
            ..error = reachable
                ? 'This city was not found on the map.'
                : 'Could not reach the map search. Check your connection.';
        });
        continue;
      }
      await _loadStop(stop, point, store.today);
      if (!mounted) return;
    }
    if (found.isNotEmpty) {
      store.saveStopLocations(widget.tripId, found).ignore();
    }
  }

  Future<void> _loadStop(CityStop stop, GeoPoint point, DateTime today) async {
    StopWeather? weather;
    String? error;
    try {
      weather = await _weather.forDays(
        latitude: point.latitude,
        longitude: point.longitude,
        from: stop.arrival,
        to: stop.departure,
        today: today,
      );
    } on DataServiceException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Could not load the weather. Check your connection.';
    }
    if (!mounted) return;
    setState(() {
      _states[stop.id]
        ?..loading = false
        ..weather = weather
        ..error = error;
    });
  }

  Future<void> _retry(CityStop stop) async {
    final point = stop.hasLocation
        ? (latitude: stop.latitude!, longitude: stop.longitude!)
        : null;
    if (point == null) {
      _states.clear();
      await _load();
      return;
    }
    setState(() {
      _states[stop.id] = _StopState();
    });
    await _loadStop(stop, point, context.read<TripStore>().today);
  }

  @override
  Widget build(BuildContext context) {
    final trip = context.select((TripStore s) => s.byId(widget.tripId));
    if (trip == null) {
      return const UnavailableScreen(message: 'This trip could not be found.');
    }
    return Scaffold(
      appBar: AppBar(title: Text('${trip.title} · Weather')),
      body: trip.stops.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(AppSpacing.page),
                child: Text(
                  'Add cities to the route to see their weather.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.page,
                AppSpacing.lg,
                AppSpacing.page,
                AppSpacing.xxl,
              ),
              itemCount: trip.stops.length + 1,
              separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
              itemBuilder: (context, index) {
                if (index == trip.stops.length) return const _Attribution();
                final stop = trip.stops[index];
                return _StopWeatherCard(
                  key: ValueKey('weather-${stop.id}'),
                  number: index + 1,
                  stop: stop,
                  state: _states[stop.id] ?? _StopState(),
                  onRetry: () => _retry(stop),
                );
              },
            ),
    );
  }
}

class _StopWeatherCard extends StatelessWidget {
  const _StopWeatherCard({
    super.key,
    required this.number,
    required this.stop,
    required this.state,
    required this.onRetry,
  });

  final int number;
  final CityStop stop;
  final _StopState state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final weather = state.weather;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('$number · ${stop.name}', style: theme.textTheme.titleSmall),
            Text(
              TripFormat.dateRange(stop.arrival, stop.departure),
              style: muted,
            ),
            const SizedBox(height: AppSpacing.sm),
            if (state.loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: LinearProgressIndicator(),
              )
            else if (state.error case final error?)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      error,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                  TextButton(onPressed: onRetry, child: const Text('Retry')),
                ],
              )
            else if (weather != null) ...[
              Text(
                _sourceNote(weather),
                key: Key('weather-source-${stop.id}'),
                style: muted,
              ),
              if (weather.savedAt case final savedAt?)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Saved ${TripFormat.savedAt(savedAt)}. May be out of '
                        'date.',
                        key: Key('weather-saved-${stop.id}'),
                        style: muted,
                      ),
                    ),
                    TextButton(
                      onPressed: onRetry,
                      child: const Text('Refresh'),
                    ),
                  ],
                ),
              const SizedBox(height: AppSpacing.xs),
              for (final day in weather.days)
                _DayRow(day: day, source: weather.source),
            ],
          ],
        ),
      ),
    );
  }

  static String _sourceNote(StopWeather weather) {
    if (weather.days.isEmpty) {
      return weather.source == WeatherSource.lastYear
          ? 'No weather from last year yet. The forecast opens '
                '${OpenMeteoWeatherService.forecastDays} days before.'
          : 'No weather is available for these days yet.';
    }
    return switch (weather.source) {
      WeatherSource.forecast => 'Forecast',
      WeatherSource.lastYear =>
        'Too early for a forecast. This is the weather on the same dates '
            'last year.',
      WeatherSource.recorded => 'Recorded weather',
    };
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({required this.day, required this.source});

  final DailyWeather day;
  final WeatherSource source;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = weatherLabel(day.code);
    final rain = switch ((day.rainChance, day.rainMm)) {
      (final chance?, _) when chance > 0 => '$chance% rain',
      (_, final mm?) when mm >= 0.1 => '${mm.toStringAsFixed(1)} mm',
      _ => '',
    };
    return Semantics(
      label:
          '${TripFormat.dayLabel(day.day)}: $label, '
          'high ${day.maxC.round()}, low ${day.minC.round()} degrees',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(
              width: 72,
              child: Text(
                TripFormat.dayLabel(day.day),
                style: theme.textTheme.bodySmall,
              ),
            ),
            Icon(weatherIcon(day.code), size: 20),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                rain.isEmpty ? label : '$label · $rain',
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ),
            Text(
              '${day.maxC.round()}° / ${day.minC.round()}°',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// An icon for a WMO weather code.
IconData weatherIcon(int code) => switch (code) {
  0 || 1 => Icons.wb_sunny_outlined,
  2 => Icons.wb_cloudy_outlined,
  3 => Icons.cloud_outlined,
  45 || 48 => Icons.foggy,
  >= 51 && <= 67 || >= 80 && <= 82 => Icons.water_drop_outlined,
  >= 71 && <= 77 || 85 || 86 => Icons.ac_unit,
  >= 95 => Icons.thunderstorm_outlined,
  _ => Icons.help_outline,
};

class _Attribution extends StatelessWidget {
  const _Attribution();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      'Weather data by Open-Meteo.com',
      textAlign: TextAlign.center,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}
