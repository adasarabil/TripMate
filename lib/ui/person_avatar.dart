import 'package:material_ui/material_ui.dart';

/// Colours for people's avatars. The same person always gets the same one,
/// so they are easy to spot across trips, groups and expenses.
const personColors = <Color>[
  Color(0xFF3B3FA8), // indigo
  Color(0xFFC2497A), // pink
  Color(0xFF2F5FB8), // blue
  Color(0xFF7B4FC2), // violet
  Color(0xFF2A8C8C), // teal
  Color(0xFFB5652B), // copper
];

Color personColor(String seed) {
  var hash = 0;
  for (final unit in seed.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return personColors[hash % personColors.length];
}

/// Round avatar with a person's initial on their colour.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({
    super.key,
    required this.seed,
    required this.label,
    this.radius = 16,
  });

  /// Usually the user ID; picks the colour.
  final String seed;
  final String label;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: personColor(seed),
      foregroundColor: Colors.white,
      child: Text(
        label,
        style: TextStyle(
          fontSize: radius * 0.85,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    );
  }
}
