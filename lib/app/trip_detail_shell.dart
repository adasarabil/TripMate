import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/expense_store.dart';
import '../data/places_store.dart';
import '../data/trip_store.dart';
import '../features/checklist/trip_checklist_screen.dart' as checklist;
import '../features/discover/step22_discover.dart' as discover;
import '../features/expenses/step22_expenses.dart' as expenses;
import '../features/polls/trip_polls_screen.dart' as polls;
import '../features/trips/step22_trips.dart' as trips;
import '../ui/app_theme.dart';
import '../ui/async_state_view.dart';
import 'step22_routes.dart';
import 'trip_actions.dart';

class TripDetailShell extends StatefulWidget {
  const TripDetailShell({super.key, required this.tripId});

  final String tripId;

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

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(trip.title, overflow: TextOverflow.ellipsis),
          actions: [
            PopupMenuButton<void>(
              tooltip: 'Trip options',
              itemBuilder: (context) => [
                PopupMenuItem<void>(
                  onTap: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => checklist.tripChecklistScreen(tripId),
                    ),
                  ),
                  child: const Text('Checklist'),
                ),
                PopupMenuItem<void>(
                  onTap: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => polls.tripPollsScreen(tripId),
                    ),
                  ),
                  child: const Text('Polls'),
                ),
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
          bottom: const TabBar(
            padding: EdgeInsets.symmetric(horizontal: AppSpacing.page),
            tabs: [
              Tab(text: 'Route'),
              Tab(text: 'Expenses'),
              Tab(text: 'Places'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            trips.tripRouteTab(tripId),
            expenses.expensesTripTab(tripId),
            discover.placesTripTab(tripId),
          ],
        ),
      ),
    );
  }
}
