import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../tv/tv_focusable.dart';
import 'film_card_tile.dart' show kFocusAnimation;

/// The field being typed into, if any. TV keyboards float over the app without
/// reporting their height (the view insets stay zero), so dialogs watch this to make
/// room for the keyboard themselves (see showTvDialog).
final ValueNotifier<TvTextFieldState?> tvEditingField = ValueNotifier(null);

const MethodChannel _ime = MethodChannel('lumen/ime');

/// How long a keyboard may take to open and to start taking the keys of the remote: that
/// is seconds on a slow TV.
const Duration _kKeyboardOpening = Duration(seconds: 4);

/// Whether the keyboard is on the screen; null when the system does not tell (Android 10
/// and older).
Future<bool?> _isKeyboardShown() async {
  try {
    return await _ime.invokeMethod<bool>('isShown');
  } on MissingPluginException {
    return null;
  }
}

/// Keyboard visibility from the platform (ImeChannel.kt, Android 11+ only): a keyboard
/// closed with Back ends the editing.
void _listenToKeyboard() {
  int events = 0;
  bool shown = false;
  _ime.setMethodCallHandler((call) async {
    if (call.method != 'visibility') return;
    final int event = ++events;
    if (call.arguments != false) {
      shown = true;
      tvEditingField.value?._opening?.cancel();
      return;
    }
    // A "hidden" without a keyboard shown before is no close (a keyboard that is still
    // starting reports one).
    if (!shown) return;
    shown = false;
    // Moving on to the next field hides the keyboard for a moment and shows it again:
    // only a keyboard that stays hidden was closed by the user.
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (event == events) tvEditingField.value?._keyboardClosed();
  });
}

bool _keyboardListened = false;

/// How much of the screen height a TV keyboard covers (Gboard / Leanback: about 44%).
const double kTvKeyboardHeightFactor = 0.45;

/// A text input for the remote (RN ThemedInput on TV).
///
/// Moving focus over it does nothing: a plain TextField would open the on-screen
/// keyboard the moment the D-pad passes it. OK starts editing (focus goes to the inner
/// field and the keyboard shows); submitting, Back, Up or Down end it and put focus back
/// on the box, so the D-pad carries on from there.
class TvTextField extends StatefulWidget {
  const TvTextField({
    super.key,
    required this.controller,
    this.placeholder,
    this.onChanged,
    this.onSubmitted,
    this.focusNode,
    this.autofocus = false,
    this.height = 48,
    this.obscureText = false,
    this.keyboardType,
    this.textInputAction = TextInputAction.search,
    this.maxLength,
  });

  final TextEditingController controller;
  final String? placeholder;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// The box's node (what the D-pad lands on), not the inner field's.
  final FocusNode? focusNode;
  final bool autofocus;
  final double height;
  final bool obscureText;
  final TextInputType? keyboardType;
  final TextInputAction textInputAction;
  final int? maxLength;

  @override
  State<TvTextField> createState() => TvTextFieldState();
}

class TvTextFieldState extends State<TvTextField> {
  FocusNode? _ownBoxNode;
  FocusNode get _boxNode =>
      widget.focusNode ?? (_ownBoxNode ??= FocusNode(debugLabel: 'text-box'));

  /// Only focusable while editing, so traversal never stops on it.
  final FocusNode _fieldNode = FocusNode(
    debugLabel: 'text-field',
    canRequestFocus: false,
  );

  bool _editing = false;

  bool get editing => _editing;

  /// Runs until the keyboard asked for is there, or should be.
  Timer? _opening;

  void _expectKeyboard() {
    _opening?.cancel();
    _opening = Timer(_kKeyboardOpening, () {});
  }

  @override
  void initState() {
    super.initState();
    if (!_keyboardListened) {
      _keyboardListened = true;
      _listenToKeyboard();
    }
    _fieldNode.onKeyEvent = _onFieldKey;
    _fieldNode.addListener(_onFieldFocus);
  }

  @override
  void dispose() {
    if (tvEditingField.value == this) tvEditingField.value = null;
    _opening?.cancel();
    _fieldNode.dispose();
    _ownBoxNode?.dispose();
    super.dispose();
  }

  /// Starts editing, as if OK was pressed on the box. [caret] places the caret there.
  void startEditing({int? caret}) {
    if (caret != null) _holdCaret(caret);
    _fieldNode.canRequestFocus = true;
    _expectKeyboard();
    _setEditing(true);
    _fieldNode.requestFocus();
    // Once a dialog has moved out of the keyboard's way, scroll this field into view.
    Future<void>.delayed(const Duration(milliseconds: 200), () {
      if (mounted && _editing) {
        Scrollable.ensureVisible(
          context,
          alignment: 0.5,
          duration: const Duration(milliseconds: 150),
        );
      }
    });
  }

