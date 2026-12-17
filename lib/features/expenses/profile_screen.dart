import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../app/step22_routes.dart';
import '../../data/auth_provider.dart';
import '../../data/group_store.dart';
import '../../data/places_store.dart';
import '../../data/settings_provider.dart';
import '../../data/trip_store.dart';
import '../../ui/app_feedback.dart';
import '../../ui/app_theme.dart';
import '../../ui/async_state_view.dart';
import '../../ui/person_avatar.dart';
import '../trips/trip_format.dart';

/// 21 · Profile root tab: user overview, simple counts and preferences.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  var _updatingCurrency = false;
  var _loggingOut = false;

  Future<void> _changeCurrency(String code) async {
    if (_updatingCurrency) return;
    setState(() => _updatingCurrency = true);
    final messenger = ScaffoldMessenger.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    try {
      await context.read<AuthProvider>().updateDefaultCurrency(code);
      showAppSnackBarOn(
        messenger,
        'Default currency updated.',
        colorScheme: colorScheme,
      );
    } catch (error) {
      showAppSnackBarOn(
        messenger,
        appErrorMessage(error, fallback: 'Could not update default currency.'),
        isError: true,
        colorScheme: colorScheme,
      );
    } finally {
      if (mounted) setState(() => _updatingCurrency = false);
    }
  }

  Future<void> _confirmLogOut() async {
    if (_loggingOut) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('Are you sure you want to log out?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Log Out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _loggingOut = true);
    try {
      await AppRoute.logOut(context);
    } finally {
      if (mounted) setState(() => _loggingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;
    final userId = user?.id ?? '';
    final settings = context.watch<SettingsProvider>();
    final groups = [
      for (final group in context.watch<GroupStore>().visibleGroups)
        if (userId.isNotEmpty && group.memberIds.contains(userId)) group,
    ];
    final groupIds = {for (final group in groups) group.id};
    final tripIds = {
      for (final trip in context.watch<TripStore>().trips)
        if (groupIds.contains(trip.groupId) || trip.memberIds.contains(userId))
          trip.id,
    };
    final logCount = context.watch<PlacesStore>().logCountForTrips(tripIds);
    final currency = settings.defaultCurrencyCode;
    final currencies = [
      ...TripFormat.currencies,
      if (!TripFormat.currencies.contains(currency)) currency,
    ];
    final theme = Theme.of(context);
    final name = user?.displayName ?? 'TripMate user';
    final initial = user?.initial ?? '?';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        actions: [
          IconButton(
            tooltip: 'Settings',
            onPressed: () =>
                Navigator.pushNamed<void>(context, AppRoute.settings),
            icon: const Icon(Icons.settings),
          ),
        ],
      ),
      body: SafeArea(
        child: AsyncStateView(
          isLoading: auth.isInitializing,
          errorMessage: auth.profileErrorMessage,
          isEmpty: user == null,
          emptyMessage: 'Could not load your profile.',
          onRetry: auth.retryLoadProfile,
          builder: (_) => ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.xl,
              AppSpacing.page,
              AppSpacing.xxl,
            ),
            children: [
              Center(
                child: Container(
                  width: 88,
                  height: 88,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: personColor(userId),
                    border: Border.all(
                      color: theme.colorScheme.surface,
                      width: 4,
                    ),
                  ),
                  child: Text(
                    initial,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                name,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (user != null)
                Text(
                  user.email.isEmpty
                      ? '@${user.username}'
                      : '@${user.username} · ${user.email}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              const SizedBox(height: AppSpacing.lg),
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _Count(value: tripIds.length, label: 'trips'),
                      _Count(value: groups.length, label: 'groups'),
                      _Count(value: logCount, label: 'place logs'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              DropdownButtonFormField<String>(
                key: const Key('profile-currency'),
                initialValue: currency,
                decoration: const InputDecoration(
                  labelText: 'Default currency',
                  helperText: 'Used as the starting currency of new trips.',
                ),
                items: [
                  for (final code in currencies)
                    DropdownMenuItem(value: code, child: Text(code)),
                ],
                onChanged: _updatingCurrency || _loggingOut
                    ? null
                    : (code) {
                        if (code != null && code != currency) {
                          _changeCurrency(code);
                        }
                      },
              ),
              const SizedBox(height: AppSpacing.lg),
              OutlinedButton(
                onPressed: _loggingOut ? null : _confirmLogOut,
                child: _loggingOut
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Log Out'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count({required this.value, required this.label});

  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: Column(
        children: [
          Text(
            '$value',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
