import 'package:shared_preferences/shared_preferences.dart';

import '../models/model_parsers.dart';
import '../models/user_preferences.dart';

/// Reads and writes the settings and small UI state kept on this device.
abstract interface class PreferencesService {
  /// Loads saved settings. Missing or broken values use the defaults.
  Future<UserPreferences> loadPreferences();

  Future<void> saveThemeMode(ThemeMode mode);

  Future<void> saveLanguageCode(String code);

  Future<void> saveNotificationsEnabled(bool enabled);

  Future<void> saveDefaultCurrencyCode(String code);

  /// Name of the bottom tab that was open last, or null when none is saved
  /// or the saved value is broken.
  Future<String?> loadLastTab();

  Future<void> saveLastTab(String tab);
}

/// Thrown when the device refuses to store a setting.
class PreferencesSaveException implements Exception {
  const PreferencesSaveException(this.key);

  final String key;

  @override
  String toString() => 'PreferencesSaveException: could not save $key';
}

/// [PreferencesService] backed by `shared_preferences`.
class SharedPrefsPreferencesService implements PreferencesService {
  SharedPrefsPreferencesService({
    Future<SharedPreferences> Function()? instance,
  }) : _instance = instance ?? SharedPreferences.getInstance;

  static const themeModeKey = 'pref_theme_mode';
  static const languageCodeKey = 'pref_language_code';
  static const notificationsEnabledKey = 'pref_notifications_enabled';
  static const defaultCurrencyCodeKey = 'pref_default_currency_code';
  static const lastTabKey = 'state_last_tab';

  final Future<SharedPreferences> Function() _instance;

  @override
  Future<UserPreferences> loadPreferences() async {
    final prefs = await _instance();
    // `get` returns the raw value, so a value saved with the wrong type is
    // parsed to the default instead of throwing a cast error.
    return UserPreferences.fromMap({
      'themeMode': prefs.get(themeModeKey),
      'languageCode': prefs.get(languageCodeKey),
      'notificationsEnabled': prefs.get(notificationsEnabledKey),
      'defaultCurrencyCode': prefs.get(defaultCurrencyCodeKey),
    });
  }

  @override
  Future<void> saveThemeMode(ThemeMode mode) =>
      _setString(themeModeKey, UserPreferences.formatThemeMode(mode));

  @override
  Future<void> saveLanguageCode(String code) =>
      _setString(languageCodeKey, UserPreferences.parseLanguageCode(code));

  @override
  Future<void> saveNotificationsEnabled(bool enabled) async {
    final prefs = await _instance();
    if (!await prefs.setBool(notificationsEnabledKey, enabled)) {
      throw const PreferencesSaveException(notificationsEnabledKey);
    }
  }

  @override
  Future<void> saveDefaultCurrencyCode(String code) => _setString(
    defaultCurrencyCodeKey,
    UserPreferences.parseCurrencyCode(code),
  );

  @override
  Future<String?> loadLastTab() async {
    final prefs = await _instance();
    return parseOptionalString(prefs.get(lastTabKey));
  }

  @override
  Future<void> saveLastTab(String tab) => _setString(lastTabKey, tab);

  Future<void> _setString(String key, String value) async {
    final prefs = await _instance();
    if (!await prefs.setString(key, value)) {
      throw PreferencesSaveException(key);
    }
  }
}
