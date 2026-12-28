import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/connection_store.dart';
import '../features/trips/trip_format.dart';
import 'app_theme.dart';

/// Shows a strip above every screen while the app is offline or syncing.
///
/// Placed in `MaterialApp.builder`, so it sits above the navigator and
/// stays visible when the user moves between screens.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final status = context.select((ConnectionStore store) => store.status);
    if (status == ConnectionStatus.online) return child;

    final lastOnline = context.read<ConnectionStore>().lastOnlineAt;
    final savedData = lastOnline == null
        ? 'Showing saved data, which may be out of date.'
        : 'Showing data from ${TripFormat.savedAt(lastOnline)}.';
    final offline = status == ConnectionStatus.offline;
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        Material(
          color: offline ? colors.inverseSurface : colors.surfaceContainerHigh,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.page,
                vertical: AppSpacing.sm,
              ),
              child: Row(
                children: [
                  if (offline)
                    Icon(
                      Icons.cloud_off_outlined,
                      size: 18,
                      color: colors.onInverseSurface,
                    )
                  else
                    const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      offline
                          ? "You're offline. $savedData Changes will sync when "
                                "you're back online."
                          : 'Back online. Syncing your changes…',
                      key: const Key('offline-banner-text'),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: offline
                                ? colors.onInverseSurface
                                : colors.onSurface,
                          ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // The banner already covers the status bar, so screens below it
        // should not add that padding again.
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: child,
          ),
        ),
      ],
    );
  }
}
