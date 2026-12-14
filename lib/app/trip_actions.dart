import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/trip_store.dart';
import '../models/models.dart';
import '../ui/app_feedback.dart';

Future<bool> confirmTripRemoval(BuildContext context, Trip trip) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Remove trip?'),
      content: Text('Remove “${trip.title}” from My Trips?'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Confirm'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return false;

  final messenger = ScaffoldMessenger.of(context);
  final colorScheme = Theme.of(context).colorScheme;
  final store = context.read<TripStore>();
  try {
    final removed = await store.removeTrip(trip.id);
    if (removed) {
      showAppSnackBarOn(
        messenger,
        'Removed “${trip.title}”.',
        colorScheme: colorScheme,
      );
    }
    return removed;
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
