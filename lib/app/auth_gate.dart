import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/auth_provider.dart';
import '../ui/app_theme.dart';
import '../ui/async_state_view.dart';
import 'main_shell.dart';
import 'step22_routes.dart';
import 'verify_email_screen.dart';
import 'welcome_screen.dart';

/// Chooses the root screen based on the active [AuthProvider] session state.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    return switch (auth.status) {
      AuthStatus.initializing => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      AuthStatus.unauthenticated => const WelcomeScreen(),
      AuthStatus.authenticated when auth.profileErrorMessage != null =>
        Scaffold(
          appBar: AppBar(title: const Text('TripMate')),
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: AsyncStateView(
                    isLoading: false,
                    errorMessage: auth.profileErrorMessage,
                    isEmpty: true,
                    emptyMessage: '',
                    onRetry: auth.retryLoadProfile,
                    builder: (_) => const SizedBox.shrink(),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.page,
                    0,
                    AppSpacing.page,
                    AppSpacing.xl,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () => AppRoute.logOut(context),
                      child: const Text('Log Out'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      AuthStatus.authenticated when auth.needsEmailVerification =>
        const VerifyEmailScreen(),
      AuthStatus.authenticated => const MainShell(),
    };
  }
}
