import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/model_parsers.dart';

/// A REST answer saved on this device and when it was received.
typedef SavedResponse = ({Map<String, dynamic> data, DateTime savedAt});

/// Keeps the last successful REST answers in `shared_preferences`, so they
/// can be shown when a later request fails.
///
/// No method throws: a missing or broken entry counts as not saved.
class ResponseCache {
  const ResponseCache({this._now = DateTime.now});

  final DateTime Function() _now;

  /// Every key starts with this, so [clear] finds them all.
  static const prefix = 'cache_';

  Future<void> save(String key, Map<String, dynamic> data) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$prefix$key',
        jsonEncode({'savedAt': formatDateTimeUtc(_now()), 'data': data}),
      );
    } catch (_) {}
  }

  Future<SavedResponse?> load(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.get('$prefix$key');
      if (saved is! String) return null;
      final entry = parseMap(jsonDecode(saved));
      final savedAt = parseOptionalDateTime(entry['savedAt']);
      final data = parseMap(entry['data']);
      if (savedAt == null || data.isEmpty) return null;
      return (data: data, savedAt: savedAt);
    } catch (_) {
      return null;
    }
  }

  /// Removes every saved answer, for example after logout.
  Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().toList()) {
        if (key.startsWith(prefix)) await prefs.remove(key);
      }
    } catch (_) {}
  }
}
