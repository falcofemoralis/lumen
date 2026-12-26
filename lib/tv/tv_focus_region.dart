import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Traversal policy used everywhere in the app. Geometric D-pad traversal comes from
/// [ReadingOrderTraversalPolicy]'s directional mixin; scrolling is left to the focused
/// widget itself (see `TvFocusable`, which calls `tvEnsureVisible`), so the default
/// "jump to edge" scrolling is replaced by a plain focus request.
class TvTraversalPolicy extends ReadingOrderTraversalPolicy {
  TvTraversalPolicy() : super(requestFocusCallback: _requestFocus);

  /// Turning back, focus retraces its steps. After items around [node] changed places those
  /// lead somewhere else, and are to be forgotten.
  void forgetSteps(FocusNode? node) {
    final FocusScopeNode? scope = node?.nearestScope;
    if (scope != null) invalidateScopeData(scope);
  }

  static void _requestFocus(
    FocusNode node, {
    ScrollPositionAlignmentPolicy? alignmentPolicy,
    double? alignment,
    Duration? duration,
    Curve? curve,
  }) {
    node.requestFocus();
  }
}

final TvTraversalPolicy tvTraversalPolicy = TvTraversalPolicy();

final Map<LogicalKeyboardKey, TraversalDirection> _arrowDirections = {
  LogicalKeyboardKey.arrowUp: TraversalDirection.up,
  LogicalKeyboardKey.arrowDown: TraversalDirection.down,
  LogicalKeyboardKey.arrowLeft: TraversalDirection.left,
  LogicalKeyboardKey.arrowRight: TraversalDirection.right,
};

/// A part of the screen that D-pad focus moves around in as a unit: the drawer, the page
/// content, one horizontal row, a row of tabs...
///
/// * **Edges.** Arrow keys move focus geometrically inside the region. At its edge, focus
///   only leaves in the [escape] directions (into the enclosing region, picking the nearest
///   widget there). In other directions it stops, or [onEdge] is called so the parent can
///   decide (e.g. Left at the content edge opens the drawer).
/// * **Memory.** When focus comes back into the region from outside, it lands on
///   [entryFocus] if given (e.g. the selected drawer item), else on the widget that was
///   focused last, instead of whatever happens to be geometrically closest.
class TvFocusRegion extends StatefulWidget {
  const TvFocusRegion({
    super.key,
    required this.child,
    this.escape = const {},
    this.onEdge,
    this.entryFocus,
    this.restoreFocus = true,
    this.onFocusChange,
    this.debugLabel,
    this.rowNavigation = false,
    this.keepsFocus = false,
  });

  final Widget child;

  /// Directions in which focus may leave this region at its edge.
  final Set<TraversalDirection> escape;

  /// Called when an arrow key could not move focus inside the region (or out through
  /// [escape]). Return true if it was handled.
  final bool Function(TraversalDirection direction)? onEdge;

  /// Where focus should land when it enters the region from outside.
  final FocusNode? Function()? entryFocus;

  /// Whether to return to the last focused widget when focus re-enters the region.
  final bool restoreFocus;

  final ValueChanged<bool>? onFocusChange;
  final String? debugLabel;

  /// Up/Down move row by row (for wrapped chips): to the next row of items above/below,
  /// onto its item horizontally closest to the focused one. The default geometric search
  /// only looks at items overlapping the focused one horizontally, so it skips a short
  /// row that happens to sit to the side.
  final bool rowNavigation;

  /// Autofocus elsewhere on the screen does not take the focus out of this region (the
  /// drawer, while the page next to it is still loading). What opens on top of it still does.
  final bool keepsFocus;

  /// Whether an autofocus would take the focus out of a region that [keepsFocus].
  static bool blocksAutofocus() => TvFocusRegionState._keepers.any((region) => region.hasFocus && region._isOnTop);

  @override
  State<TvFocusRegion> createState() => TvFocusRegionState();
}

class TvFocusRegionState extends State<TvFocusRegion> {
  late final FocusScopeNode _scope = FocusScopeNode(
    debugLabel: widget.debugLabel,
    directionalTraversalEdgeBehavior: TraversalEdgeBehavior.stop,
  );

  FocusNode? _last;
  bool _inside = false;

  bool get hasFocus => _scope.hasFocus;

  /// The regions on the screen that keep the focus.
  static final Set<TvFocusRegionState> _keepers = {};

  ModalRoute<Object?>? _route;

  /// No dialog or page over it.
  bool get _isOnTop => _route?.isCurrent ?? true;

