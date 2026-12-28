import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'film_card_tile.dart' show kPosterAspect;
import 'poster_image.dart';
import 'press_ripple.dart';
import 'skeleton.dart';
import 'status_bar_shade.dart';

const double _posterHeight = 100;
const EdgeInsets _padding = EdgeInsets.symmetric(horizontal: 16, vertical: 12);

/// A page of a phone that scrolls behind the status bar: its list starts with
/// `MediaQuery.paddingOf(context).top` of room.
class PhonePage extends StatelessWidget {
  const PhonePage({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(body: StatusBarShade(child: child));
}

/// The circle that is pulled down from the top of a phone's list to load it again.
class PhoneRefresh extends StatelessWidget {
  const PhoneRefresh({super.key, required this.onRefresh, required this.child});

  final RefreshCallback onRefresh;
  final Widget child;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        edgeOffset: MediaQuery.paddingOf(context).top,
        onRefresh: onRefresh,
        color: AppColors.text,
        backgroundColor: AppColors.backgroundLight,
        child: child,
      );
}

/// A film in a phone's list (the history, downloads, comments): the poster, [children]
/// (lines of text) next to it, and round buttons at the end.
class PhonePosterRow extends StatelessWidget {
  const PhonePosterRow({
    super.key,
    required this.poster,
    required this.children,
    required this.onTap,
    this.actions = const [],
    this.opacity = 1,
  });

  final String poster;
  final List<Widget> children;
  final VoidCallback onTap;

  /// One below the other.
  final List<Widget> actions;

  /// Of the film, not of its buttons.
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return PressRipple(
      onTap: onTap,
      borderRadius: BorderRadius.zero,
      child: Padding(
        padding: _padding,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Expanded(
              child: Opacity(
                opacity: opacity,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    PosterImage(
                      url: poster,
                      width: _posterHeight * kPosterAspect,
                      height: _posterHeight,
                      borderRadius: const BorderRadius.all(Radius.circular(8)),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 6,
                        children: children,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (actions.isNotEmpty) Column(children: actions),
          ],
        ),
      ),
    );
  }
}

/// A 40 px round button of a [PhonePosterRow], with no background.
class PhoneRowButton extends StatelessWidget {
  const PhoneRowButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;

  /// Read out by screen readers.
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      button: true,
      child: PressRipple(
        onTap: onTap,
        borderRadius: const BorderRadius.all(Radius.circular(22)),
        child: SizedBox.square(
          dimension: 44,
          child: Icon(icon, size: 20, color: AppColors.text),
        ),
      ),
    );
  }
}

/// Between two rows of a phone's list.
class PhoneRowDivider extends StatelessWidget {
  const PhoneRowDivider({super.key});

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: 1, width: double.infinity, child: ColoredBox(color: AppColors.border));
}

/// Stands in for a list of [PhonePosterRow]s while it loads.
class PhonePosterRowsSkeleton extends StatelessWidget {
  const PhonePosterRowsSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Skeleton(
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
        itemCount: 12,
        separatorBuilder: (_, _) => const PhoneRowDivider(),
        itemBuilder: (context, index) => const Padding(
          padding: _padding,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              SkeletonBox(width: _posterHeight * kPosterAspect, height: _posterHeight, radius: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    FractionallySizedBox(widthFactor: 0.7, child: SkeletonBox(height: 18, radius: 6)),
                    FractionallySizedBox(widthFactor: 0.3, child: SkeletonBox(height: 14, radius: 6)),
                    FractionallySizedBox(widthFactor: 0.5, child: SkeletonBox(height: 14, radius: 6)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
