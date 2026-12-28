import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/auth_provider.dart';
import '../data/connection_store.dart';
import '../data/expense_store.dart';
import '../data/group_store.dart';
import '../data/places_store.dart';
import '../data/settings_provider.dart';
import '../data/trip_store.dart';
import '../data/user_store.dart';
import '../features/discover/step22_discover.dart' as discover;
import '../features/expenses/step22_expenses.dart' as expenses;
import '../features/groups/step22_groups.dart' as groups;
import '../features/trips/step22_trips.dart' as trips;
import '../services/trip_draft_service.dart';
import '../ui/app_feedback.dart';
import '../ui/app_theme.dart';
import 'auth_gate.dart';
import 'auth_screen.dart';
import 'main_shell.dart';
import 'trip_detail_shell.dart';
import 'verify_email_screen.dart';

abstract final class AppRoute {
  static const welcome = '/';
  static const logIn = '/login';
  static const signUp = '/signup';
  static const home = '/home';

  static const createTrip = '/trips/new';
  static const tripDetail = '/trips/detail';
  static const tripExpenses = '/trips/expenses';
  static const editCityStop = '/trips/city/edit';
  static const itinerary = '/trips/city/itinerary';
  static const addActivity = '/trips/city/activity/new';
  static const transportOptions = '/trips/transport';
  static const addTransportOption = '/trips/transport/new';
  static const addExpense = '/trips/expense/new';
  static const settleUp = '/trips/settle';
  static const addPlaceLog = '/trips/places/new';
  static const nearby = '/trips/nearby';

  static const groupDetail = '/groups/detail';
  static const joinGroup = '/groups/join';
  static const settings = '/settings';

  static const _publicRoutes = {welcome, logIn, signUp};

  static Route<dynamic> generate(RouteSettings route) {
    Widget build(BuildContext context) => _screenFor(context, route);

    // These feature routes may return the ID of the new or joined record.
    if (route.name == createTrip || route.name == joinGroup) {
      return MaterialPageRoute<String>(settings: route, builder: build);
    }
    return MaterialPageRoute<void>(settings: route, builder: build);
  }

  static void openHome(BuildContext context) {
    context.read<SettingsProvider>().selectTab(AppMainTab.trips);
    Navigator.pushNamedAndRemoveUntil<void>(context, home, (_) => false);
  }

  /// Clears active Firestore store subscriptions before signing out so listeners
  /// never emit permission errors, then sends the user back to the login screen.
  /// The user's cached records and unfinished New Trip form are removed from
  /// the device. Changes that were not sent yet would be lost with them, so
  /// the user is asked first.
  ///
  /// Calling it again while it still runs does nothing: a second run would
  /// ask twice and could start Firestore again while its cache is cleared.
  static Future<void> logOut(BuildContext context) async {
    if (_loggingOut) return;
    _loggingOut = true;
    try {
      await _logOut(context);
    } finally {
      _loggingOut = false;
    }
  }

  static var _loggingOut = false;

  static Future<void> _logOut(BuildContext context) async {
    final connection = context.read<ConnectionStore>();
    if (await connection.hasUnsentChanges()) {
      if (!context.mounted || !await _confirmLosingChanges(context)) return;
    }
    if (!context.mounted) return;

    final messenger = ScaffoldMessenger.maybeOf(context);
    final colorScheme = Theme.of(context).colorScheme;
    final navigator = Navigator.of(context);
    final auth = context.read<AuthProvider>();
    final settings = context.read<SettingsProvider>();
    final expenseStore = context.read<ExpenseStore>();
    final placesStore = context.read<PlacesStore>();
    final tripStore = context.read<TripStore>();
    final groupStore = context.read<GroupStore>();
    final userStore = context.read<UserStore>();
    final drafts = context.read<TripDraftService>();
    final uid = auth.currentUid;

    connection.clear();
    expenseStore.clear();
    placesStore.clear();
    tripStore.clear();
    groupStore.clear();
    userStore.clear();
    if (uid != null) unawaited(drafts.clear(uid));

    await auth.signOut();
    settings.selectTab(AppMainTab.trips);

    if (navigator.mounted) {
      navigator.pushNamedAndRemoveUntil<void>(logIn, (_) => false);
    }
    if (messenger != null && messenger.mounted) {
      showAppSnackBarOn(messenger, 'Signed out.', colorScheme: colorScheme);
    }
  }

