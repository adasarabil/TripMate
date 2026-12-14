import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// A notification shown at a set time, such as the evening before a city
/// change.
@immutable
class TripReminder {
  const TripReminder({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
  });

  /// Stable ID, so rescheduling replaces the same reminder.
  final int id;
  final DateTime at;
  final String title;
  final String body;

  @override
  bool operator ==(Object other) =>
      other is TripReminder &&
      other.id == id &&
      other.at == at &&
      other.title == title &&
      other.body == body;

  @override
  int get hashCode => Object.hash(id, at, title, body);
}

/// Shows notifications on this device.
abstract interface class NotificationService {
  /// Replaces every scheduled reminder with [reminders].
  Future<void> scheduleReminders(List<TripReminder> reminders);

  /// Shows a notification now.
  Future<void> show({
    required int id,
    required String title,
    required String body,
  });

  /// Removes every scheduled reminder, for example after logging out or
  /// turning notifications off.
  Future<void> cancelReminders();
}

/// [NotificationService] backed by flutter_local_notifications. Reminders
/// are kept by the phone, so they arrive even when the app is closed.
///
/// Failures (no permission, unsupported platform, tests) are logged and
/// ignored: notifications are a bonus and must never break the app.
class LocalNotificationService implements NotificationService {
  LocalNotificationService({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  Future<bool>? _ready;

  static const _reminderDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'trip-reminders',
      'Trip reminders',
      channelDescription: 'The evening before a trip starts or moves on.',
      importance: Importance.high,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(),
  );

  static const _activityDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'trip-activity',
      'Group activity',
      channelDescription: 'New expenses added by your trip group.',
    ),
    iOS: DarwinNotificationDetails(),
  );

  Future<bool> _init() => _ready ??= () async {
    try {
      tz_data.initializeTimeZones();
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(),
        ),
      );
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
      return true;
    } catch (error) {
      debugPrint('Notifications are not available: $error');
      return false;
    }
  }();

  @override
  Future<void> scheduleReminders(List<TripReminder> reminders) async {
    if (!await _init()) return;
    try {
      await _plugin.cancelAllPendingNotifications();
      for (final reminder in reminders) {
        await _plugin.zonedSchedule(
          id: reminder.id,
          title: reminder.title,
          body: reminder.body,
          // An absolute moment, so no local time zone database is needed.
          scheduledDate: tz.TZDateTime.from(reminder.at.toUtc(), tz.UTC),
          notificationDetails: _reminderDetails,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    } catch (error) {
      debugPrint('Could not schedule trip reminders: $error');
    }
  }

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
  }) async {
    if (!await _init()) return;
    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: _activityDetails,
      );
    } catch (error) {
      debugPrint('Could not show a notification: $error');
    }
  }

  @override
  Future<void> cancelReminders() async {
    if (!await _init()) return;
    try {
      await _plugin.cancelAllPendingNotifications();
    } catch (error) {
      debugPrint('Could not cancel trip reminders: $error');
    }
  }
}

/// Shared by the whole app.
final defaultNotificationService = LocalNotificationService();
