import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripmate/models/user_preferences.dart';
import 'package:tripmate/services/preferences_service.dart';

import '../helpers/fake_preferences_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a fresh install loads the defaults', () async {
    final prefs = await SharedPrefsPreferencesService().loadPreferences();
    expect(prefs, const UserPreferences.defaults());
  });

  test('saved settings are loaded again after a reload', () async {
    final service = SharedPrefsPreferencesService();
    await service.saveThemeMode(ThemeMode.dark);
    await service.saveLanguageCode('tr');
    await service.saveNotificationsEnabled(false);
    await service.saveDefaultCurrencyCode('gbp');

    // A new service reads the same device storage, as after an app restart.
    final reloaded = await SharedPrefsPreferencesService().loadPreferences();
    expect(
      reloaded,
      const UserPreferences(
        themeMode: ThemeMode.dark,
        languageCode: 'tr',
        notificationsEnabled: false,
        defaultCurrencyCode: 'GBP',
      ),
    );
  });

  test('values are stored under the documented keys', () async {
    final service = SharedPrefsPreferencesService();
    await service.saveThemeMode(ThemeMode.light);
    await service.saveNotificationsEnabled(false);

    final raw = await SharedPreferences.getInstance();
    expect(raw.getString(SharedPrefsPreferencesService.themeModeKey), 'light');
    expect(
      raw.getBool(SharedPrefsPreferencesService.notificationsEnabledKey),
      isFalse,
    );
  });

  test('unknown or wrong-typed stored values fall back to defaults', () async {
    SharedPreferences.setMockInitialValues({
      SharedPrefsPreferencesService.themeModeKey: 'sepia',
      SharedPrefsPreferencesService.languageCodeKey: 7,
      SharedPrefsPreferencesService.notificationsEnabledKey: 'yes',
      SharedPrefsPreferencesService.defaultCurrencyCodeKey: 'JPY',
    });
    final prefs = await SharedPrefsPreferencesService().loadPreferences();
    expect(prefs, const UserPreferences.defaults());
  });

  test('the last tab is loaded again after a reload', () async {
    expect(await SharedPrefsPreferencesService().loadLastTab(), isNull);
    await SharedPrefsPreferencesService().saveLastTab('groups');
    expect(await SharedPrefsPreferencesService().loadLastTab(), 'groups');
  });

  test('a blank or wrong-typed last tab is treated as missing', () async {
    for (final Object broken in ['  ', 3, true]) {
      SharedPreferences.setMockInitialValues({
        SharedPrefsPreferencesService.lastTabKey: broken,
      });
      expect(await SharedPrefsPreferencesService().loadLastTab(), isNull);
    }
  });

  test('unsupported codes are not saved as-is', () async {
    final service = SharedPrefsPreferencesService();
    await service.saveLanguageCode('fr');
    await service.saveDefaultCurrencyCode('JPY');

    final prefs = await service.loadPreferences();
    expect(prefs.languageCode, 'en');
    expect(prefs.defaultCurrencyCode, 'EUR');
  });

  test('the fake service keeps settings in memory and can fail', () async {
    final fake = FakePreferencesService();
    await fake.saveThemeMode(ThemeMode.dark);
    expect((await fake.loadPreferences()).themeMode, ThemeMode.dark);

    fake.loadError = StateError('offline');
    expect(fake.loadPreferences(), throwsStateError);

    fake.saveError = StateError('disk full');
    expect(fake.saveLanguageCode('tr'), throwsStateError);
    expect(fake.saved.languageCode, 'en');
  });
}
