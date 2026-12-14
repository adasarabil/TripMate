import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// The [T] provided above [context], or [fallback] when none is provided.
///
/// Lets tests put a fake service above the app with a `Provider<T>`, while
/// the app itself uses the shared default without changing its provider
/// list.
T readServiceOr<T>(BuildContext context, T fallback) {
  try {
    return Provider.of<T>(context, listen: false);
  } on ProviderNotFoundException {
    return fallback;
  }
}
