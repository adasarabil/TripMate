import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Remembers when the user last opened the notification list, on this
/// device, so the bell can count what is new since then.
class NotificationSeenStore extends ChangeNotifier {
  NotificationSeenStore._();

  static final instance = NotificationSeenStore._();

  static const _key = 'notifications_last_seen';

  DateTime? _lastSeen;
  var _loaded = false;

  DateTime? get lastSeen => _lastSeen;

  /// Reads the saved time once. Without storage (tests, private mode) the
  /// time simply starts empty.
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_key);
      _lastSeen = saved == null ? null : DateTime.tryParse(saved);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> markSeen(DateTime time) async {
    _lastSeen = time;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, time.toIso8601String());
    } catch (_) {}
  }

  /// Forgets the time, for example after logging out.
  @visibleForTesting
  void reset() {
    _lastSeen = null;
    _loaded = false;
  }
}
