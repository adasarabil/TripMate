import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/model_parsers.dart';
import '../models/trip_draft.dart';

/// Keeps each user's unfinished New Trip form on this device.
///
/// A draft is only a convenience, so no method throws: when the device
/// storage fails, the form simply starts empty.
abstract interface class TripDraftService {
  /// The saved draft of [uid], or null when it is missing, empty or broken.
  Future<TripDraft?> load(String uid);

  /// Replaces the draft of [uid]. An empty [draft] removes it.
  Future<void> save(String uid, TripDraft draft);

  Future<void> clear(String uid);
}

/// [TripDraftService] that stores one JSON text per user in
/// `shared_preferences`.
class SharedPrefsTripDraftService implements TripDraftService {
  /// The user ID is part of the key, so another account on the same device
  /// never sees this draft.
  static String keyFor(String uid) => 'draft_new_trip_$uid';

  @override
  Future<TripDraft?> load(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.get(keyFor(uid));
      if (saved is! String) return null;
      final draft = TripDraft.fromMap(parseMap(jsonDecode(saved)));
      return draft.isEmpty ? null : draft;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(String uid, TripDraft draft) async {
    if (draft.isEmpty) return clear(uid);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(keyFor(uid), jsonEncode(draft.toMap()));
    } catch (_) {}
  }

  @override
  Future<void> clear(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(keyFor(uid));
    } catch (_) {}
  }
}
