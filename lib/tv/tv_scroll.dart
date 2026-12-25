import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

const Duration kTvScrollDuration = Duration(milliseconds: 180);
const Curve kTvScrollCurve = Curves.easeOutCubic;

/// Vertical lists keep the focused item at a fixed height on screen (30% from the top),
/// so the user always looks at the same spot while the content moves under it.
const double kTvVerticalAlignment = 0.3;

/// Horizontal rows only scroll when the focused item gets closer than this to an edge,
/// so part of the previous/next item stays visible as a hint (Leanback-style rows).
const double kTvHorizontalPeek = 56;

/// Space left below a widget that [TvScrollAnchor] scrolling has to keep on screen.
const double kTvKeepVisibleMargin = 24;

/// Changes what vertical scrolling reveals when something inside [child] gets focus: the
/// whole [child], placed at [alignment] (0 = top of the viewport), instead of the focused
/// widget at the default focus position.
///
/// Use it for page headers: focusing a header button then shows the page top (title,
/// poster) rather than pulling the button up to 30% height. Horizontal scrolling still
/// follows the focused widget.
class TvScrollAnchor extends InheritedWidget {
  const TvScrollAnchor({super.key, this.alignment = 0, required super.child});

  final double alignment;

  /// The nearest anchor's element, without registering a dependency on it.
  static InheritedElement? maybeElementOf(BuildContext context) =>
      context.getElementForInheritedWidgetOfExactType<TvScrollAnchor>();

  @override
  bool updateShouldNotify(TvScrollAnchor oldWidget) => false;
}

/// Keeps the focused item of a short list in its middle, instead of near its top.
class TvScrollCentered extends InheritedWidget {
  const TvScrollCentered({super.key, required super.child});

  @override
  bool updateShouldNotify(TvScrollCentered oldWidget) => false;
}

/// Brings a newly focused widget into view, honoring an enclosing [TvScrollAnchor].
void tvRevealFocused(BuildContext context, {Duration duration = kTvScrollDuration}) {
  final InheritedElement? anchor = TvScrollAnchor.maybeElementOf(context);
  if (anchor == null) {
    final bool centered =
        context.getElementForInheritedWidgetOfExactType<TvScrollCentered>() != null;
    tvEnsureVisible(
      context,
      duration: duration,
      verticalAlignment: centered ? 0.5 : kTvVerticalAlignment,
    );
    return;
  }
  tvEnsureVisible(context, duration: duration, axis: Axis.horizontal);
  tvEnsureVisible(
    anchor,
    duration: duration,
    axis: Axis.vertical,
    verticalAlignment: (anchor.widget as TvScrollAnchor).alignment,
    // A tall anchor (a page header with a long description) must not leave the
    // focused widget below the screen.
    keepVisible: context,
  );
}

/// Scrolls every enclosing scroll view so the widget at [context] is in the TV "focus
/// position". Replaces Flutter's default traversal scrolling, which only keeps the item
/// barely visible at the edge and jumps without animation.
///
/// [axis] limits it to scroll views of that axis; [verticalAlignment] overrides
/// [kTvVerticalAlignment].
void tvEnsureVisible(
  BuildContext context, {
  Duration duration = kTvScrollDuration,
  Axis? axis,
  double verticalAlignment = kTvVerticalAlignment,
  BuildContext? keepVisible,
}) {
  final RenderObject? target = context.findRenderObject();
  if (target == null || !target.attached) return;

  // Same walk as Scrollable.ensureVisible: for nested scroll views, the outer one reveals
  // the inner scroll view, using the target's rect inside it.
  BuildContext current = context;
  RenderObject? targetRenderObject;
  ScrollableState? scrollable = Scrollable.maybeOf(current);
  while (scrollable != null) {
    final RenderObject? object = current.findRenderObject();
    if (object == null || !object.attached) return;
    if (axis == null || scrollable.position.axis == axis) {
      _reveal(
        scrollable.position,
        object,
        targetRenderObject,
        duration,
        verticalAlignment,
        // Only for the innermost scroll view, which holds both.
        targetRenderObject == null ? keepVisible?.findRenderObject() : null,
      );
    }
    targetRenderObject ??= target;
    current = scrollable.context;
    scrollable = Scrollable.maybeOf(current);
  }
}

void _reveal(
  ScrollPosition position,
  RenderObject object,
  RenderObject? targetRenderObject,
  Duration duration,
  double verticalAlignment, [
  RenderObject? keepVisible,
]) {
  final RenderAbstractViewport? viewport = RenderAbstractViewport.maybeOf(
    object,
  );
  if (viewport == null || !position.hasContentDimensions) return;

  Rect? rect;
  if (targetRenderObject != null && targetRenderObject != object) {
    rect = MatrixUtils.transformRect(
      targetRenderObject.getTransformTo(object),
      object.paintBounds.intersect(targetRenderObject.paintBounds),
    );
  }
  double offsetFor(double alignment) => viewport
      .getOffsetToReveal(object, alignment, rect: rect, axis: position.axis)
      .offset;

  double target;
  if (position.axis == Axis.vertical) {
    target = offsetFor(verticalAlignment);
    if (keepVisible != null && keepVisible.attached) {
      // The smallest offset that shows the widget's bottom edge (plus a margin).
      final double showBottom =
          viewport.getOffsetToReveal(keepVisible, 1, axis: position.axis).offset +
              kTvKeepVisibleMargin;
      if (showBottom > target) target = showBottom;
    }
  } else {
    final double atStart = offsetFor(0) - kTvHorizontalPeek;
    final double atEnd = offsetFor(1) + kTvHorizontalPeek;
    if (position.pixels > atStart) {
      target = atStart;
    } else if (position.pixels < atEnd) {
      target = atEnd;
    } else {
      return;
    }
  }

  target = target.clamp(position.minScrollExtent, position.maxScrollExtent);
  if ((target - position.pixels).abs() < 0.5) return;
  if (duration == Duration.zero) {
    position.jumpTo(target);
  } else {
    unawaited(
      position.animateTo(target, duration: duration, curve: kTvScrollCurve),
    );
  }
}
