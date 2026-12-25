import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'tv_focus_region.dart';
import 'tv_scroll.dart';

typedef TvFocusableBuilder = Widget Function(
  BuildContext context,
  bool focused,
);

/// Whether focus is shown (and scrolled to). Always on a TV, or there would be nothing to see
/// before the first press; on a phone only while keys are being pressed, so touching the
/// screen leaves nothing lit up. Not Flutter's own highlight mode, which passes over keys
/// that come from a remote control app.
final ValueNotifier<bool> tvFocusVisible = ValueNotifier(true);

/// Whether touches are answered with a ripple ([TvFocusable.ripple]): on phones. A TV does
/// without the extra layer per item.
bool touchRipples = false;

/// Base building block for anything the remote can focus: cards, buttons, tabs, drawer items.
///
/// * OK / Enter (the app's `ActivateIntent` shortcut) calls [onSelect]; a tap does too.
/// * [autofocus] leaves the focus in the drawer when it is there, and only makes this the
///   widget to enter the page on.
/// * On focus it scrolls itself into the TV focus position ([tvEnsureVisible]).
/// * Holding OK calls [onLongSelect] instead, when there is one (RN onLongPress).
/// * Only this widget rebuilds when its focus changes, never the list around it.
class TvFocusable extends StatefulWidget {
  const TvFocusable({
    super.key,
    required this.builder,
    this.onSelect,
    this.onLongSelect,
    this.onFocus,
    this.autofocus = false,
    this.focusNode,
    this.scrollOnFocus = true,
    this.ripple,
  });

  final TvFocusableBuilder builder;
  final VoidCallback? onSelect;
  final VoidCallback? onLongSelect;
  final VoidCallback? onFocus;
  final bool autofocus;
  final FocusNode? focusNode;
  final bool scrollOnFocus;

  /// On a phone, a grey circle spreads over the widget from the finger, inside these
  /// corners (RN ThemedPressable). It lies above the widget and takes its touches, so not
  /// for one with buttons of its own.
  final BorderRadius? ripple;

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

/// How long OK has to be held for [TvFocusable.onLongSelect].
const Duration kLongSelect = Duration(milliseconds: 600);

final Set<LogicalKeyboardKey> _okKeys = {
  LogicalKeyboardKey.select,
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.gameButtonA,
};

class _TvFocusableState extends State<TvFocusable> {
  bool _focused = false;

  /// While what was just built settles: the widget it opens focused on is there at once,
  /// not scrolled to in front of the user.
  bool _opening = false;

  /// [TvFocusable.autofocus] would have taken the focus from the drawer.
  bool _autofocusBlocked = false;

  /// Only made for a blocked autofocus without a node of its own.
  FocusNode? _ownNode;

  /// Running while OK is held down on a widget with [TvFocusable.onLongSelect].
  Timer? _holdTimer;
  bool _longFired = false;

  late final Map<Type, Action<Intent>> _actions = {
    ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _select()),
  };

  Object? _select() {
    // Ignore presses while a route transition is running on top of this one.
    if (ModalRoute.of(context)?.isCurrent == false) return null;
    widget.onSelect?.call();
    return null;
  }

  @override
  void initState() {
    super.initState();
    if (!widget.autofocus) return;
    _checkAutofocus();
    if (_autofocusBlocked) return;
    _opening = true;
    // Autofocus is given right after the first frame, and asks for the second one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _opening = false);
    });
  }

  @override
  void didUpdateWidget(TvFocusable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.autofocus && !oldWidget.autofocus) _checkAutofocus();
  }

  void _checkAutofocus() {
    _autofocusBlocked = TvFocusRegion.blocksAutofocus();
    if (!_autofocusBlocked) return;
    final FocusNode node = widget.focusNode ?? (_ownNode ??= FocusNode());
    // Once it is part of the regions.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.visitAncestorElements((element) {
        if (element is StatefulElement && element.state is TvFocusRegionState) {
          (element.state as TvFocusRegionState).suggestEntry(node);
        }
        return true;
      });
    });
  }

  @override
  void dispose() {
    _ownNode?.dispose();
    tvFocusVisible.removeListener(_onVisibility);
    _holdTimer?.cancel();
    super.dispose();
  }

  /// Only used with [TvFocusable.onLongSelect]: OK is then handled here rather than by
  /// the app's activation shortcut, which fires on key down and cannot tell a hold.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (widget.onLongSelect == null || !_okKeys.contains(event.logicalKey)) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) {
      _longFired = false;
      _holdTimer?.cancel();
      _holdTimer = Timer(kLongSelect, () {
        _holdTimer = null;
        _longFired = true;
        if (mounted && ModalRoute.of(context)?.isCurrent != false) widget.onLongSelect!();
      });
    } else if (event is KeyRepeatEvent) {
      // The system repeats a held key once it counts as a long press: no need to wait
      // for the timer (and injected presses come with no real time in between).
      if (_holdTimer != null) {
        _holdTimer!.cancel();
        _holdTimer = null;
        _longFired = true;
        if (ModalRoute.of(context)?.isCurrent != false) widget.onLongSelect!();
      }
    } else if (event is KeyUpEvent) {
      final bool held = _holdTimer == null;
      _holdTimer?.cancel();
      _holdTimer = null;
      if (!held && !_longFired) _select();
    }
    return KeyEventResult.handled;
  }

  /// Only listened to while focused.
  void _onVisibility() => setState(() {});

  void _onFocusChange(bool focused) {
    if (!focused) {
      _holdTimer?.cancel();
      _holdTimer = null;
    }
    if (focused == _focused) return;
    setState(() => _focused = focused);
    if (!focused) {
      tvFocusVisible.removeListener(_onVisibility);
      return;
    }
    tvFocusVisible.addListener(_onVisibility);
    if (widget.scrollOnFocus && tvFocusVisible.value) {
      tvRevealFocused(context, duration: _opening ? Duration.zero : kTvScrollDuration);
    }
    widget.onFocus?.call();
  }

  @override
  Widget build(BuildContext context) {
    return Actions(
      actions: _actions,
      child: Focus(
        focusNode: widget.focusNode ?? _ownNode,
        autofocus: widget.autofocus && !_autofocusBlocked,
        onFocusChange: _onFocusChange,
        onKeyEvent: _onKey,
        child: _touchable(widget.builder(context, _focused && tvFocusVisible.value)),
      ),
    );
  }

  Widget _touchable(Widget child) {
    final VoidCallback? onTap = widget.onSelect == null ? null : _select;
    final BorderRadius? ripple = widget.ripple;
    if (ripple == null || !touchRipples) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: widget.onLongSelect,
        child: child,
      );
    }
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned.fill(
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              onLongPress: widget.onLongSelect,
              borderRadius: ripple,
              // The theme has none, for the TV.
              splashFactory: InkRipple.splashFactory,
              splashColor: AppColors.pressed,
              canRequestFocus: false,
              enableFeedback: false,
            ),
          ),
        ),
      ],
    );
  }
}