  static Future<bool> _confirmLosingChanges(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Changes not sent yet'),
        content: const Text(
          'Some changes are only saved on this device. If you log out now, '
          'they will be lost. Connect to the internet to send them first.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Stay logged in'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Log out anyway'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  static Widget _screenFor(BuildContext context, RouteSettings route) {
    if (_publicRoutes.contains(route.name)) {
      return switch ((route.name, route.arguments)) {
        (welcome, null) => const AuthGate(),
        (logIn, null) => const AuthScreen.logIn(),
        (signUp, null) => const AuthScreen.signUp(),
        _ => const UnavailableScreen(),
      };
    }

    return _ProtectedRouteGuard(
      builder: (context) {
        bool hasTrip(String id) => context.read<TripStore>().byId(id) != null;
        bool canOpenGroup(String id) {
          final store = context.read<GroupStore>();
          return store.byId(id) != null ||
              store.isLoading ||
              store.errorMessage != null;
        }

        return switch ((route.name, route.arguments)) {
          (home, null) => const MainShell(),
          (createTrip, null) => trips.createTripScreen(),
          (tripDetail, String id) => TripDetailShell(tripId: id),
          (tripExpenses, String id) => TripDetailShell(
            tripId: id,
            openExpenses: true,
          ),
          (editCityStop, CityEditArgs args) when hasTrip(args.tripId) =>
            trips.editCityStopScreen(args),
          (itinerary, CityStopArgs args) when hasTrip(args.tripId) =>
            discover.itineraryScreen(args),
          (addActivity, ActivityArgs args) when hasTrip(args.tripId) =>
            discover.addActivityScreen(args),
          (transportOptions, LegArgs args) when hasTrip(args.tripId) =>
            trips.transportOptionsScreen(args),
          (addTransportOption, LegArgs args) when hasTrip(args.tripId) =>
            trips.addTransportOptionScreen(args),
          (addExpense, ExpenseFormArgs args) when hasTrip(args.tripId) =>
            expenses.addExpenseScreen(args),
          (addExpense, String id) when hasTrip(id) => expenses.addExpenseScreen(
            ExpenseFormArgs(id),
          ),
          (settleUp, String id) when hasTrip(id) => expenses.settleUpScreen(id),
          (addPlaceLog, PlaceFormArgs args) when hasTrip(args.tripId) =>
            discover.addPlaceLogScreen(args),
          (nearby, CityStopArgs args) when hasTrip(args.tripId) =>
            discover.nearbyScreen(args),
          (groupDetail, String id) when canOpenGroup(id) =>
            groups.groupDetailScreen(id),
          (joinGroup, null) => groups.joinGroupScreen(),
          (settings, null) => groups.settingsScreen(),
          _ => const UnavailableScreen(),
        };
      },
    );
  }
}

class _ProtectedRouteGuard extends StatelessWidget {
  const _ProtectedRouteGuard({required this.builder});

  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    final (status, unverified) = context.select(
      (AuthProvider auth) => (auth.status, auth.needsEmailVerification),
    );
    return switch (status) {
      AuthStatus.initializing => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      AuthStatus.unauthenticated => const AuthScreen.logIn(),
      AuthStatus.authenticated when unverified => const VerifyEmailScreen(),
      AuthStatus.authenticated => builder(context),
    };
  }
}

class CityStopArgs {
  const CityStopArgs(this.tripId, this.stopId);

  final String tripId;
  final String stopId;
}

class CityEditArgs {
  const CityEditArgs(this.tripId, [this.stopId]);

  final String tripId;
  final String? stopId;
}

class ActivityArgs {
  const ActivityArgs(this.tripId, this.stopId, this.day, [this.activity]);

  /// Opens the form to edit an existing [activity].
  ActivityArgs.edit(Activity activity)
    : this(activity.tripId, activity.stopId, activity.start, activity);

  final String tripId;
  final String stopId;
  final DateTime day;

  /// The activity being edited, or null when adding a new one.
  final Activity? activity;
}

class LegArgs {
  const LegArgs(this.tripId, this.fromStopId, this.toStopId);

  final String tripId;
  final String fromStopId;
  final String toStopId;
}

class ExpenseFormArgs {
  const ExpenseFormArgs(this.tripId, [this.expenseId]);

  final String tripId;
  final String? expenseId;
}

class PlaceFormArgs {
  const PlaceFormArgs(this.tripId, [this.stopId, this.place, this.log]);

  /// Opens the form to edit an existing [log].
  PlaceFormArgs.edit(PlaceLog log) : this(log.tripId, log.stopId, null, log);

  final String tripId;
  final String? stopId;
  final NearbyPlace? place;

  /// The log being edited, or null when adding a new one.
  final PlaceLog? log;
}

class UnavailableScreen extends StatelessWidget {
  const UnavailableScreen({
    super.key,
    this.message = 'This page could not be opened.',
  });

  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Page unavailable')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.page),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: AppSpacing.md),
              OutlinedButton(
                onPressed: () {
                  final navigator = Navigator.of(context);
                  if (navigator.canPop()) {
                    navigator.pop();
                  } else {
                    AppRoute.openHome(context);
                  }
                },
                child: const Text('Go back'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
