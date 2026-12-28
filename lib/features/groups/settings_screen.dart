import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/settings_provider.dart';
import '../../ui/app_feedback.dart';
import '../../ui/app_theme.dart';
import '../../ui/async_state_view.dart';

const _themeLabels = {
  ThemeMode.system: 'System',
  ThemeMode.light: 'Light',
  ThemeMode.dark: 'Dark',
};

const _languageLabels = {'en': 'English', 'tr': 'Türkçe'};

/// 22 · Settings, opened from the Profile gear.
///
/// Values come from [SettingsProvider] and are saved on the device.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  void initState() {
    super.initState();
    // Loads once; later calls return right away.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<SettingsProvider>().load();
    });
  }

  /// Runs a save and shows a SnackBar on success or failure.
  Future<void> _save(Future<void> Function() action) async {
    final settings = context.read<SettingsProvider>();
    final before = settings.preferences;
    final messenger = ScaffoldMessenger.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    try {
      await action();
      if (settings.preferences != before) {
        showAppSnackBarOn(
          messenger,
          'Preferences saved.',
          colorScheme: colorScheme,
        );
      }
    } catch (_) {
      showAppSnackBarOn(
        messenger,
        'Could not save the setting.',
        isError: true,
        colorScheme: colorScheme,
      );
    }
  }

  Future<T?> _pick<T>(
    BuildContext context, {
    required String title,
    required Map<T, String> options,
    required T selected,
    String? note,
  }) {
    return showDialog<T>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(title),
        children: [
          for (final entry in options.entries)
            ListTile(
              title: Text(entry.value),
              selected: entry.key == selected,
              trailing: entry.key == selected
                  ? const Icon(Icons.check, size: 20)
                  : null,
              onTap: () => Navigator.pop(dialogContext, entry.key),
            ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xl,
                AppSpacing.sm,
                AppSpacing.xl,
                0,
              ),
              child: Text(
                note,
                style: Theme.of(dialogContext).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _chooseTheme(BuildContext context) async {
    final settings = context.read<SettingsProvider>();
    final mode = await _pick(
      context,
      title: 'Theme',
      options: _themeLabels,
      selected: settings.themeMode,
    );
    if (mode != null) await _save(() => settings.setThemeMode(mode));
  }

  Future<void> _chooseLanguage(BuildContext context) async {
    final settings = context.read<SettingsProvider>();
    final code = await _pick(
      context,
      title: 'Language',
      options: _languageLabels,
      selected: settings.languageCode,
      note: 'Your choice is saved on this device.',
    );
    if (code != null) await _save(() => settings.setLanguageCode(code));
  }

  void _about(BuildContext context, String title, String body) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        top: false,
        child: AsyncStateView(
          isLoading: settings.isLoading && !settings.hasLoaded,
          errorMessage: settings.errorMessage,
          isEmpty:
              !settings.hasLoaded &&
              (settings.isLoading || settings.errorMessage != null),
          emptyMessage: 'No settings available.',
          onRetry: settings.retry,
          builder: (context) => ListView(
            padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
            children: [
              const _SectionHeader('PREFERENCES'),
              _SettingsGroup(
                children: [
                  _SettingsRow(
                    icon: Icons.brightness_6_outlined,
                    title: 'Theme',
                    value: _themeLabels[settings.themeMode]!,
                    onTap: () => _chooseTheme(context),
                  ),
                  _SettingsRow(
                    icon: Icons.language,
                    title: 'Language',
                    value:
                        _languageLabels[settings.languageCode] ??
                        settings.languageCode,
                    onTap: () => _chooseLanguage(context),
                  ),
                  SwitchListTile(
                    secondary: const _SettingsIcon(Icons.notifications_none),
                    title: const Text('Notifications'),
                    value: settings.notificationsEnabled,
                    onChanged: (enabled) =>
                        _save(() => settings.setNotificationsEnabled(enabled)),
                  ),
                ],
              ),
              const _SectionHeader('ABOUT'),
              _SettingsGroup(
                children: [
                  _SettingsRow(
                    icon: Icons.privacy_tip_outlined,
                    title: 'Privacy Policy',
                    onTap: () => _about(
                      context,
                      'Privacy Policy',
                      'Your account, trips, groups and expenses are stored in '
                          'Cloud Firestore and shared only with the members of your '
                          'groups. Theme, language, notification and currency '
                          'settings, the last open tab and an unfinished new '
                          'trip are saved on this device with '
                          'SharedPreferences. So that the app works offline, '
                          'a copy of your records and the last weather and '
                          'exchange rates are also kept on this device until '
                          'you log out.',
                    ),
                  ),
                  _SettingsRow(
                    icon: Icons.help_outline,
                    title: 'Support',
                    onTap: () => _about(
                      context,
                      'Support',
                      'TripMate is built by CS310 Group 39 at Sabancı University. '
                          'For help with the app, contact a team member.',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.xl,
        AppSpacing.page,
        AppSpacing.sm,
      ),
      child: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// One card holding a section's rows, with thin lines between them.
class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (final (index, child) in children.indexed) ...[
              if (index > 0) const Divider(height: 1, indent: 64),
              child,
            ],
          ],
        ),
      ),
    );
  }
}

/// Settings icon on a soft lilac square.
class _SettingsIcon extends StatelessWidget {
  const _SettingsIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 20, color: colors.onSecondaryContainer),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.value,
  });

  final IconData icon;
  final String title;
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      leading: _SettingsIcon(icon),
      title: Text(title),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (value != null)
            Text(
              value!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          const Icon(Icons.chevron_right),
        ],
      ),
      onTap: onTap,
    );
  }
}
