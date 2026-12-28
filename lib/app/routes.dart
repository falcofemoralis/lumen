import 'package:material_ui/material_ui.dart';

/// Short fade between screens. Cheaper than the platform zoom transition on weak GPUs,
/// and the page below stays built (but not painted), so focus is restored on Back.
///
/// The page starts below a phone's status bar, unless it draws under it itself: [safeArea].
Route<T> tvRoute<T>(Widget page, {bool safeArea = true}) {
  return PageRouteBuilder<T>(
    transitionDuration: const Duration(milliseconds: 200),
    reverseTransitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (context, animation, secondaryAnimation) => safeArea ? BelowStatusBar(child: page) : page,
    transitionsBuilder: (context, animation, secondaryAnimation, child) =>
        FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        ),
  );
}

/// Keeps a page clear of the status bar and a camera cutout. Nothing changes on a TV, which
/// has neither.
class BelowStatusBar extends StatelessWidget {
  const BelowStatusBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: SafeArea(bottom: false, child: child),
      );
}
