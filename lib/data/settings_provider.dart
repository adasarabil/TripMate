import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/user_preferences.dart';
import '../services/preferences_service.dart';

/// Top-level bottom navigation tabs inside the signed-in shell.
enum AppMainTab {
  trips,
  groups,
  expenses,
  profile;

  /// Reads a saved tab name. Missing or unknown names are [trips].
  static AppMainTab fromName(String? name) {
    for (final tab in values) {
      if (tab.name == name) return tab;
    }
    return trips;
  }
}

/// App settings saved on this device, plus the selected bottom tab.
///
/// Settings are loaded once with [load]. Each setter updates the screen
/// right away, then saves; if saving fails the old value comes back and the
/// error is rethrown so the caller can show it. The selected tab is saved
/// too, so the app opens where the user left it.
class SettingsProvider extends ChangeNotifier {
  SettingsProvider(this._service);

  final PreferencesService _service;

  UserPreferences _preferences = const UserPreferences.defaults();
  AppMainTab _currentTab = AppMainTab.trips;

  /// Set once a tab was chosen in this session, so a slow [load] does not
  /// move the user back to the saved tab.
  bool _tabChosen = false;
  bool _isLoading = false;
  bool _hasLoaded = false;
  String? _errorMessage;

  UserPreferences get preferences => _preferences;
  ThemeMode get themeMode => _preferences.themeMode;
  String get languageCode => _preferences.languageCode;
  bool get notificationsEnabled => _preferences.notificationsEnabled;
  String get defaultCurrencyCode => _preferences.defaultCurrencyCode;
  AppMainTab get currentTab => _currentTab;
  bool get isLoading => _isLoading;
  bool get hasLoaded => _hasLoaded;
  String? get errorMessage => _errorMessage;

  /// Loads saved settings. Calling it again after a successful load does
  /// nothing; use [retry] after an error.
  Future<void> load() async {
    if (_hasLoaded || _isLoading) return;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      _preferences = await _service.loadPreferences();
      final savedTab = AppMainTab.fromName(await _service.loadLastTab());
      if (!_tabChosen) _currentTab = savedTab;
      _hasLoaded = true;
    } catch (_) {
      _errorMessage = 'Could not load your settings.';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Tries [load] again after it failed.
  Future<void> retry() {
    _hasLoaded = false;
    return load();
  }

  /// Opens [tab] and remembers it for the next app start.
  void selectTab(AppMainTab tab) {
    _tabChosen = true;
    if (_currentTab == tab) return;
    _currentTab = tab;
    notifyListeners();
    unawaited(_saveTab(tab));
  }

  Future<void> _saveTab(AppMainTab tab) async {
    try {
      await _service.saveLastTab(tab.name);
    } catch (_) {
      // Only the next start is affected: it opens the default tab.
    }
  }

  Future<void> setThemeMode(ThemeMode mode) => _update(
    _preferences.copyWith(themeMode: mode),
    () => _service.saveThemeMode(mode),
  );

  Future<void> setLanguageCode(String code) {
    final next = UserPreferences.parseLanguageCode(code);
    return _update(
      _preferences.copyWith(languageCode: next),
      () => _service.saveLanguageCode(next),
    );
  }

  Future<void> setNotificationsEnabled(bool enabled) => _update(
    _preferences.copyWith(notificationsEnabled: enabled),
    () => _service.saveNotificationsEnabled(enabled),
  );

  Future<void> setDefaultCurrencyCode(String code) {
    final next = UserPreferences.parseCurrencyCode(code);
    return _update(
      _preferences.copyWith(defaultCurrencyCode: next),
      () => _service.saveDefaultCurrencyCode(next),
    );
  }

  Future<void> _update(
    UserPreferences next,
    Future<void> Function() save,
  ) async {
    if (next == _preferences) return;
    final previous = _preferences;
    _preferences = next;
    notifyListeners();
    try {
      await save();
    } catch (_) {
      _preferences = previous;
      notifyListeners();
      rethrow;
    }
  }
}
