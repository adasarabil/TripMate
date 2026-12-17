import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/auth_provider.dart';
import '../ui/app_feedback.dart';
import '../ui/app_theme.dart';
import 'step22_routes.dart';

/// Shown after sign-up (and on every launch) until the user taps the link in
/// the verification email.
class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({super.key});

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  var _checking = false;

  Future<void> _check() async {
    if (_checking) return;
    setState(() => _checking = true);
    final messenger = ScaffoldMessenger.of(context);
    final colors = Theme.of(context).colorScheme;
    final verified = await context.read<AuthProvider>().checkEmailVerified();
    if (!mounted) return;
    setState(() => _checking = false);
    if (!verified) {
      showAppSnackBarOn(
        messenger,
        'Not verified yet. Tap the link in the email, then try again.',
        isError: true,
        colorScheme: colors,
      );
    }
  }

  Future<void> _resend() async {
    final messenger = ScaffoldMessenger.of(context);
    final colors = Theme.of(context).colorScheme;
    final error = await context.read<AuthProvider>().resendVerificationEmail();
    if (!mounted) return;
    showAppSnackBarOn(
      messenger,
      error ?? 'Verification email sent.',
      isError: error != null,
      colorScheme: colors,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthProvider>();
    final email = auth.currentUser?.email ?? '';
    return Scaffold(
      appBar: AppBar(title: const Text('Verify your email')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.page),
          children: [
            const SizedBox(height: AppSpacing.xl),
            Center(
              child: Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Icon(
                  Icons.mark_email_unread_outlined,
                  size: 40,
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            Text(
              'Check your inbox',
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              email.isEmpty
                  ? 'We sent you a verification link. Open it to start '
                        'using TripMate.'
                  : 'We sent a verification link to $email. Open it to '
                        'start using TripMate.',
              key: const Key('verify-email-text'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            FilledButton(
              onPressed: _checking ? null : _check,
              child: Text(_checking ? 'Checking...' : "I've verified my email"),
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton(
              onPressed: auth.isSendingVerification ? null : _resend,
              child: const Text('Send the email again'),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextButton(
              onPressed: () => AppRoute.logOut(context),
              child: const Text('Use another account'),
            ),
          ],
        ),
      ),
    );
  }
}
