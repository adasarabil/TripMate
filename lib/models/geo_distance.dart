import 'dart:math' as math;

/// Mean radius of the Earth in meters, as used by the haversine formula.
const double earthRadiusMeters = 6371000;

/// Straight-line ("as the crow flies") distance in meters between two
/// points given in degrees, using the haversine formula.
///
/// Good enough for walking distances inside a city: the error from
/// treating the Earth as a sphere is well under 1%.
double haversineMeters(
  double fromLatitude,
  double fromLongitude,
  double toLatitude,
  double toLongitude,
) {
  final dLat = _radians(toLatitude - fromLatitude);
  final dLon = _radians(toLongitude - fromLongitude);
  final a =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(_radians(fromLatitude)) *
          math.cos(_radians(toLatitude)) *
          math.pow(math.sin(dLon / 2), 2);
  final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  return earthRadiusMeters * c;
}

double _radians(double degrees) => degrees * math.pi / 180;
