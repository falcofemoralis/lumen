import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config.dart';
import '../../core/i18n.dart';
import '../../core/ordering.dart';
import '../../theme.dart';
import '../../tv/tv_focus_region.dart';
import '../../tv/tv_focusable.dart';
import '../../widgets/tv_button.dart';
import '../../widgets/tv_dialog.dart';

/// Something that can be put in another place, see [showSettingReorder].
typedef ReorderItem = ({String id, String label, IconData? icon});

/// Puts [items] (in their default order) in the order the user wants: dragged on a phone; with
/// a remote OK picks one up, Up and Down move it, OK or Back puts it down. Every change is
/// applied at once through [onChanged], with no ids when it is the default order again.
Future<void> showSettingReorder(
  BuildContext context, {
  required String title,
  required List<ReorderItem> items,
  required List<String> order,
  required ValueChanged<List<String>> onChanged,
}) {
  return showTvDialog<void>(
    context,
    label: title,
    maxWidth: 360,
    side: true,
    builder: (context) =>
        _ReorderDialog(title: title, items: items, order: order, onChanged: onChanged),
  );
}

class _ReorderDialog extends ConsumerStatefulWidget {
  const _ReorderDialog({
    required this.title,
    required this.items,
    required this.order,
    required this.onChanged,
  });

  final String title;
  final List<ReorderItem> items;
  final List<String> order;
  final ValueChanged<List<String>> onChanged;

  @override
  ConsumerState<_ReorderDialog> createState() => _ReorderDialogState();
}

class _ReorderDialogState extends ConsumerState<_ReorderDialog> {
  late List<ReorderItem> _items = [...inOrder(widget.items, widget.order, (item) => item.id)];

  /// The one picked up with the remote.
  String? _held;

  void _report() {
    final List<String> ids = [for (final item in _items) item.id];
    final bool isDefault = ids.indexed.every((e) => e.$2 == widget.items[e.$1].id);
    widget.onChanged(isDefault ? const [] : ids);
  }

  void _move(int from, int to) => setState(() => _items.insert(to, _items.removeAt(from)));

  void _toggle(String id) {
    final bool dropped = _held != null;
    setState(() => _held = dropped ? null : id);
    if (!dropped) return;
    tvTraversalPolicy.forgetSteps(FocusManager.instance.primaryFocus);
    _report();
  }

  void _reset() {
    setState(() {
      _held = null;
      _items = [...widget.items];
    });
    _report();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final String? held = _held;
    if (held == null || event is KeyUpEvent) return KeyEventResult.ignored;
    final int step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => -1,
      LogicalKeyboardKey.arrowDown => 1,
      // Focus stays with what is held.
      LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowRight => 0,
      _ => 2,
    };
    if (step == 2) return KeyEventResult.ignored;
    final int index = _items.indexWhere((item) => item.id == held);
    final int target = (index + step).clamp(0, _items.length - 1);
    if (target != index) _move(index, target);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final bool isTV = ref.watch(isTvProvider);
    return PopScope(
      canPop: _held == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _held != null) _toggle(_held!);
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                widget.title,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                isTV
                    ? t('Press OK to pick an item up, move it with Up and Down, then press OK again.')
                    : t('Drag the items into the order you want.'),
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
            ),
            Flexible(child: isTV ? _tvList() : _phoneList()),
            Align(
              alignment: Alignment.centerRight,
              child: TvButton(
                label: t('Default order'),
                icon: LucideIcons.rotateCcw,
                onPressed: _reset,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tvList() => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: SingleChildScrollView(
          child: Column(
            children: [
              for (final (int index, ReorderItem item) in _items.indexed)
                TvFocusable(
                  // Moves along, and the focus with it.
                  key: ValueKey(item.id),
                  autofocus: index == 0,
                  onSelect: () => _toggle(item.id),
                  builder: (context, focused) => _Row(
                    item: item,
                    focused: focused,
                    end: item.id == _held ? LucideIcons.chevronsUpDown : null,
                  ),
                ),
            ],
          ),
        ),
      );

  Widget _phoneList() => ReorderableListView.builder(
        shrinkWrap: true,
        buildDefaultDragHandles: false,
        itemCount: _items.length,
        onReorderItem: (from, to) {
          _move(from, to);
          _report();
        },
        proxyDecorator: (child, index, animation) => Material(
          color: AppColors.surfaceHigh,
          borderRadius: const BorderRadius.all(Radius.circular(8)),
          child: child,
        ),
        itemBuilder: (context, index) => ReorderableDragStartListener(
          key: ValueKey(_items[index].id),
          index: index,
          child: _Row(item: _items[index], focused: false, end: LucideIcons.gripVertical),
        ),
      );
}

class _Row extends StatelessWidget {
  const _Row({required this.item, required this.focused, required this.end});

  final ReorderItem item;
  final bool focused;
  final IconData? end;

  @override
  Widget build(BuildContext context) {
    final Color color = focused ? AppColors.textFocused : AppColors.text;
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: focused ? AppColors.focused : const Color(0x00000000),
        borderRadius: const BorderRadius.all(Radius.circular(8)),
      ),
      child: Row(
        spacing: 12,
        children: [
          if (item.icon case final IconData icon) Icon(icon, size: 20, color: color),
          Expanded(
            child: Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 15, color: color),
            ),
          ),
          if (end case final IconData end) Icon(end, size: 20, color: color),
        ],
      ),
    );
  }
}
