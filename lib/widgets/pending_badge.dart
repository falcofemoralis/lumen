import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme.dart';

/// A clock in the corner of the poster of a film that is not out yet. Which films those are
/// the lists of the site say themselves.
class PendingBadge extends StatelessWidget {
  const PendingBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: const BoxDecoration(
      color: Color(0xB3000000),
      borderRadius: BorderRadius.only(bottomRight: Radius.circular(8)),
    ),
    child: const Icon(LucideIcons.timer, size: 16, color: AppColors.textOnContrast),
  );
}
