import 'package:flutter/widgets.dart';

import '../theme.dart';
import '../tv/tv_focusable.dart';

/// Pill button in the RN app's TV style: light background with dark content when focused.
class TvButton extends StatelessWidget {
  const TvButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.autofocus = false,
    this.focusNode,
    this.selected = false,
    this.iconColor,
  });

  final String label;
  final IconData? icon;

  /// Instead of the label's color (a check's result: green, red).
  final Color? iconColor;
  final VoidCallback? onPressed;
  final bool autofocus;
  final FocusNode? focusNode;

  /// Marks the active tab in a tab row (outlined when not focused).
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      autofocus: autofocus,
      focusNode: focusNode,
      onSelect: onPressed,
      ripple: const BorderRadius.all(Radius.circular(20)),
      builder: (context, focused) {
        final Color foreground = focused
            ? AppColors.textFocused
            : AppColors.text;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: focused ? AppColors.focused : AppColors.surfaceHigh,
            borderRadius: const BorderRadius.all(Radius.circular(20)),
            border: Border.all(
              color: selected && !focused
                  ? AppColors.focused
                  : const Color(0x00000000),
              width: 1.5,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) Icon(icon, size: 18, color: iconColor ?? foreground),
              // An empty label makes an icon-only button.
              if (icon != null && label.isNotEmpty) const SizedBox(width: 8),
              if (label.isNotEmpty)
                // On two lines when it is wider than the room there is.
                Flexible(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: foreground,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// A round button of just an icon, without a background until it is focused.
class TvRoundButton extends StatelessWidget {
  const TvRoundButton({super.key, required this.icon, required this.onPressed, this.size = 40});

  final IconData icon;
  final VoidCallback onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      onSelect: onPressed,
      ripple: BorderRadius.circular(size / 2),
      builder: (context, focused) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: focused ? AppColors.focused : const Color(0x00000000),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 22, color: focused ? AppColors.textFocused : AppColors.text),
      ),
    );
  }
}
