import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/config.dart';
import '../theme.dart';
import '../tv/tv_focus_region.dart';
import '../tv/tv_focusable.dart';
import '../tv/tv_scroll.dart';

/// Lists opened over a TV page show this many rows at once (RN ThemedSimpleList).
const int kTvListRows = 5;
const double kTvListRowHeight = 48;

/// Dialogs on a TV stand at the right, this far from the edge (RN ThemedOverlay).
const double kTvSideMargin = 64;

class TvPickerOption<T> {
  const TvPickerOption(this.label, this.value, {this.leading, this.trailing});

  final String label;
  final T value;

  /// Small pictures before and after the label.
  final Widget? leading;
  final Widget? trailing;
}

/// A modal list of options to pick one from (sorting, quality, voice...). Focus starts
/// on the [selected] option; Back closes it without a choice (null).
Future<T?> showTvPicker<T>(
  BuildContext context, {
  required String title,
  required List<TvPickerOption<T>> options,
  T? selected,
}) {
  final bool isTV = ProviderScope.containerOf(context, listen: false).read(isTvProvider);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: title,
    barrierColor: const Color(0x99000000),
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (context, animation, secondaryAnimation) => isTV
        ? TvSidePanel(
            child: TvOptionList<T>(
              title: title,
              options: options,
              selected: selected,
              onSelect: (value) => Navigator.of(context).pop(value),
            ),
          )
        : PhonePanel(
            child: TvOptionList<T>(
              title: title,
              options: options,
              selected: selected,
              phone: true,
              onSelect: (value) => Navigator.of(context).pop(value),
            ),
          ),
    transitionBuilder: (context, animation, secondaryAnimation, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}

/// The box at the right of a TV screen that lists are shown in.
class TvSidePanel extends StatelessWidget {
  const TvSidePanel({super.key, required this.child, this.cover});

  final Widget child;

  /// Laid over the whole panel, its margins included: the shade while something loads.
  final Widget? cover;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: Padding(
      padding: const EdgeInsets.only(left: 8, right: kTvSideMargin),
      child: _PanelBox(cover: cover, child: child),
    ),
  );
}

/// How far from the right edge a phone held sideways shows its dialogs (RN ThemedOverlay).
double phoneSideMargin(BuildContext context) => MediaQuery.sizeOf(context).width * 0.1;

/// The same box on a phone (RN ThemedOverlay): in the middle and nearly as wide as the screen,
/// or a narrow one at the right when the phone is held sideways.
class PhonePanel extends StatelessWidget {
  const PhonePanel({super.key, required this.child, this.cover, this.sideWidth = 320});

  final Widget child;

  /// See [TvSidePanel.cover].
  final Widget? cover;

  /// How wide it gets with the phone on its side.
  final double sideWidth;

  @override
  Widget build(BuildContext context) {
    final bool sideways = MediaQuery.orientationOf(context) == Orientation.landscape;
    return Align(
      alignment: sideways ? Alignment.centerRight : Alignment.center,
      child: Padding(
        padding: sideways
            ? EdgeInsets.only(left: 8, right: phoneSideMargin(context))
            : const EdgeInsets.symmetric(horizontal: 8),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: sideways ? sideWidth : 480,
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: _PanelBox(cover: cover, child: child),
        ),
      ),
    );
  }
}

class _PanelBox extends StatelessWidget {
  const _PanelBox({required this.child, required this.cover});

  final Widget child;
  final Widget? cover;

  // A dialog route has no Material above it, which text styles come from.
  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.backgroundLight,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: AppColors.darkBorder),
      borderRadius: const BorderRadius.all(Radius.circular(16)),
    ),
    clipBehavior: Clip.antiAlias,
    child: Stack(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          // The box is clear of a phone's system bars: lists and scrollbars need no room for them.
          child: MediaQuery.removePadding(
            context: context,
            removeLeft: true,
            removeTop: true,
            removeRight: true,
            removeBottom: true,
            child: child,
          ),
        ),
        if (cover case final Widget cover) Positioned.fill(child: cover),
      ],
    ),
  );
}

/// A list in a dialog: on a TV no higher than [kTvListRows] rows, with the focused one in the
/// middle.
class TvShortList extends ConsumerWidget {
  const TvShortList({super.key, required this.child, this.rowHeight = kTvListRowHeight});

  final Widget child;
  final double rowHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) => !ref.watch(isTvProvider)
      ? child
      : ConstrainedBox(
          constraints: BoxConstraints(maxHeight: rowHeight * kTvListRows),
          child: TvScrollCentered(child: child),
        );
}

/// A title and up to [kTvListRows] rows of options. It opens with the [selected] one in the
/// middle and focused; from there the list moves under the focus.
class TvOptionList<T> extends StatefulWidget {
  const TvOptionList({
    super.key,
    required this.title,
    required this.options,
    required this.onSelect,
    this.selected,
    this.action,
    this.phone = false,
  });

  final String title;
  final List<TvPickerOption<T>> options;
  final T? selected;
  final ValueChanged<T> onSelect;

