import 'package:flutter_test/flutter_test.dart';
import 'package:tripmate/data/settings_provider.dart';
import 'package:tripmate/models/user_preferences.dart';

import '../helpers/fake_preferences_service.dart';

void main() {
  test('starts with defaults and loads saved settings', () async {
    final service = FakePreferencesService(
      const UserPreferences(
        themeMode: ThemeMode.dark,
        languageCode: 'tr',
        notificationsEnabled: false,
        defaultCurrencyCode: 'TRY',
      ),
    );
    final provider = SettingsProvider(service);
    expect(provider.themeMode, ThemeMode.system);
    expect(provider.hasLoaded, isFalse);

    final states = <bool>[];
    provider.addListener(() => states.add(provider.isLoading));
    await provider.load();

    expect(states, [true, false]);
    expect(provider.hasLoaded, isTrue);
    expect(provider.errorMessage, isNull);
    expect(provider.themeMode, ThemeMode.dark);
    expect(provider.languageCode, 'tr');
    expect(provider.notificationsEnabled, isFalse);
    expect(provider.defaultCurrencyCode, 'TRY');
  });

  test('load runs once; retry loads again after an error', () async {
    final service = FakePreferencesService()..loadError = StateError('io');
    final provider = SettingsProvider(service);

    await provider.load();
    expect(provider.errorMessage, 'Could not load your settings.');
    expect(provider.hasLoaded, isFalse);
    expect(provider.isLoading, isFalse);
    expect(provider.themeMode, ThemeMode.system);

    service.loadError = null;
    await provider.retry();
    expect(provider.errorMessage, isNull);
    expect(provider.hasLoaded, isTrue);

    await provider.load();
    expect(service.loadCount, 2);
  });

  test('setters update the value and save it', () async {
    final service = FakePreferencesService();
    final provider = SettingsProvider(service);
    var notified = 0;
    provider.addListener(() => notified++);

    await provider.setThemeMode(ThemeMode.light);
    await provider.setLanguageCode(' TR ');
    await provider.setNotificationsEnabled(false);
    await provider.setDefaultCurrencyCode('usd');

    expect(provider.themeMode, ThemeMode.light);
    expect(provider.languageCode, 'tr');
    expect(provider.notificationsEnabled, isFalse);
    expect(provider.defaultCurrencyCode, 'USD');
    expect(service.saved, provider.preferences);
    expect(notified, 4);
  });

  test('setting the same value does not save again', () async {
    final service = FakePreferencesService();
    final provider = SettingsProvider(service);
    await provider.setThemeMode(ThemeMode.system);
    expect(service.saveCount, 0);
  });

  test('a failed save restores the old value and rethrows', () async {
    final service = FakePreferencesService()..saveError = StateError('full');
    final provider = SettingsProvider(service);

    await expectLater(provider.setThemeMode(ThemeMode.dark), throwsStateError);
    expect(provider.themeMode, ThemeMode.system);
    expect(service.saved.themeMode, ThemeMode.system);
  });

  test('selectTab changes the bottom tab once', () {
    final provider = SettingsProvider(FakePreferencesService());
    var notified = 0;
    provider.addListener(() => notified++);

    provider.selectTab(AppMainTab.groups);
    provider.selectTab(AppMainTab.groups);
    expect(provider.currentTab, AppMainTab.groups);
    expect(notified, 1);
  });

  test('the selected tab is open again after a restart', () async {
    final service = FakePreferencesService();
    final provider = SettingsProvider(service);
    await provider.load();
    provider.selectTab(AppMainTab.expenses);
    await pumpEventQueue();

    final restarted = SettingsProvider(service);
    await restarted.load();
    expect(restarted.currentTab, AppMainTab.expenses);
  });

  test('a missing or unknown saved tab opens Trips', () async {
    for (final saved in [null, '', 'budget']) {
      final service = FakePreferencesService()..savedTab = saved;
      final provider = SettingsProvider(service);
      await provider.load();
      expect(provider.currentTab, AppMainTab.trips, reason: 'saved: $saved');
      expect(provider.errorMessage, isNull);
    }
  });

  test('a tab chosen while settings load is not replaced', () async {
    final service = FakePreferencesService()..savedTab = 'groups';
    final provider = SettingsProvider(service);
    final loading = provider.load();
    provider.selectTab(AppMainTab.trips);
    await loading;
    expect(provider.currentTab, AppMainTab.trips);
  });

  test('the tab still changes when it cannot be saved', () async {
    final service = FakePreferencesService()..saveError = StateError('full');
    final provider = SettingsProvider(service);
    provider.selectTab(AppMainTab.profile);
    await pumpEventQueue();
    expect(provider.currentTab, AppMainTab.profile);
    expect(service.savedTab, isNull);
  });
}
