import 'package:material_ui/material_ui.dart';

import '../../ui/app_feedback.dart';

/// Message to show for a failed trip, stop or transport write.
String tripErrorMessage(Object error) => appErrorMessage(error);

/// Shows [error] in an error SnackBar through [messenger].
void showTripError(
  ScaffoldMessengerState messenger,
  Object error, {
  ColorScheme? colorScheme,
}) {
  showAppSnackBarOn(
    messenger,
    tripErrorMessage(error),
    isError: true,
    colorScheme: colorScheme,
  );
}

/// Shows a confirmation SnackBar through [messenger].
void showTripSuccess(
  ScaffoldMessengerState messenger,
  String message, {
  ColorScheme? colorScheme,
}) {
  showAppSnackBarOn(messenger, message, colorScheme: colorScheme);
}
