import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/auth_provider.dart';
import '../models/signup_email.dart';
import '../ui/app_theme.dart';
import 'step22_routes.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen.logIn({super.key}) : isSignUp = false;
  const AuthScreen.signUp({super.key}) : isSignUp = true;

  final bool isSignUp;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  static final _emailPattern = RegExp(r'^[^\s@]+@[^\s@.]+(?:\.[^\s@.]+)+$');

  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  var _showPassword = false;
  var _submitted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AuthProvider>().clearError();
    });
  }

  @override
  void dispose() {
    _username.dispose();
    _email.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final auth = context.read<AuthProvider>();
    if (auth.isSubmitting) return;
    setState(() => _submitted = true);
    if (!_formKey.currentState!.validate()) return;

    FocusScope.of(context).unfocus();
    final ok = widget.isSignUp
        ? await auth.signUp(
            username: _username.text,
            email: _email.text,
            password: _password.text,
          )
        : await auth.signIn(email: _email.text, password: _password.text);
    if (!mounted || !ok) return;
    AppRoute.openHome(context);
  }

  void _clearAuthError() {
    context.read<AuthProvider>().clearError();
  }

  @override
  Widget build(BuildContext context) {
    final isSignUp = widget.isSignUp;
    final auth = context.watch<AuthProvider>();
    final isSubmitting = auth.isSubmitting;
    final authError = auth.errorMessage;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(isSignUp ? 'Sign Up' : 'Log In')),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.page,
            AppSpacing.xxl,
            AppSpacing.page,
            AppSpacing.xl,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Form(
                key: _formKey,
                autovalidateMode: _submitted
                    ? AutovalidateMode.onUserInteraction
                    : AutovalidateMode.disabled,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      isSignUp ? 'Create account' : 'Welcome back',
                      style: theme.textTheme.headlineSmall,
                    ),
                    if (!isSignUp) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Log in to see your trips',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (authError != null) ...[
                      const SizedBox(height: AppSpacing.lg),
                      Material(
                        key: const Key('auth-error-banner'),
                        color: theme.colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(5),
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Row(
                            children: [
                              Icon(
                                Icons.error_outline,
                                size: 18,
                                color: theme.colorScheme.onErrorContainer,
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  authError,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onErrorContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    if (isSignUp) ...[
                      TextFormField(
                        key: const Key('auth-username'),
                        controller: _username,
                        enabled: !isSubmitting,
                        decoration: _fieldDecoration('Username'),
                        textInputAction: TextInputAction.next,
                        onChanged: (_) => _clearAuthError(),
                        validator: (value) => (value ?? '').trim().isEmpty
                            ? 'Enter a username'
                            : null,
                      ),
                      const SizedBox(height: AppSpacing.xl),
                    ],
                    TextFormField(
                      key: const Key('auth-email'),
                      controller: _email,
                      enabled: !isSubmitting,
                      decoration: _fieldDecoration('Email'),
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autocorrect: false,
                      onChanged: (_) => _clearAuthError(),
                      validator: (value) {
                        final email = (value ?? '').trim();
                        if (!_emailPattern.hasMatch(email)) {
                          return 'Enter a valid email address';
                        }
                        if (isSignUp && !isAllowedSignUpEmail(email)) {
                          return signUpDomainMessage;
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    TextFormField(
                      key: const Key('auth-password'),
                      controller: _password,
                      enabled: !isSubmitting,
                      decoration: _fieldDecoration('Password').copyWith(
                        suffixIcon: IconButton(
                          tooltip: _showPassword
                              ? 'Hide password'
                              : 'Show password',
                          icon: Icon(
                            _showPassword
                                ? Icons.visibility_off
                                : Icons.visibility,
                            size: 18,
                          ),
                          onPressed: () => setState(() {
                            _showPassword = !_showPassword;
                          }),
                        ),
                      ),
                      obscureText: !_showPassword,
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: isSignUp
                          ? TextInputAction.next
                          : TextInputAction.done,
                      onChanged: (_) => _clearAuthError(),
                      validator: (value) => (value ?? '').length < 6
                          ? 'Password must be at least 6 characters'
                          : null,
                      onFieldSubmitted: isSignUp ? null : (_) => _submit(),
                    ),
                    if (isSignUp) ...[
                      const SizedBox(height: AppSpacing.xl),
                      TextFormField(
                        key: const Key('auth-confirm-password'),
                        controller: _confirmPassword,
                        enabled: !isSubmitting,
                        decoration: _fieldDecoration('Confirm password'),
                        obscureText: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        textInputAction: TextInputAction.done,
                        onChanged: (_) => _clearAuthError(),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'Confirm your password';
                          }
                          return value == _password.text
                              ? null
                              : 'Passwords do not match';
                        },
                        onFieldSubmitted: (_) => _submit(),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.xxl),
                    FilledButton(
                      onPressed: isSubmitting ? null : _submit,
                      child: isSubmitting
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: theme.colorScheme.onPrimary,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Text(
                                  isSignUp
                                      ? 'Creating Account...'
                                      : 'Logging In...',
                                ),
                              ],
                            )
                          : Text(isSignUp ? 'Create Account' : 'Log In'),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextButton(
                      onPressed: isSubmitting
                          ? null
                          : () => Navigator.pushReplacementNamed<void, void>(
                              context,
                              isSignUp ? AppRoute.logIn : AppRoute.signUp,
                            ),
                      child: Text(
                        isSignUp
                            ? 'Already have an account? Log in'
                            : "Don't have an account? Sign up",
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _fieldDecoration(String label) => InputDecoration(
    labelText: label,
    floatingLabelBehavior: FloatingLabelBehavior.always,
  );
}
