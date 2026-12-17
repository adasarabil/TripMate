import 'package:material_ui/material_ui.dart';

import '../../models/models.dart';
import '../../ui/app_feedback.dart';
import '../../ui/app_theme.dart';

abstract final class DiscoverFormat {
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

  static String shortDate(DateTime date) =>
      '${date.day} ${_months[date.month - 1]}';

  static String dateRange(DateTime start, DateTime end) {
    if (start.year == end.year && start.month == end.month) {
      if (start.day == end.day) return shortDate(start);
      return '${start.day}–${shortDate(end)}';
    }
    return '${shortDate(start)}–${shortDate(end)}';
  }

  static String time(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}';

  static String distance(int meters) {
    if (meters < 1000) return '$meters m';
    final km = meters / 1000;
    return '${km.toStringAsFixed(km < 10 ? 1 : 0)} km';
  }
}

List<DateTime> stopDays(CityStop stop) {
  final first = DateUtils.dateOnly(stop.arrival);
  final last = DateUtils.dateOnly(stop.departure);
  final days = <DateTime>[];
  for (
    var day = first;
    !day.isAfter(last);
    day = DateUtils.addDaysToDate(day, 1)
  ) {
    days.add(day);
  }
  return days;
}

CityStop? findStop(Trip? trip, String? stopId) {
  if (trip == null || stopId == null) return null;
  for (final stop in trip.stops) {
    if (stop.id == stopId) return stop;
  }
  return null;
}

class PlaceTypeFilter extends StatelessWidget {
  const PlaceTypeFilter({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final PlaceType? selected;
  final ValueChanged<PlaceType?> onChanged;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SegmentedButton<PlaceType?>(
        showSelectedIcon: false,
        segments: [
          const ButtonSegment(value: null, label: Text('All')),
          for (final type in PlaceType.values)
            ButtonSegment(value: type, label: Text(type.label)),
        ],
        selected: {selected},
        onSelectionChanged: (selection) => onChanged(selection.first),
      ),
    );
  }
}

IconData placeTypeIcon(PlaceType type) => type == PlaceType.food
    ? Icons.restaurant_outlined
    : Icons.local_activity_outlined;

/// Tint and icon colour for a place type: pink for food, lilac for
/// activities.
(Color, Color) placeTypeColors(ColorScheme colors, PlaceType type) =>
    type == PlaceType.food
    ? (colors.tertiaryContainer, colors.onTertiaryContainer)
    : (colors.secondaryContainer, colors.onSecondaryContainer);

/// A rating as five stars, for example `★★★★☆` for 4.
String ratingStars(int rating) {
  final filled = rating.clamp(0, 5);
  return '${'★' * filled}${'☆' * (5 - filled)}';
}

/// Square picture for a place. Without a photo it shows the place type icon
/// instead of an empty or broken image.
class PlaceThumb extends StatelessWidget {
  const PlaceThumb({
    super.key,
    required this.type,
    this.imageUrl,
    this.size = 56,
  });

  final PlaceType type;
  final String? imageUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final url = imageUrl;
    final (background, foreground) = placeTypeColors(colors, type);
    final placeholder = ColoredBox(
      color: background,
      child: Center(
        child: Icon(placeTypeIcon(type), size: size * 0.45, color: foreground),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.28),
      child: SizedBox.square(
        dimension: size,
        child: url == null || url.isEmpty
            ? placeholder
            : Image.network(
                url,
                fit: BoxFit.cover,
                loadingBuilder: (context, child, progress) => progress == null
                    ? child
                    : ColoredBox(
                        color: colors.surfaceContainerHighest,
                        child: const Center(
                          child: SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      ),
                errorBuilder: (context, error, stackTrace) => placeholder,
              ),
      ),
    );
  }
}

/// Grey box with the hotel of a city stop, used on Itinerary and Nearby.
class HotelSummary extends StatelessWidget {
  const HotelSummary({super.key, required this.stop, this.showDates = true});

  final CityStop stop;
  final bool showDates;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meta = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.hotel_outlined, size: 20),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  stop.hotelName.isEmpty ? 'No hotel yet' : stop.hotelName,
                  style: theme.textTheme.titleSmall,
                ),
                if (stop.hotelAddress.isNotEmpty)
                  Text(stop.hotelAddress, style: meta),
                if (showDates)
                  Text(
                    DiscoverFormat.dateRange(stop.arrival, stop.departure),
                    style: meta,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class DiscoverEmptyState extends StatelessWidget {
  const DiscoverEmptyState({
    super.key,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = actionLabel;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
      child: Column(
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (label != null && onAction != null) ...[
            const SizedBox(height: AppSpacing.md),
            OutlinedButton(onPressed: onAction, child: Text(label)),
          ],
        ],
      ),
    );
  }
}

Future<bool> confirmRemoval(BuildContext context, String name) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Remove?'),
      content: Text('Remove “$name”?'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Remove'),
        ),
      ],
    ),
  );
  return confirmed == true && context.mounted;
}

/// Runs a save or delete and shows a SnackBar with [success] or with the
/// error message. Returns whether the action worked.
Future<bool> runWithFeedback(
  BuildContext context,
  Future<void> Function() action, {
  required String success,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final colorScheme = Theme.of(context).colorScheme;

  try {
    await action();
    showAppSnackBarOn(messenger, success, colorScheme: colorScheme);
    return true;
  } catch (error) {
    showAppSnackBarOn(
      messenger,
      appErrorMessage(error),
      isError: true,
      colorScheme: colorScheme,
    );
    return false;
  }
}