  /// Where focus is to land when it comes in, unless it has been here before.
  void suggestEntry(FocusNode node) {
    if (!_isUsable(_last)) _last = node;
  }

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onPrimaryFocusChanged);
    if (widget.keepsFocus) _keepers.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.keepsFocus) _route = ModalRoute.of(context);
  }

  // Not in dispose(): what takes its place is built before that.
  @override
  void deactivate() {
    _keepers.remove(this);
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    if (widget.keepsFocus) _keepers.add(this);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onPrimaryFocusChanged);
    _scope.dispose();
    super.dispose();
  }

  /// Moves focus into the region: [TvFocusRegion.entryFocus], the last focused widget, or
  /// the first focusable one ([fromEnd]: the last one, for entering from below). Returns
  /// false if the region has nothing focusable.
  bool requestEntry({bool fromEnd = false}) {
    final FocusNode? target = _entryTarget ?? (fromEnd ? _lastFocusable() : _firstFocusable());
    if (target == null) return false;
    target.requestFocus();
    return true;
  }

  /// Takes the focus without giving it to anything inside, for content still to come: its
  /// autofocus only works while nothing else is focused.
  void requestEmptyFocus() => _scope.requestFocus();

  bool _isUsable(FocusNode? node) =>
      node != null &&
      // A node whose widget is gone has no parent, though it keeps its context and its
      // (cached) ancestors; focusing it would do nothing.
      node.parent != null &&
      node.canRequestFocus &&
      node.ancestors.contains(_scope);

  FocusNode? get _entryTarget {
    final FocusNode? preferred = widget.entryFocus?.call();
    if (_isUsable(preferred)) return preferred;
    if (widget.restoreFocus && _isUsable(_last)) return _last;
    return null;
  }

  FocusNode? _firstFocusable() {
    for (final FocusNode node in _scope.traversalDescendants) {
      if (node is! FocusScopeNode) return node;
    }
    return null;
  }

  FocusNode? _lastFocusable() =>
      _scope.traversalDescendants.where((node) => node is! FocusScopeNode).lastOrNull;

  void _onPrimaryFocusChanged() {
    final FocusNode? primary = FocusManager.instance.primaryFocus;
    final bool inside =
        primary != null &&
        primary != _scope &&
        primary.ancestors.contains(_scope);
    if (inside && !_inside) {
      _inside = true;
      final FocusNode? target = _entryTarget;
      if (target != null && target != primary) {
        // Applied in the same microtask batch, before the next frame: no visible flicker.
        target.requestFocus();
        return;
      }
    }
    if (inside) _last = primary;
    _inside = inside;
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final TraversalDirection? direction = _arrowDirections[event.logicalKey];
    final FocusNode? primary = FocusManager.instance.primaryFocus;
    if (direction == null || primary == null) return KeyEventResult.ignored;
    // Nothing is focused here (a page still loading, or an empty one): the edge right away,
    // unless there is something to start on.
    if (primary is FocusScopeNode &&
        (direction == TraversalDirection.left || _firstFocusable() == null)) {
      return (widget.onEdge?.call(direction) ?? false)
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }

    if (widget.rowNavigation &&
        (direction == TraversalDirection.up || direction == TraversalDirection.down)) {
      final FocusNode? target = _rowNeighbor(primary, direction == TraversalDirection.down);
      if (target != null) {
        target.requestFocus();
        return KeyEventResult.handled;
      }
      if (widget.onEdge?.call(direction) ?? false) return KeyEventResult.handled;
      return KeyEventResult.ignored;
    }

    // The edge behavior is switched per key press: `parentScope` lets the directional
    // search continue in the enclosing region, `stop` keeps focus here.
    _scope.directionalTraversalEdgeBehavior = widget.escape.contains(direction)
        ? TraversalEdgeBehavior.parentScope
        : TraversalEdgeBehavior.stop;
    final bool moved = primary.focusInDirection(direction);
    _scope.directionalTraversalEdgeBehavior = TraversalEdgeBehavior.stop;

    if (moved) return KeyEventResult.handled;
    if (widget.onEdge?.call(direction) ?? false) return KeyEventResult.handled;
    // Let an enclosing region try (e.g. Left at the first tab -> content -> drawer).
    return KeyEventResult.ignored;
  }

  FocusNode? _rowNeighbor(FocusNode from, bool down) {
    final Rect current = from.rect;
    final List<FocusNode> candidates = [
      for (final FocusNode node in _scope.traversalDescendants)
        if (node is! FocusScopeNode &&
            node != from &&
            (down ? node.rect.center.dy > current.bottom : node.rect.center.dy < current.top))
          node,
    ];
    if (candidates.isEmpty) return null;
    // The nearest row: the closest top edge below (bottom edge above).
    double edge(FocusNode node) => down ? node.rect.top : node.rect.bottom;
    final double rowEdge = candidates
        .map(edge)
        .reduce((a, b) => down ? (a < b ? a : b) : (a > b ? a : b));
    final double tolerance = current.height / 2;
    double distance(FocusNode node) => (node.rect.center.dx - current.center.dx).abs();
    return candidates
        .where((node) => (edge(node) - rowEdge).abs() <= tolerance)
        .reduce((a, b) => distance(a) <= distance(b) ? a : b);
  }

  @override
  Widget build(BuildContext context) {
    return FocusTraversalGroup(
      policy: tvTraversalPolicy,
      child: FocusScope(
        node: _scope,
        onKeyEvent: _onKeyEvent,
        onFocusChange: widget.onFocusChange,
        child: widget.child,
      ),
    );
  }
}
