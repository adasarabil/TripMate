import 'package:material_ui/material_ui.dart';

import '../models/trip.dart';
import 'app_widgets.dart';

/// Cover for a trip: the trip's photo when it has one, otherwise a colour
/// gradient with an icon, so a trip never shows an empty grey box.
class TripCover extends StatelessWidget {
  const TripCover({
    super.key,
    required this.seed,
    this.imageUrl,
    this.asset,
    this.icon = Icons.route_rounded,
    this.radius = 12,
  });

  /// Picks the gradient, so the same trip always gets the same colours.
  final String seed;
  final String? imageUrl;
  final String? asset;
  final IconData icon;
  final double radius;

  static const _gradients = [
    [Color(0xFF3B3FA8), Color(0xFF8A6FD6)],
    [Color(0xFF5B3FA8), Color(0xFFC2497A)],
    [Color(0xFF2F5FB8), Color(0xFF3B3FA8)],
    [Color(0xFF3B3FA8), Color(0xFF4FA3C7)],
    [Color(0xFF7B4FC2), Color(0xFFE08A6A)],
  ];

  static List<Color> gradientFor(String seed) {
    var hash = 0;
    for (final unit in seed.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return _gradients[hash % _gradients.length];
  }

  @override
  Widget build(BuildContext context) {
    final colors = gradientFor(seed);
    final gradient = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final side = box.biggest.shortestSide;
          return Stack(
            children: [
              // A soft circle in the corner keeps the gradient from looking flat.
              Positioned(
                right: -side * 0.25,
                top: -side * 0.3,
                child: Container(
                  width: side * 0.9,
                  height: side * 0.9,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.14),
                  ),
                ),
              ),
              Center(
                child: Icon(
                  icon,
                  color: Colors.white,
                  size: (side * 0.42).clamp(18, 56),
                ),
              ),
            ],
          );
        },
      ),
    );

    final url = imageUrl;
    final local = asset;
    final Widget child;
    if (url != null && url.isNotEmpty) {
      child = Image.network(
        url,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => gradient,
      );
    } else if (local != null && local != AppAssets.tripCover) {
      child = AppImage(asset: local);
    } else {
      // The bundled trip cover is a grey placeholder drawing, so it gets
      // the gradient too.
      child = gradient;
    }
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: child);
  }
}

/// Full-width trip artwork shared by the featured card and detail header.
class TripPhoto extends StatelessWidget {
  const TripPhoto({super.key, required this.trip});
  final Trip trip;

  @override
  Widget build(BuildContext context) {
    final hasRome = trip.stops.any(
      (stop) => const {'rome', 'roma'}.contains(stop.name.trim().toLowerCase()),
    );
    final asset = trip.coverAsset;
    final photo = AppImage(
      imageUrl: trip.imageUrl,
      asset: asset != null && asset.isNotEmpty && asset != AppAssets.tripCover
          ? asset
          : hasRome
          ? 'assets/images/trip-rome.jpg'
          : 'assets/images/trip-flight.jpg',
    );
    if (MediaQuery.disableAnimationsOf(context)) return photo;
    return Hero(tag: 'trip-photo-${trip.id}', child: photo);
  }
}
