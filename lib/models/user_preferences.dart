import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import 'model_parsers.dart';

export 'package:material_ui/material_ui.dart' show ThemeMode;

/// Settings saved on this device: theme, language, notifications and the
/// default currency for new trips.
@immutable
class UserPreferences {
  const UserPreferences({
    required this.themeMode,
    required this.languageCode,
    required this.notificationsEnabled,
    required this.defaultCurrencyCode,
  });

  const UserPreferences.defaults()
    : themeMode = ThemeMode.system,
      languageCode = defaultLanguageCode,
      notificationsEnabled = true,
      defaultCurrencyCode = defaultCurrency;

  static const defaultLanguageCode = 'en';
  static const defaultCurrency = 'EUR';
  static const supportedLanguageCodes = ['en', 'tr'];
  static const supportedCurrencyCodes = ['EUR', 'USD', 'GBP', 'TRY'];

  final ThemeMode themeMode;
  final String languageCode;
  final bool notificationsEnabled;
  final String defaultCurrencyCode;

  /// Reads `'light'`, `'dark'` or `'system'`. Anything else is
  /// [ThemeMode.system].
  static ThemeMode parseThemeMode(dynamic value) {
    return switch (parseString(value).toLowerCase()) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  static String formatThemeMode(ThemeMode mode) => mode.name;

  /// Returns a supported language code, or English for unknown values.
  static String parseLanguageCode(dynamic value) {
    final code = parseString(value).toLowerCase();
    return supportedLanguageCodes.contains(code) ? code : defaultLanguageCode;
  }

  /// Returns a supported currency code, or EUR for unknown values.
  static String parseCurrencyCode(dynamic value) {
    final code = parseString(value).toUpperCase();
    return supportedCurrencyCodes.contains(code) ? code : defaultCurrency;
  }

  factory UserPreferences.fromMap(Map<String, dynamic> map) {
    return UserPreferences(
      themeMode: parseThemeMode(map['themeMode']),
      languageCode: parseLanguageCode(map['languageCode']),
      notificationsEnabled: parseBool(
        map['notificationsEnabled'],
        fallback: true,
      ),
      defaultCurrencyCode: parseCurrencyCode(map['defaultCurrencyCode']),
    );
  }

  factory UserPreferences.fromJson(Map<String, dynamic> json) =>
      UserPreferences.fromMap(json);

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'themeMode': formatThemeMode(themeMode),
      'languageCode': languageCode,
      'notificationsEnabled': notificationsEnabled,
      'defaultCurrencyCode': defaultCurrencyCode,
    };
  }

  Map<String, dynamic> toJson() => toMap();

  UserPreferences copyWith({
    ThemeMode? themeMode,
    String? languageCode,
    bool? notificationsEnabled,
    String? defaultCurrencyCode,
  }) {
    return UserPreferences(
      themeMode: themeMode ?? this.themeMode,
      languageCode: languageCode ?? this.languageCode,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      defaultCurrencyCode: defaultCurrencyCode ?? this.defaultCurrencyCode,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is UserPreferences &&
            themeMode == other.themeMode &&
            languageCode == other.languageCode &&
            notificationsEnabled == other.notificationsEnabled &&
            defaultCurrencyCode == other.defaultCurrencyCode;
  }

  @override
  int get hashCode => Object.hash(
    themeMode,
    languageCode,
    notificationsEnabled,
    defaultCurrencyCode,
  );
}
