import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'press_ripple.dart';

/// The top of a phone page (RN Header): Back, the title, and an action at the other end.
class PhoneHeader extends StatelessWidget {
  const PhoneHeader({super.key, this.title, this.action});

  final String? title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      // The buttons are 36 across, with room around them for a finger.
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          PhoneRoundButton(
            icon: LucideIcons.arrowLeft,
            label: MaterialLocalizations.of(context).backButtonTooltip,
            onTap: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}

/// An icon on a circle, [size] across, that answers to touches a little around it too.
class PhoneRoundButton extends StatelessWidget {
  const PhoneRoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.size = 36,
    this.iconSize,
    this.color,
    this.iconColor,
  });

  final IconData icon;

  /// Read out by screen readers.
  final String label;

  /// Null: shown dimmed.
  final VoidCallback? onTap;
  final double size;

  /// Null: a bit over half of [size].
  final double? iconSize;
  final Color? color;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      button: true,
      enabled: onTap != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Opacity(
            opacity: onTap == null ? 0.5 : 1,
            child: PressRipple(
              onTap: onTap,
              color: color ?? AppColors.backgroundLighter,
              borderRadius: BorderRadius.all(Radius.circular(size / 2)),
              child: SizedBox.square(
                dimension: size,
                child: Icon(icon, size: iconSize ?? size * 0.55, color: iconColor ?? AppColors.text),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
