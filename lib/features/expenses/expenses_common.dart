import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/user_store.dart';
import '../../ui/app_feedback.dart';
import '../trips/trip_format.dart';

/// Shared formatting and small widgets of the expense screens.
abstract final class ExpenseFormat {
  /// €1,240.00 — always two decimals and thousands separators.
  static String money(int minor, String currencyCode) {
    final symbol = TripFormat.currencySymbol(currencyCode);
    final sign = minor < 0 ? '−' : '';
    final value = minor.abs();
    final cents = (value % 100).toString().padLeft(2, '0');
    return '$sign$symbol${_grouped(value ~/ 100)}.$cents';
  }

  /// +€69.00 / −€18.50 / €0.00
  static String signedMoney(int minor, String currencyCode) {
    if (minor > 0) return '+${money(minor, currencyCode)}';
    return money(minor, currencyCode);
  }

  /// Plain editable input text for minor units, e.g. 12000 → "120", 12050 → "120.50".
  static String editableAmount(int minor) {
    final value = minor.abs();
    final whole = value ~/ 100;
    final cents = value % 100;
    if (cents == 0) return '$whole';
    return '$whole.${cents.toString().padLeft(2, '0')}';
  }

  static String _grouped(int whole) {
    final digits = whole.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }
}

/// First name for [userId] from [UserStore], or `'Former member'` if missing.
String memberName(
  BuildContext context,
  String userId, {
  bool listen = true,
}) {
  final store = listen
      ? context.watch<UserStore>()
      : context.read<UserStore>();
  return store.firstNameOf(userId);
}

String memberInitial(
  BuildContext context,
  String userId, {
  bool listen = true,
}) {
  final name = memberName(context, userId, listen: listen);
  return name.isEmpty ? '?' : name.characters.first.toUpperCase();
}

class MemberAvatar extends StatelessWidget {
  const MemberAvatar(this.userId, {super.key, this.radius = 14});

  final String userId;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return CircleAvatar(
      radius: radius,
      backgroundColor: colors.surfaceContainerHighest,
      foregroundColor: colors.onSurfaceVariant,
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: colors.outline),
        ),
        alignment: Alignment.center,
        child: Text(
          memberInitial(context, userId),
          style: TextStyle(fontSize: radius * 0.85),
        ),
      ),
    );
  }
}

/// Message to show when an expense write fails.
String expenseErrorMessage(Object error) => appErrorMessage(error);

/// Shows [error] in an error SnackBar via a pre-captured [ScaffoldMessengerState].
void showExpenseError(
  ScaffoldMessengerState messenger,
  Object error, {
  ColorScheme? colorScheme,
}) {
  showAppSnackBarOn(
    messenger,
    expenseErrorMessage(error),
    isError: true,
    colorScheme: colorScheme,
  );
}

/// Shows a confirmation SnackBar via a pre-captured [ScaffoldMessengerState].
void showExpenseSuccess(
  ScaffoldMessengerState messenger,
  String message, {
  ColorScheme? colorScheme,
}) {
  showAppSnackBarOn(messenger, message, colorScheme: colorScheme);
}

/// Small uppercase heading such as "EXPENSES" or "BALANCES".
class ExpenseSectionLabel extends StatelessWidget {
  const ExpenseSectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.labelMedium?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
        color: theme.colorScheme.onSurface,
      ),
    );
  }
}
