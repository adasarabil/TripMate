import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/auth_provider.dart';
import '../data/expense_store.dart';
import '../data/settings_provider.dart';
import '../data/trip_store.dart';
import '../data/user_store.dart';
import '../features/expenses/expenses_common.dart' show ExpenseFormat;
import '../features/trips/trip_format.dart';
import '../models/models.dart';
import '../services/notification_service.dart';
import '../services/service_lookup.dart';

/// Local time of day at which "tomorrow" reminders are shown.
const reminderHour = 18;

/// The phone keeps at most this many scheduled reminders (iOS allows 64).
const maxReminders = 60;

/// Reminders for every upcoming trip, soonest first:
///
/// - the evening before the trip starts;
/// - the evening before each move to the next city, with the cheapest saved
///   transport option when there is one.
///
/// [transportLoaded] tells whether a trip's transport options are known;
/// when they are not, a leg without an option is not called empty.
/// Only reminders after [now] are returned.
List<TripReminder> buildTripReminders(
  List<Trip> trips, {
  required List<RouteLeg> Function(String tripId) legsOf,
  required bool Function(String tripId) transportLoaded,
  required DateTime now,
}) {
  final reminders = <TripReminder>[];
  for (final trip in trips) {
    if (trip.stops.isNotEmpty) {
      final first = trip.stops.first;
      reminders.add(
        TripReminder(
          id: reminderId(trip.id, 'start'),
          at: _eveningBefore(trip.start),
          title: '${trip.title} starts tomorrow',
          body:
              'First stop: ${first.name}'
              '${first.hotelName.isEmpty ? '' : ' · ${first.hotelName}'}',
        ),
      );
    }
    for (final leg in legsOf(trip.id)) {
      final option = leg.cheapest;
      final body = option == null
          ? (transportLoaded(trip.id)
                ? 'No transport saved yet. Compare options in TripMate.'
                : 'Check your transport options in TripMate.')
          : '${option.mode.label} at ${TripFormat.time(option.departure)}'
                '${option.company.isEmpty ? '' : ' · ${option.company}'}'
                ' · ${ExpenseFormat.money(option.priceMinor, trip.currencyCode)}';
      reminders.add(
        TripReminder(
          id: reminderId(trip.id, 'leg-${leg.from.id}-${leg.to.id}'),
          at: _eveningBefore(leg.from.departure),
          title: 'Tomorrow: ${leg.from.name} → ${leg.to.name}',
          body: body,
        ),
      );
    }
  }
  final upcoming = reminders.where((r) => r.at.isAfter(now)).toList()
    ..sort((a, b) {
      final byTime = a.at.compareTo(b.at);
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
  return upcoming.take(maxReminders).toList();
}

/// A stable positive notification ID for [key] of trip [tripId].
int reminderId(String tripId, String key) {
  // FNV-1a, so the ID is the same on every run (String.hashCode is not
  // guaranteed to be).
  var hash = 0x811c9dc5;
  for (final unit in '$tripId/$key'.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

DateTime _eveningBefore(DateTime day) =>
    DateTime(day.year, day.month, day.day - 1, reminderHour);

/// Finds expenses that other members added while the app is open.
///
/// The first list seen for a trip is only remembered, so opening the app
/// never announces old expenses.
class ExpenseActivityTracker {
  final _seen = <String, Set<String>>{};

  /// Expenses in [expenses] that were not there before and were paid by
  /// someone other than [userId].
  List<Expense> newFromOthers(
    String tripId,
    List<Expense> expenses,
    String userId,
  ) {
    final ids = {for (final expense in expenses) expense.id};
    final seen = _seen[tripId];
    _seen[tripId] = ids;
    if (seen == null) return const [];
    return [
      for (final expense in expenses)
        if (!seen.contains(expense.id) && expense.paidByUserId != userId)
          expense,
    ];
  }

  /// Forgets every trip, for example after logging out.
  void clear() => _seen.clear();
}

/// Keeps the phone's notifications in step with the signed-in user's trips
/// while the main screens are open:
///
/// - schedules [buildTripReminders] again whenever the trips change;
/// - shows a notification when another member adds an expense to a trip
///   whose expenses are loaded;
/// - cancels reminders when notifications are turned off or the user logs
///   out.
///
/// Everything follows the Notifications switch in the profile settings.
class TripNotificationsHost extends StatefulWidget {
  const TripNotificationsHost({super.key, required this.child});

  final Widget child;

  @override
  State<TripNotificationsHost> createState() => _TripNotificationsHostState();
}

class _TripNotificationsHostState extends State<TripNotificationsHost> {
  late final NotificationService _service;
  late final TripStore _trips;
  late final ExpenseStore _expenses;
  late final SettingsProvider _settings;
  late final AuthProvider _auth;
  final _activity = ExpenseActivityTracker();

  /// What was scheduled last, so unchanged reminders are not sent again.
  List<TripReminder>? _scheduled;

  @override
  void initState() {
    super.initState();
    _service = readServiceOr<NotificationService>(
      context,
      defaultNotificationService,
    );
    _trips = context.read<TripStore>()..addListener(_sync);
    _expenses = context.read<ExpenseStore>()..addListener(_sync);
    _settings = context.read<SettingsProvider>()..addListener(_sync);
    _auth = context.read<AuthProvider>()..addListener(_sync);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sync();
    });
  }

  @override
  void dispose() {
    _trips.removeListener(_sync);
    _expenses.removeListener(_sync);
    _settings.removeListener(_sync);
    _auth.removeListener(_sync);
    // Reminders belong to the signed-in user only.
    if (!_auth.isAuthenticated) _service.cancelReminders().ignore();
    super.dispose();
  }

  void _sync() {
    if (!mounted) return;
    final userId = _auth.isAuthenticated ? _auth.currentUid : null;
    if (userId == null || !_settings.notificationsEnabled) {
      _activity.clear();
      if (_scheduled == null || _scheduled!.isNotEmpty) {
        _scheduled = const [];
        _service.cancelReminders().ignore();
      }
      return;
    }

    final reminders = buildTripReminders(
      _trips.trips,
      legsOf: _trips.legsOf,
      transportLoaded: (id) =>
          !_trips.isTransportLoading(id) && _trips.transportError(id) == null,
      now: DateTime.now(),
    );
    if (!_sameReminders(reminders, _scheduled)) {
      _scheduled = reminders;
      _service.scheduleReminders(reminders).ignore();
    }

    for (final trip in _trips.trips) {
      if (_expenses.isLoading(trip.id)) continue;
      final added = _activity.newFromOthers(
        trip.id,
        _expenses.expensesFor(trip.id),
        userId,
      );
      for (final expense in added) {
        final users = context.read<UserStore>();
        _service
            .show(
              id: reminderId(trip.id, 'expense-${expense.id}'),
              title:
                  '${users.firstNameOf(expense.paidByUserId)} added an expense',
              body:
                  '${expense.description} · '
                  '${ExpenseFormat.money(expense.amountMinor, trip.currencyCode)}'
                  ' · ${trip.title}',
            )
            .ignore();
      }
    }
  }

  static bool _sameReminders(List<TripReminder> a, List<TripReminder>? b) {
    if (b == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
