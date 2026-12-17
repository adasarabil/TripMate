import 'package:material_ui/material_ui.dart';

/// Leaves tap, keyboard and accessibility handling to the card's InkWell.
class PressableCard extends StatefulWidget {
  const PressableCard({super.key, required this.child});

  final Widget child;

  @override
  State<PressableCard> createState() => _PressableCardState();
}

class _PressableCardState extends State<PressableCard> {
  bool _pressed = false;

  void _release(PointerEvent _) {
    if (_pressed) setState(() => _pressed = false);
  }

  @override
  Widget build(BuildContext context) {
    final card = Card(clipBehavior: Clip.antiAlias, child: widget.child);
    if (MediaQuery.disableAnimationsOf(context)) return card;
    return Listener(
      onPointerDown: (_) => setState(() => _pressed = true),
      onPointerMove: _release,
      onPointerCancel: _release,
      onPointerUp: _release,
      child: AnimatedScale(
        scale: _pressed ? 0.98 : 1,
        duration: Duration(milliseconds: _pressed ? 90 : 160),
        curve: Curves.easeOutCubic,
        child: card,
      ),
    );
  }
}
