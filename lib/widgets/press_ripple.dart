import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Something to touch on a phone: a grey circle spreads from the finger under [child] while
/// it is pressed, inside [borderRadius] (RN ThemedPressable). The background belongs in
/// [color] and [border], or it would hide the circle.
class PressRipple extends StatelessWidget {
  const PressRipple({
    super.key,
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
    this.color,
    this.border,
  });

  /// Null: nothing happens when touched.
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget child;
  final BorderRadius borderRadius;
  final Color? color;
  final BoxBorder? border;

  @override
  Widget build(BuildContext context) {
    final Widget ink = InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: borderRadius,
      // The theme has none, for the TV.
      splashFactory: InkRipple.splashFactory,
      splashColor: AppColors.pressed,
      canRequestFocus: false,
      enableFeedback: false,
      child: child,
    );
    return Material(
      type: MaterialType.transparency,
      child: color == null && border == null
          ? ink
          : Ink(
              decoration: BoxDecoration(color: color, border: border, borderRadius: borderRadius),
              child: ink,
            ),
    );
  }
}