  /// A small button at the end of the title.
  final Widget? action;

  /// Larger, and as wide as what it is in.
  final bool phone;

  @override
  State<TvOptionList<T>> createState() => _TvOptionListState<T>();
}

class _TvOptionListState<T> extends State<TvOptionList<T>> {
  static const double _width = 300;

  double get _headerHeight => widget.phone ? 40 : 34;

  /// How much of the screen the rows may take.
  double get _maxScreenPart => widget.phone ? 0.8 : 0.7;

  int get _selected => widget.options.indexWhere((o) => o.value == widget.selected);
  ScrollController? _scroll;
  double _viewport = 0;
  bool _opened = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final double room = MediaQuery.sizeOf(context).height * _maxScreenPart - _headerHeight;
    final int rows = math.max(
      1,
      [widget.options.length, kTvListRows, room ~/ kTvListRowHeight].reduce(math.min),
    );
    _viewport = rows * kTvListRowHeight;
    _scroll ??= ScrollController(initialScrollOffset: _offsetOf(_selected));
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  /// Where the row is in the middle, as far as the ends of the list let it.
  double _offsetOf(int index) {
    final double end = widget.options.length * kTvListRowHeight - _viewport;
    return (index * kTvListRowHeight - (_viewport - kTvListRowHeight) / 2).clamp(
      0,
      math.max(0, end),
    );
  }

  void _onFocus(int index) {
    final double target = _offsetOf(index);
    final ScrollController scroll = _scroll!;
    // The first focus is the list opening.
    final bool opening = !_opened;
    _opened = true;
    if ((scroll.offset - target).abs() < 0.5) return;
    if (opening) {
      scroll.jumpTo(target);
    } else {
      scroll.animateTo(target, duration: kTvScrollDuration, curve: kTvScrollCurve);
    }
  }

  @override
  Widget build(BuildContext context) {
    return TvFocusRegion(
      debugLabel: 'picker',
      child: SizedBox(
        width: widget.phone ? double.infinity : _width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: double.infinity,
              height: _headerHeight,
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Padding(
                    padding: widget.phone
                        ? const EdgeInsets.fromLTRB(44, 0, 44, 4)
                        : const EdgeInsets.fromLTRB(32, 0, 32, 6),
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: widget.phone ? 16 : 14,
                        fontWeight: FontWeight.w500,
                        color: widget.phone ? AppColors.text : AppColors.textSecondary,
                      ),
                    ),
                  ),
                  if (widget.action case final Widget action)
                    Positioned(right: 0, top: 0, child: action),
                ],
              ),
            ),
            if (widget.phone) const SizedBox(height: 6),
            SizedBox(
              height: _viewport,
              child: _scrollbar(ListView.builder(
                controller: _scroll,
                padding: EdgeInsets.zero,
                itemExtent: kTvListRowHeight,
                itemCount: widget.options.length,
                itemBuilder: (context, index) {
                  final TvPickerOption<T> option = widget.options[index];
                  return TvFocusable(
                    autofocus: index == math.max(0, _selected),
                    // The list does it itself.
                    scrollOnFocus: false,
                    ripple: BorderRadius.circular(_rowRadius),
                    onFocus: () => _onFocus(index),
                    onSelect: () => widget.onSelect(option.value),
                    builder: (context, focused) => _OptionRow(
                      option: option,
                      height: kTvListRowHeight,
                      padding: widget.phone ? 12 : 10,
                      radius: _rowRadius,
                      fontSize: widget.phone ? 15 : 14,
                      color: focused ? AppColors.textFocused : AppColors.text,
                      background: focused
                          ? AppColors.focused
                          : index == _selected
                          ? AppColors.primary
                          : const Color(0x00000000),
                    ),
                  );
                },
              )),
            ),
          ],
        ),
      ),
    );
  }

  double get _rowRadius => widget.phone ? 16 : 12;

  /// On a phone, says that there is more than what is in view.
  Widget _scrollbar(Widget list) => widget.phone
      ? RawScrollbar(
          controller: _scroll,
          thumbColor: AppColors.border,
          thickness: 3,
          radius: const Radius.circular(2),
          thumbVisibility: widget.options.length * kTvListRowHeight > _viewport,
          child: list,
        )
      : list;
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.option,
    required this.height,
    required this.padding,
    required this.radius,
    required this.fontSize,
    required this.color,
    required this.background,
  });

  final TvPickerOption<Object?> option;
  final double height;
  final double padding;
  final double radius;
  final double fontSize;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: EdgeInsets.symmetric(horizontal: padding),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.all(Radius.circular(radius)),
      ),
      child: Row(
        spacing: 10,
        children: [
          ?option.leading,
          Expanded(
            child: Row(
              spacing: 10,
              children: [
                Flexible(
                  child: Text(
                    option.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: fontSize, color: color),
                  ),
                ),
                ?option.trailing,
              ],
            ),
          ),
        ],
      ),
    );
  }
}
