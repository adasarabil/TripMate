import 'package:material_ui/material_ui.dart';

import '../../services/service_exception.dart';

/// Message to show for a failed trip, stop or transport write.
String tripErrorMessage(Object error) => error is DataServiceException
    ? error.message
    : 'Something went wrong. Please try again.';

/// Shows [error] in a SnackBar through [messenger], which callers read
/// before their first `await` so it is still valid after the screen closes.
void showTripError(ScaffoldMessengerState messenger, Object error) {
  if (!messenger.mounted) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(tripErrorMessage(error))));
}
