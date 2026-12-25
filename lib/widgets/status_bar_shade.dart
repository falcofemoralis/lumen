import 'package:flutter/widgets.dart';

import '../theme.dart';

/// A page that scrolls behind the status bar: a light shade there keeps the clock readable
/// over the posters. Nothing on a TV, which has no status bar.
class StatusBarShade extends StatelessWidget {
  const StatusBarShade({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: MediaQuery.paddingOf(context).top,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppColors.background.withValues(alpha: 0.8),
                    AppColors.background.withValues(alpha: 0.6),
                    AppColors.background.withValues(alpha: 0),
                  ],
                  stops: const [0, 0.6, 1],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
