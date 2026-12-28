import 'package:flutter/widgets.dart';

import '../theme.dart';

/// Loading placeholder layout (the RN app's Thumbnail). Everything inside pulses
/// together with one animation and one opacity layer, instead of an animated shimmer
/// per box: cheap enough for weak TV GPUs.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, required this.child});

  final Widget child;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    lowerBound: 0.45,
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(opacity: _controller, child: widget.child);
  }
}

/// One placeholder box; put it inside a [Skeleton].
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height, this.radius = 12});

  final double? width;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: AppColors.thumbnail,
        borderRadius: BorderRadius.all(Radius.circular(radius)),
      ),
    );
  }
}

/// [Skeleton] for a sliver (a placeholder grid inside a scroll view).
class SliverSkeleton extends StatefulWidget {
  const SliverSkeleton({super.key, required this.sliver});

  final Widget sliver;

  @override
  State<SliverSkeleton> createState() => _SliverSkeletonState();
}

class _SliverSkeletonState extends State<SliverSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    lowerBound: 0.45,
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SliverFadeTransition(opacity: _controller, sliver: widget.sliver);
  }
}
