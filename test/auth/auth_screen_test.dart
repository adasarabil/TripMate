import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tripmate/app/step22_routes.dart';

import '../helpers/fake_auth_service.dart';
import '../helpers/test_app.dart';

final _username = find.byKey(const Key('auth-username'));
final _email = find.byKey(const Key('auth-email'));
final _password = find.byKey(const Key('auth-password'));
final _confirm = find.byKey(const Key('auth-confirm-password'));

Finder _filled(String label) => find.widgetWithText(FilledButton, label);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Log In shows wrong password error and clears when editing input',
    (tester) async {
      await tester.pumpWidget(buildTestApp(initialRoute: AppRoute.logIn));
      await tester.pumpAndSettle();

      await tester.enterText(_email, 'ada@example.com');
      await tester.enterText(_password, 'wrongpass');
      await _tap(tester, _filled('Log In'));

      expect(find.byKey(const Key('auth-error-banner')), findsOneWidget);
      expect(
        find.text('Incorrect email or password. Please try again.'),
        findsOneWidget,
      );

      await tester.enterText(_password, 'tripmate123');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('auth-error-banner')), findsNothing);

      await _tap(tester, _filled('Log In'));
      expect(find.text('My Trips'), findsOneWidget);
      expect(find.text('Hi, Ada!'), findsOneWidget);
    },
  );

  testWidgets(
    'Sign Up surfaces duplicate email, weak password and taken username',
    (tester) async {
      final authService = FakeAuthService.seeded();
      await tester.pumpWidget(
        buildTestApp(authService: authService, initialRoute: AppRoute.signUp),
      );
      await tester.pumpAndSettle();

      // Invalid email syntax is refused before anything is sent
      await tester.enterText(_username, 'brandnew');
      await tester.enterText(_email, 'not-an-email');
      await tester.enterText(_password, 'password123');
      await tester.enterText(_confirm, 'password123');
      await _tap(tester, _filled('Create Account'));
      expect(find.text('Enter a valid email address'), findsOneWidget);

      // Duplicate email error mapping (any valid domain is accepted)
      authService.authError = FirebaseAuthException(
        code: 'email-already-in-use',
      );
      await tester.enterText(_email, 'brandnew@example.com');
      await _tap(tester, _filled('Create Account'));
      expect(
        find.text('An account with this email already exists.'),
        findsOneWidget,
      );
      authService.authError = null;

      // Taken username
      await tester.enterText(_username, 'adasarabil');
      await tester.enterText(_email, 'brandnew@outlook.com');
      await _tap(tester, _filled('Create Account'));
      expect(find.text('That username is already taken.'), findsOneWidget);

      // Backend weak-password error mapping
      authService.authError = FirebaseAuthException(code: 'weak-password');
      await tester.enterText(_username, 'brandnew2');
      await _tap(tester, _filled('Create Account'));
      expect(
        find.text('Password is too weak. Use at least 6 characters.'),
        findsOneWidget,
      );

      // Successful sign-up with any valid domain navigates to My Trips
      authService.authError = null;
      await tester.enterText(_username, 'BrandNew');
      await _tap(tester, _filled('Create Account'));
      expect(find.text('My Trips'), findsOneWidget);
      // A new account has no trips yet, so the list shows its empty state.
      expect(find.text('No trips yet'), findsOneWidget);
    },
  );

  testWidgets('An unverified account waits on the verify screen', (
    tester,
  ) async {
    final authService = FakeAuthService.seeded()..emailVerified = false;
    await tester.pumpWidget(
      buildTestApp(authService: authService, initialRoute: AppRoute.logIn),
    );
    await tester.pumpAndSettle();

    await tester.enterText(_email, 'ada@example.com');
    await tester.enterText(_password, 'tripmate123');
    await _tap(tester, _filled('Log In'));
    expect(find.text('Check your inbox'), findsOneWidget);
    expect(find.text('My Trips'), findsNothing);

    await _tap(tester, find.text('Send the email again'));
    expect(authService.verificationEmailsSent, 1);
    expect(find.text('Verification email sent.'), findsOneWidget);

    await _tap(tester, _filled("I've verified my email"));
    expect(find.text('Check your inbox'), findsOneWidget);

    authService.emailVerified = true;
    await _tap(tester, _filled("I've verified my email"));
    expect(find.text('My Trips'), findsOneWidget);
  });
}