  /// TV keyboards move the caret to the end of the text as they open: puts it back at
  /// [caret] until typing starts or the keyboard has settled.
  void _holdCaret(int caret) {
    final TextEditingController controller = widget.controller;
    final String text = controller.text;
    final TextSelection wanted = TextSelection.collapsed(offset: caret);
    late final VoidCallback listener;
    void release() => controller.removeListener(listener);
    listener = () {
      if (controller.text != text) {
        release();
      } else if (controller.selection != wanted) {
        // After the change being reported now has gone through.
        scheduleMicrotask(() {
          if (mounted && controller.text == text) controller.selection = wanted;
        });
      }
    };
    controller.selection = wanted;
    controller.addListener(listener);
    Future<void>.delayed(const Duration(milliseconds: 1500), () {
      if (mounted) release();
    });
  }

  void _setEditing(bool editing) {
    setState(() => _editing = editing);
    if (editing) {
      tvEditingField.value = this;
    } else if (tvEditingField.value == this) {
      tvEditingField.value = null;
    }
  }

  void _stopEditing({TraversalDirection? move}) {
    if (!_editing) return;
    _fieldNode.canRequestFocus = false;
    _setEditing(false);
    _boxNode.requestFocus();
    if (move != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _boxNode.focusInDirection(move),
      );
    }
  }

  void _keyboardClosed() {
    if (mounted) _stopEditing();
  }

  void _onFieldFocus() {
    // Focus taken elsewhere (a dialog, the drawer) ends editing too.
    if (!_fieldNode.hasFocus && _editing) {
      _fieldNode.canRequestFocus = false;
      _setEditing(false);
    }
  }

  /// The D-pad was pressed while editing. The keyboard takes such a key itself, so one that
  /// got here means it was closed (with Back, which the app never sees): the D-pad goes back
  /// to moving focus. Unless the keyboard is only just opening, or is there and let the key
  /// through: giving up the field then would close it as soon as a letter is looked for.
  Future<void> _onDirection(TraversalDirection direction) async {
    if (_opening?.isActive ?? false) return;
    if (await _isKeyboardShown() ?? false) return;
    if (mounted) _stopEditing(move: direction);
  }

  KeyEventResult _onFieldKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final LogicalKeyboardKey key = event.logicalKey;
    if (key == LogicalKeyboardKey.goBack || key == LogicalKeyboardKey.escape) {
      _stopEditing();
      return KeyEventResult.handled;
    }
    final TraversalDirection? direction = switch (key) {
      LogicalKeyboardKey.arrowUp => TraversalDirection.up,
      LogicalKeyboardKey.arrowDown => TraversalDirection.down,
      LogicalKeyboardKey.arrowLeft => TraversalDirection.left,
      LogicalKeyboardKey.arrowRight => TraversalDirection.right,
      _ => null,
    };
    if (direction != null) {
      _onDirection(direction);
      return KeyEventResult.handled;
    }
    // Opens the keyboard again.
    if (key == LogicalKeyboardKey.select) {
      _expectKeyboard();
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _onSubmitted(String value) {
    _stopEditing();
    widget.onSubmitted?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      focusNode: _boxNode,
      autofocus: widget.autofocus,
      onSelect: startEditing,
      builder: (context, focused) {
        // The box keeps focus (its field is inside it) while editing; it is only lit
        // while the D-pad rests on it.
        final bool lit = focused && !_editing;
        return AnimatedContainer(
          duration: kFocusAnimation,
          height: widget.height,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            color: lit ? AppColors.focused : AppColors.surfaceHigh,
            borderRadius: BorderRadius.all(Radius.circular(widget.height / 2)),
            border: Border.all(
              color: _editing ? AppColors.secondary : const Color(0x00000000),
              width: 2,
            ),
          ),
          // Until then a tap is for the box: the field would take it and do nothing.
          child: IgnorePointer(
            ignoring: !_editing,
            child: TextField(
              controller: widget.controller,
              focusNode: _fieldNode,
              // TextField sets this on the node itself, whatever the node was created with.
              canRequestFocus: _editing,
              obscureText: widget.obscureText,
              keyboardType: widget.keyboardType,
              inputFormatters: [
                if (widget.maxLength != null) LengthLimitingTextInputFormatter(widget.maxLength),
              ],
              textInputAction: widget.textInputAction,
              onChanged: widget.onChanged,
              onSubmitted: _onSubmitted,
              // Not editing: the field only shows the text and never takes focus itself.
              readOnly: !_editing,
              // Selection handles and the paste menu are for touch.
              enableInteractiveSelection: !tvFocusVisible.value,
              showCursor: _editing,
              style: TextStyle(
                fontSize: 15,
                color: lit ? AppColors.textFocused : AppColors.text,
              ),
              cursorColor: AppColors.secondary,
              decoration: InputDecoration.collapsed(
                hintText: widget.placeholder,
                hintStyle: TextStyle(
                  fontSize: 15,
                  color: lit
                      ? AppColors.textFocused.withValues(alpha: 0.6)
                      : AppColors.textSecondary,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
