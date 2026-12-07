import 'model_parsers.dart';

/// Whether a place is somewhere to eat or something to do.
enum PlaceType {
  food('Food'),
  activity('Activity');

  const PlaceType(this.label);

  /// Text shown in the UI, such as filter chips.
  final String label;

  /// Parses a stored value such as `'food'` or `' Food '`. Unknown or
  /// missing values fall back to [PlaceType.activity].
  static PlaceType fromString(dynamic value) {
    final text = parseString(value).toLowerCase();
    for (final type in PlaceType.values) {
      if (type.name == text) return type;
    }
    return PlaceType.activity;
  }
}
