import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/service_exception.dart';

/// Returns a readable user-facing message for [error].
String appErrorMessage(
  Object error, {
  String fallback = 'Something went wrong. Please try again.',
}) {
  if (error is DataServiceException) return error.message;
  if (error is AuthFailureException) return error.message;
  return fallback;
}

/// Shows [message] in a SnackBar on the nearest [ScaffoldMessenger].
void showAppSnackBar(
  BuildContext context,
  String message, {
  bool isError = false,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  showAppSnackBarOn(
    messenger,
    message,
    isError: isError,
    colorScheme: Theme.of(context).colorScheme,
  );
}

/// Shows [message] on a pre-captured [ScaffoldMessengerState] so callers can
/// safely display feedback after an `await` or navigation pop.
void showAppSnackBarOn(
  ScaffoldMessengerState messenger,
  String message, {
  bool isError = false,
  ColorScheme? colorScheme,
}) {
  if (!messenger.mounted) return;
  final animate = !MediaQuery.disableAnimationsOf(messenger.context);
  if (!isError && animate) HapticFeedback.lightImpact();
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        backgroundColor: isError ? colorScheme?.errorContainer : null,
        content: Row(
          spacing: 10,
          children: [
            if (!isError)
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.65, end: 1),
                duration: animate
                    ? const Duration(milliseconds: 240)
                    : Duration.zero,
                curve: Curves.easeOutBack,
                builder: (_, scale, child) =>
                    Transform.scale(scale: scale, child: child),
                child: Icon(
                  Icons.check_circle_rounded,
                  color: colorScheme?.onInverseSurface,
                  size: 20,
                ),
              ),
            Expanded(
              child: Text(
                message,
                style: isError && colorScheme != null
                    ? TextStyle(color: colorScheme.onErrorContainer)
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
}
