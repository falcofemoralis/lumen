import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The delete key of a remote takes the list in [child] back to its beginning, and the focus
/// to its first item (RN ThemedGrid). In a text field the key deletes, as it should.
class TvBackToTop extends StatefulWidget {
  const TvBackToTop({super.key, required this.child, this.first, this.enabled = true});

  final Widget child;

  /// The item to focus, when it is not merely the topmost thing there: below the tabs, say.
  final FocusNode? first;

  final bool enabled;

  @override
  State<TvBackToTop> createState() => _TvBackToTopState();
}

class _TvBackToTopState extends State<TvBackToTop> {
  final FocusNode _node = FocusNode(debugLabel: 'back-to-top', canRequestFocus: false, skipTraversal: true);

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!widget.enabled || event.logicalKey != LogicalKeyboardKey.backspace || _isTyping) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) {
      // At once: a long way would build every row that passes by.
      _findPosition()?.jumpTo(0);
      // The first item is usually only built by the next frame.
      WidgetsBinding.instance
        ..addPostFrameCallback((_) {
          if (mounted) _firstItem()?.requestFocus();
        })
        ..scheduleFrame();
    }
    return KeyEventResult.handled;
  }

  static bool get _isTyping =>
      FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;

  /// Of the list itself, not of a row of tabs in it.
  ScrollPosition? _findPosition() {
    ScrollPosition? found;
    void visit(Element element) {
      if (found != null) return;
      if (element is StatefulElement && element.state is ScrollableState) {
        final ScrollableState scrollable = element.state as ScrollableState;
        if (axisDirectionToAxis(scrollable.axisDirection) == Axis.vertical) {
          found = scrollable.position;
          return;
        }
      }
      element.visitChildElements(visit);
    }

    context.visitChildElements(visit);
    return found;
  }

  FocusNode? _firstItem() {
    final FocusNode? first = widget.first;
    // Without a parent it is not on the screen: the list is empty.
    if (first != null) return first.parent == null ? null : first;

    FocusNode? topmost;
    for (final FocusNode node in _node.descendants) {
      if (node is FocusScopeNode || !node.canRequestFocus || node.skipTraversal) continue;
      if (topmost == null ||
          node.rect.top < topmost.rect.top ||
          (node.rect.top == topmost.rect.top && node.rect.left < topmost.rect.left)) {
        topmost = node;
      }
    }
    return topmost;
  }

  @override
  Widget build(BuildContext context) =>
      Focus(focusNode: _node, onKeyEvent: _onKey, child: widget.child);
}
