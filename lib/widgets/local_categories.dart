import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/i18n.dart';
import '../core/local_library.dart';
import '../core/messages.dart';
import '../theme.dart';
import '../tv/tv_focusable.dart';
import 'tv_button.dart';
import 'tv_dialog.dart';
import 'tv_text_field.dart';

const int _maxTitleLength = 40;

/// Asks for the name of a new bookmark category and creates it.
Future<void> showNewCategoryDialog(BuildContext context) => showTvDialog<void>(
      context,
      label: t('New category'),
      builder: (context) => const _NewCategoryDialog(),
    );

class _NewCategoryDialog extends ConsumerStatefulWidget {
  const _NewCategoryDialog();

  @override
  ConsumerState<_NewCategoryDialog> createState() => _NewCategoryDialogState();
}

class _NewCategoryDialogState extends ConsumerState<_NewCategoryDialog> {
  final TextEditingController _title = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _create() {
    switch (ref.read(localBookmarksProvider.notifier).createCategory(_title.text)) {
      case null:
        Navigator.of(context).pop();
      case CategoryTitleError.exists:
        Messages.show(t('Category already exists'));
      case CategoryTitleError.empty:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Text(
            t('New category'),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          TvTextField(
            controller: _title,
            placeholder: t('Category name'),
            autofocus: true,
            maxLength: _maxTitleLength,
            textInputAction: TextInputAction.done,
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            spacing: 12,
            children: [
              TvButton(label: t('Cancel'), onPressed: () => Navigator.of(context).pop()),
              TvButton(label: t('Create'), onPressed: _create),
            ],
          ),
        ],
      ),
    );
  }
}

/// The bookmark categories on this device, to add and delete (RN LocalCategoriesOverlay).
Future<void> showManageCategoriesDialog(BuildContext context) => showTvDialog<void>(
  context,
  label: t('Manage categories'),
  side: true,
  builder: (context) => const _ManageCategoriesDialog(),
);

class _ManageCategoriesDialog extends ConsumerStatefulWidget {
  const _ManageCategoriesDialog();

  @override
  ConsumerState<_ManageCategoriesDialog> createState() => _ManageCategoriesDialogState();
}

class _ManageCategoriesDialogState extends ConsumerState<_ManageCategoriesDialog> {
  final FocusNode _newNode = FocusNode(debugLabel: 'new-category');

  @override
  void dispose() {
    _newNode.dispose();
    super.dispose();
  }

  Future<void> _delete(LocalCategory category) async {
    final bool confirmed = await showTvConfirm(
      context,
      title: category.title,
      message: t('The category and its bookmarks will be removed from this device.'),
      confirmLabel: t('Delete'),
    );
    if (!confirmed || !mounted) return;
    ref.read(localBookmarksProvider.notifier).deleteCategory(category.id);
    // Its row, which had focus, goes away.
    _newNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final List<LocalCategory> categories =
        ref.watch(localBookmarksProvider.select((b) => b.categories));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              t('Manage categories'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          if (categories.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                t('No bookmarks group'),
                style: TextStyle(color: AppColors.textSecondary),
              ),
            )
          else
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                children: [
                  for (final LocalCategory c in categories)
                    _CategoryRow(key: ValueKey(c.id), category: c, onDelete: () => _delete(c)),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TvButton(
              label: t('New category'),
              icon: LucideIcons.plus,
              autofocus: true,
              focusNode: _newNode,
              onPressed: () => showNewCategoryDialog(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({super.key, required this.category, required this.onDelete});

  final LocalCategory category;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: Row(
        spacing: 16,
        children: [
          Expanded(
            child: Text(
              category.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15),
            ),
          ),
          Text(
            '${category.filmIds.length}',
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          TvFocusable(
            onSelect: onDelete,
            ripple: const BorderRadius.all(Radius.circular(20)),
            builder: (context, focused) => Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: focused ? AppColors.focused : const Color(0x00000000),
                shape: BoxShape.circle,
              ),
              child: Icon(
                LucideIcons.trash2,
                size: 20,
                color: focused ? AppColors.textFocused : AppColors.text,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
