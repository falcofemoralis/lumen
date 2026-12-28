import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../tv/tv_focusable.dart';
import '../tv/tv_scroll.dart';
import 'film_card_tile.dart' show kPosterAspect;
import 'poster_image.dart';

const Duration kRowZoomDuration = Duration(milliseconds: 250);

/// A list row of several focusable parts (a film and its buttons) that zooms as one
/// block while any of them has focus, and is kept in the middle of the screen.
///
/// Up and Down go to the same part of the next row. By where they are on the screen it would
/// be another button, as those of the zoomed row are moved aside.
class ZoomRow extends StatefulWidget {
  const ZoomRow({super.key, required this.zoom, required this.children});

  final double zoom;
  final List<Widget> children;

  @override
  State<ZoomRow> createState() => _ZoomRowState();
}

/// To find the other rows by.
class _RowNode extends FocusNode {
  _RowNode() : super(debugLabel: 'row', canRequestFocus: false, skipTraversal: true);

  /// Its parts, from left to right.
  List<FocusNode> get parts =>
      traversalDescendants.toList()..sort((a, b) => a.rect.left.compareTo(b.rect.left));
}

class _ZoomRowState extends State<ZoomRow> {
  final _RowNode _node = _RowNode();
  bool _active = false;

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final bool down = event.logicalKey == LogicalKeyboardKey.arrowDown;
    if (event is KeyUpEvent || !(down || event.logicalKey == LogicalKeyboardKey.arrowUp)) {
      return KeyEventResult.ignored;
    }
    final int part = _node.parts.indexWhere((n) => n.hasPrimaryFocus);
    final List<FocusNode>? next = _neighbor(down)?.parts;
    if (part < 0 || next == null || part >= next.length) return KeyEventResult.ignored;
    next[part].requestFocus();
    return KeyEventResult.handled;
  }

  /// The row right above or below, in the same column.
  _RowNode? _neighbor(bool down) {
    final Rect own = _node.rect;
    double distance(_RowNode row) => (row.rect.center.dy - own.center.dy) * (down ? 1 : -1);
    _RowNode? nearest;
    for (final _RowNode row in _node.enclosingScope?.descendants.whereType<_RowNode>() ?? const []) {
      if (distance(row) <= own.height / 2) continue;
      if ((row.rect.center.dx - own.center.dx).abs() > own.width / 2) continue;
      if (nearest == null || distance(row) < distance(nearest)) nearest = row;
    }
    return nearest;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _node,
      onKeyEvent: _onKey,
      onFocusChange: (focused) {
        if (focused != _active) setState(() => _active = focused);
      },
      child: TvScrollAnchor(
        alignment: 0.5,
        child: AnimatedScale(
          scale: _active ? widget.zoom : 1,
          duration: kRowZoomDuration,
          curve: Curves.easeOutCubic,
          child: Row(spacing: 8, children: widget.children),
        ),
      ),
    );
  }
}

/// The film part of a [ZoomRow]: a poster as tall as the row, and [children] (lines of
/// text) next to it.
class PosterRowView extends StatelessWidget {
  const PosterRowView({
    super.key,
    required this.poster,
    required this.focused,
    required this.children,
    this.opacity = 0.7,
  });

  final String poster;
  final bool focused;

  /// While not focused.
  final double opacity;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      duration: kRowZoomDuration,
      opacity: focused ? 1 : opacity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final double height = constraints.maxHeight;
          final double width = height * kPosterAspect;
          return Row(
            spacing: 8,
            children: [
              AnimatedContainer(
                duration: kRowZoomDuration,
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.all(Radius.circular(8)),
                  border: Border.all(
                    color: focused ? AppColors.text : const Color(0x00000000),
                    width: 2,
                  ),
                ),
                child: PosterImage(
                  url: poster,
                  width: width - 4,
                  height: height - 4,
                  borderRadius: const BorderRadius.all(Radius.circular(6)),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 8,
                    children: children,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A 48 px round icon button with no background until it is focused.
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({super.key, required this.icon, required this.onPressed, this.focusNode});

  final IconData icon;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      focusNode: focusNode,
      onSelect: onPressed,
      ripple: const BorderRadius.all(Radius.circular(24)),
      builder: (context, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: focused ? AppColors.focused : const Color(0x00000000),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 20, color: focused ? AppColors.textFocused : AppColors.text),
      ),
    );
  }
}
