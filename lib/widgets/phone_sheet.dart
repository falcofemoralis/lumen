import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// A form at the bottom of the screen, as tall as it needs to be and above the keyboard
/// (RN ThemedBottomSheet around the inputs of LoginForm).
Future<T?> showPhoneForm<T>(BuildContext context, {required WidgetBuilder builder}) =>
    _showSheet<T>(
      context,
      color: AppColors.backgroundLight,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _Handle(),
          Flexible(child: SingleChildScrollView(child: builder(context))),
        ],
      ),
    );

/// A panel from the bottom of the screen that is pulled up to full height or down to close
/// it (RN ThemedBottomSheet). [builder] has to scroll with the controller it is given: that
/// is what moves the panel once the list is at its top. [footer] stays on screen below it,
/// above the keyboard.
Future<T?> showPhoneSheet<T>(
  BuildContext context, {
  String? title,
  required Widget Function(BuildContext context, ScrollController controller) builder,
  Widget? footer,
}) {
  return _showSheet<T>(
    context,
    color: AppColors.backgroundLight,
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.6,
            minChildSize: 0.35,
            maxChildSize: 1,
            snap: true,
            snapSizes: const [0.6],
            builder: (context, controller) => LayoutBuilder(
              builder: (context, constraints) => Column(
                children: [
                  // A keyboard leaves next to nothing of a phone on its side: the list
                  // gets what there is.
                  if (constraints.maxHeight >= 40) const _Handle(),
                  if (title != null && constraints.maxHeight >= 120)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        title,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                    ),
                  Expanded(child: builder(context, controller)),
                ],
              ),
            ),
          ),
        ),
        ?footer,
      ],
    ),
  );
}

Future<T?> _showSheet<T>(
  BuildContext context, {
  required Color color,
  required WidgetBuilder builder,
}) =>
    showModalBottomSheet<T>(
      context: context,
      // Over the bottom bar as well.
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: color,
      constraints: const BoxConstraints(maxWidth: 640),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      clipBehavior: Clip.antiAlias,
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: builder(context),
      ),
    );

class _Handle extends StatelessWidget {
  const _Handle();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Container(
          width: 36,
          height: 4,
          decoration: BoxDecoration(
            color: AppColors.border,
            borderRadius: const BorderRadius.all(Radius.circular(2)),
          ),
        ),
      );
}
