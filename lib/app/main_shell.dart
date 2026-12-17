import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/settings_provider.dart';
import '../features/expenses/step22_expenses.dart' as expenses;
import '../features/groups/step22_groups.dart' as groups;
import '../ui/app_theme.dart';
import 'my_trips_screen.dart';
import 'trip_notifications.dart';

class MainShell extends StatelessWidget {
  const MainShell({super.key});

  @override
  Widget build(BuildContext context) {
    final activeTab = context.select(
      (SettingsProvider settings) => settings.currentTab,
    );

    return TripNotificationsHost(
      child: Scaffold(
        body: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          switchInCurve: Curves.easeOut,
          transitionBuilder: _tabTransition,
          layoutBuilder: _tabLayout,
          child: switch (activeTab) {
            AppMainTab.trips => const MyTripsScreen(),
            AppMainTab.groups => groups.groupsTab(),
            AppMainTab.expenses => expenses.expensesOverviewTab(),
            AppMainTab.profile => expenses.profileTab(),
          },
        ),
        bottomNavigationBar: _MainNavigationBar(activeTab: activeTab),
      ),
    );
  }

  static Widget _tabTransition(Widget child, Animation<double> animation) =>
      FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 0.012),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      );

  // Outgoing tabs can have a floating button with the same Hero tag.
  static Widget _tabLayout(Widget? current, List<Widget> previous) => Stack(
    fit: StackFit.expand,
    children: [
      for (final page in [if (previous.isNotEmpty) previous.last, ?current])
        HeroMode(
          key: page.key,
          enabled: page == current,
          child: IgnorePointer(
            ignoring: page != current,
            child: ExcludeSemantics(excluding: page != current, child: page),
          ),
        ),
    ],
  );
}

class _MainNavigationBar extends StatelessWidget {
  const _MainNavigationBar({required this.activeTab});

  final AppMainTab activeTab;

  static const _items = [
    BottomNavigationBarItem(
      icon: Icon(Icons.luggage_outlined),
      activeIcon: Icon(Icons.luggage_rounded),
      label: 'Trips',
    ),
    BottomNavigationBarItem(
      icon: Icon(Icons.groups_outlined),
      activeIcon: Icon(Icons.groups_rounded),
      label: 'Groups',
    ),
    BottomNavigationBarItem(
      icon: Icon(Icons.account_balance_wallet_outlined),
      activeIcon: Icon(Icons.account_balance_wallet_rounded),
      label: 'Expenses',
    ),
    BottomNavigationBarItem(
      icon: Icon(Icons.person_outline_rounded),
      activeIcon: Icon(Icons.person_rounded),
      label: 'Profile',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final position = 2 * activeTab.index / (_items.length - 1) - 1;

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        AppSpacing.md,
      ),
      child: Center(
        heightFactor: 1,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 344),
          clipBehavior: Clip.antiAlias,
          decoration: ShapeDecoration(
            color: colors.surface,
            shape: StadiumBorder(
              side: BorderSide(color: colors.outlineVariant),
            ),
            shadows: [
              BoxShadow(
                color: colors.shadow.withValues(alpha: 0.09),
                blurRadius: 18,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          child: Stack(
            children: [
              Positioned.fill(
                top: AppSpacing.xs,
                bottom: AppSpacing.xs,
                child: AnimatedFractionallySizedBox(
                  widthFactor: 1 / _items.length,
                  alignment: AlignmentDirectional(position, 0),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  child: DecoratedBox(
                    key: const Key('main-tab-indicator'),
                    decoration: ShapeDecoration(
                      color: colors.primaryContainer,
                      shape: const StadiumBorder(),
                    ),
                  ),
                ),
              ),
              BottomNavigationBar(
                currentIndex: activeTab.index,
                onTap: (index) => context.read<SettingsProvider>().selectTab(
                  AppMainTab.values[index],
                ),
                items: _items,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
