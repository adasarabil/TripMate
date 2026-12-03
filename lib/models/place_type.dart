/// Whether a place is somewhere to eat or something to do.
enum PlaceType {
  food('Food'),
  activity('Activity');

  const PlaceType(this.label);

  final String label;

  /// Reads the value saved in Firestore (the enum name, e.g. 'food').
  /// Unknown values fall back to [PlaceType.activity].
  static PlaceType fromName(Object? value) {
    for (final type in PlaceType.values) {
      if (type.name == value) return type;
    }
    return PlaceType.activity;
  }
}
