import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/config.dart';
import '../core/i18n.dart';
import '../theme.dart';
import '../tv/tv_focus_region.dart';
import 'tv_button.dart';
import 'tv_picker.dart' show kTvSideMargin, phoneSideMargin;
import 'tv_text_field.dart';

/// Opens a modal panel (RN ThemedOverlay): in the middle or at the right, like the lists of
/// [showTvPicker]: on a TV when [side] is set, on a phone whenever it is held sideways. Back
/// closes it.
Future<T?> showTvDialog<T>(
  BuildContext context, {
  required String label,
  required WidgetBuilder builder,
  double maxWidth = 420,
  bool side = false,
}) {
  final bool isTV = ProviderScope.containerOf(context, listen: false).read(isTvProvider);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: label,
    barrierColor: const Color(0x99000000),
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (context, animation, secondaryAnimation) => _KeyboardAvoider(
      builder: (context, keyboard) {
        final double free = MediaQuery.sizeOf(context).height - keyboard;
        final bool atSide =
            isTV ? side : MediaQuery.orientationOf(context) == Orientation.landscape;
        return Container(
          alignment: atSide ? Alignment.centerRight : Alignment.center,
          // Off the edges of a phone.
          padding: EdgeInsets.only(
            left: 16,
            right: !atSide
                ? 16
                : isTV
                ? kTvSideMargin
                : phoneSideMargin(context),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: maxWidth,
              maxHeight: keyboard > 0 ? free - 24 : free * 0.85,
            ),
            // A dialog route has no Material above it, which text styles come from.
            child: Material(
              color: AppColors.backgroundLight,
              borderRadius: const BorderRadius.all(Radius.circular(16)),
              child: TvFocusRegion(
                debugLabel: 'dialog:$label',
                // The dialog is clear of a phone's status bar: its lists need no room for it.
                child: MediaQuery.removePadding(
                  context: context,
                  removeLeft: true,
                  removeTop: true,
                  removeRight: true,
                  removeBottom: true,
                  child: Builder(builder: builder),
                ),
              ),
            ),
          ),
        );
      },
    ),
    transitionBuilder: (context, animation, secondaryAnimation, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}

/// Asks to confirm something (RN ConfirmOverlay). True only when confirmed; focus starts
/// on Cancel, so a stray OK does no harm.
Future<bool> showTvConfirm(
  BuildContext context, {
  required String title,
  String? message,
  String? confirmLabel,
}) async {
  final bool? result = await showTvDialog<bool>(
    context,
    label: title,
    builder: (context) => Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          if (message != null)
            Text(
              message,
              style: TextStyle(
                fontSize: 14,
                color: AppColors.textSecondary,
              ),
            ),
          const SizedBox(height: 4),
          DialogButtons(
            children: [
              TvButton(
                label: t('Cancel'),
                autofocus: true,
                onPressed: () => Navigator.of(context).pop(false),
              ),
              TvButton(
                label: confirmLabel ?? t('Accept'),
                onPressed: () => Navigator.of(context).pop(true),
              ),
            ],
          ),
        ],
      ),
    ),
  );
  return result ?? false;
}

/// The buttons at the bottom of a dialog. What does not fit in one row goes on in another: the
/// labels are long in some languages, and larger still with the font size of the system.
class DialogButtons extends StatelessWidget {
  const DialogButtons({super.key, required this.children, this.alignment = WrapAlignment.end});

  final List<Widget> children;
  final WrapAlignment alignment;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: alignment,
          spacing: 12,
          runSpacing: 12,
          children: children,
        ),
      );
}

/// Keeps its content in the part of the screen the on-screen keyboard leaves free: the
/// content is laid out above the keyboard and [builder] gets the keyboard's height.
///
/// Phone keyboards report their height (the view insets). TV keyboards do not, so while
/// a [TvTextField] is being edited and nothing is reported, a TV-sized keyboard is
/// assumed ([kTvKeyboardHeightFactor]).
class _KeyboardAvoider extends StatelessWidget {
  const _KeyboardAvoider({required this.builder});

  final Widget Function(BuildContext context, double keyboard) builder;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TvTextFieldState?>(
      valueListenable: tvEditingField,
      builder: (context, editing, _) {
        final double reported = MediaQuery.viewInsetsOf(context).bottom;
        final double keyboard = reported > 0
            ? reported
            : editing != null
            ? MediaQuery.sizeOf(context).height * kTvKeyboardHeightFactor
            : 0;
        return AnimatedPadding(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          padding: EdgeInsets.only(bottom: keyboard),
          child: builder(context, keyboard),
        );
      },
    );
  }
}
