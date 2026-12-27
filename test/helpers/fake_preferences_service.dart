import 'package:tripmate/models/user_preferences.dart';
import 'package:tripmate/services/preferences_service.dart';

/// In-memory [PreferencesService] for widget and provider tests.
class FakePreferencesService implements PreferencesService {
  FakePreferencesService([this.saved = const UserPreferences.defaults()]);

  /// What a reload would return.
  UserPreferences saved;

  /// Name of the tab a reload would open.
  String? savedTab;

  /// When set, [loadPreferences] throws it.
  Object? loadError;

  /// When set, every save throws it.
  Object? saveError;

  int loadCount = 0;
  int saveCount = 0;

  @override
  Future<UserPreferences> loadPreferences() async {
    loadCount++;
    if (loadError != null) throw loadError!;
    return saved;
  }

  @override
  Future<void> saveThemeMode(ThemeMode mode) =>
      _save(saved.copyWith(themeMode: mode));

  @override
  Future<void> saveLanguageCode(String code) =>
      _save(saved.copyWith(languageCode: code));

  @override
  Future<void> saveNotificationsEnabled(bool enabled) =>
      _save(saved.copyWith(notificationsEnabled: enabled));

  @override
  Future<void> saveDefaultCurrencyCode(String code) =>
      _save(saved.copyWith(defaultCurrencyCode: code));

  @override
  Future<String?> loadLastTab() async => savedTab;

  @override
  Future<void> saveLastTab(String tab) async {
    if (saveError != null) throw saveError!;
    savedTab = tab;
  }

  Future<void> _save(UserPreferences next) async {
    saveCount++;
    if (saveError != null) throw saveError!;
    saved = next;
  }
}
