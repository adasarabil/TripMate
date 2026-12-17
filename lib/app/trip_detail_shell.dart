import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/expense_store.dart';
import '../data/places_store.dart';
import '../data/trip_store.dart';
import '../features/discover/step22_discover.dart' as discover;
import '../features/expenses/step22_expenses.dart' as expenses;
import '../features/trips/step22_trips.dart' as trips;
import '../ui/app_theme.dart';
import '../ui/async_state_view.dart';
import '../ui/trip_cover.dart';
import 'step22_routes.dart';
import 'trip_actions.dart';

class TripDetailShell extends StatefulWidget {
  const TripDetailShell({
    super.key,
    required this.tripId,
    this.openExpenses = false,
  });

  final String tripId;
  final bool openExpenses;

  @override
  State<TripDetailShell> createState() => _TripDetailShellState();
}

class _TripDetailShellState extends State<TripDetailShell> {
  @override
  void initState() {
    super.initState();
    _bindTrip();
  }

  @override
  void didUpdateWidget(covariant TripDetailShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tripId != widget.tripId) {
      _bindTrip();
    }
  }

  void _bindTrip() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final tripId = widget.tripId;
      context.read<TripStore>().bindTripTransport(tripId);
      context.read<PlacesStore>()
        ..bindTripActivities(tripId)
        ..ensureTripLogs(tripId);
      context.read<ExpenseStore>().bindTrip(tripId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final tripId = widget.tripId;
    final tripState = context.select(
      (TripStore store) => (
        trip: store.byId(tripId),
        isLoading: store.isLoading,
        error: store.errorMessage,
      ),
    );
    final trip = tripState.trip;
    if (trip == null) {
      if (tripState.isLoading || tripState.error != null) {
        return Scaffold(
          appBar: AppBar(title: const Text('Trip')),
          body: AsyncStateView(
            isLoading: tripState.isLoading,
            errorMessage: tripState.error,
            isEmpty: true,
            emptyMessage: 'This trip could not be found.',
            onRetry: () => context.read<TripStore>().retryTrips(),
            builder: (_) => const SizedBox.shrink(),
          ),
        );
      }
      return const UnavailableScreen(message: 'This trip could not be found.');
    }

    final colors = Theme.of(context).colorScheme;
    return DefaultTabController(
      length: 3,
      initialIndex: widget.openExpenses ? 1 : 0,
      animationDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 240),
      child: Scaffold(
        body: NestedScrollView(
          headerSliverBuilder: (context, _) => [
            SliverOverlapAbsorber(
              handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
              sliver: SliverAppBar(
                pinned: true,
                expandedHeight: MediaQuery.sizeOf(context).height < 650
                    ? 122
                    : 168,
                backgroundColor: AppColors.ink,
                foregroundColor: Colors.white,
                shape: const RoundedRectangleBorder(),
                flexibleSpace: FlexibleSpaceBar(
                  centerTitle: false,
                  titlePadding: const EdgeInsetsDirectional.only(
                    start: 56,
                    end: 96,
                    bottom: 16,
                  ),
                  expandedTitleScale: 1.18,
                  title: Text(
                    trip.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  background: Stack(
                    fit: StackFit.expand,
                    children: [
                      TripPhoto(trip: trip),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0x9910122C),
                              Color(0x1810122C),
                              Color(0xD910122C),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  ListenableBuilder(
                    listenable: DefaultTabController.of(context),
                    builder: (context, _) =>
                        DefaultTabController.of(context).index == 1
                        ? IconButton.filled(
                            tooltip: 'Add expense',
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: AppColors.indigo,
                            ),
                            onPressed: () => Navigator.pushNamed<void>(
                              context,
                              AppRoute.addExpense,
                              arguments: ExpenseFormArgs(trip.id),
                            ),
                            icon: const Icon(Icons.add_rounded),
                          )
                        : const SizedBox.shrink(),
                  ),
                  PopupMenuButton<void>(
                    tooltip: 'Trip options',
                    itemBuilder: (context) => [
                      PopupMenuItem<void>(
                        onTap: () async {
                          if (await confirmTripRemoval(context, trip) &&
                              context.mounted) {
                            AppRoute.openHome(context);
                          }
                        },
                        child: const Text('Remove trip'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          // Reserve the pinned toolbar even when the photo has scrolled away.
          body: Padding(
            padding: EdgeInsets.only(
              top: MediaQuery.paddingOf(context).top + kToolbarHeight,
            ),
            child: Column(
              children: [
                Container(
                  margin: const EdgeInsets.fromLTRB(
                    AppSpacing.page,
                    12,
                    AppSpacing.page,
                    0,
                  ),
                  padding: const EdgeInsets.all(4),
                  decoration: ShapeDecoration(
                    color: colors.surfaceContainerHighest,
                    shape: const StadiumBorder(),
                  ),
                  child: TabBar(
                    dividerHeight: 0,
                    indicatorSize: TabBarIndicatorSize.tab,
                    indicator: ShapeDecoration(
                      color: colors.surface,
                      shape: const StadiumBorder(),
                      shadows: [
                        BoxShadow(
                          color: colors.shadow.withValues(alpha: .08),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                    labelStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                    unselectedLabelStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                    ),
                    splashBorderRadius: BorderRadius.circular(24),
                    tabs: const [
                      Tab(height: 40, text: 'Route'),
                      Tab(height: 40, text: 'Expenses'),
                      Tab(height: 40, text: 'Places'),
                    ],
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      trips.tripRouteTab(tripId),
                      expenses.expensesTripTab(tripId),
                      discover.placesTripTab(tripId),
                    ],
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
