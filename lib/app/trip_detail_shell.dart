import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/expense_store.dart';
import '../data/places_store.dart';
import '../data/trip_store.dart';
import '../features/discover/step22_discover.dart' as discover;
import '../features/expenses/step22_expenses.dart' as expenses;
import '../features/trips/step22_trips.dart' as trips;
import '../ui/app_theme.dart';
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
    final trip = context.select((TripStore store) => store.byId(tripId));
    if (trip == null) {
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
