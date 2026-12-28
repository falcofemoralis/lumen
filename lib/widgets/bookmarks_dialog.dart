import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/local_library.dart';
import '../core/messages.dart';
import '../core/session.dart';
import '../theme.dart';
import '../tv/tv_focusable.dart';
import 'local_categories.dart';
import 'login_form.dart';
import 'tv_button.dart';
import 'tv_dialog.dart';
import 'tv_picker.dart';

/// The bookmark categories of the account with a check on those holding [film] (RN
/// BookmarksOverlay); OK toggles one. [onChanged] gets the categories after every
/// toggle, and after they were loaded when the film page did not have them. In the local
/// mode the categories are the ones on this device, and new ones can be made here.
Future<void> showBookmarksDialog(
  BuildContext context, {
  required Film film,
  required ValueChanged<List<Bookmark>> onChanged,
}) {
  return showTvDialog<void>(
    context,
    label: t('Bookmarks'),
    side: true,
    builder: (context) => _BookmarksDialog(film: film, onChanged: onChanged),
  );
}

/// The site serves the category size inside the label ("Watch later (12)") and the
/// toggle answers with no new count, so the label is adjusted here.
final RegExp _sizeInTitle = RegExp(r'\((\d+)\)\s*$');

String _withSizeDelta(String title, int delta) {
  final RegExpMatch? match = _sizeInTitle.firstMatch(title);
  if (match == null) return title;
  final int size = int.parse(match.group(1)!) + delta;
  return title.replaceRange(match.start, match.end, '(${size < 0 ? 0 : size})');
}

class _BookmarksDialog extends ConsumerStatefulWidget {
  const _BookmarksDialog({required this.film, required this.onChanged});

  final Film film;
  final ValueChanged<List<Bookmark>> onChanged;

  @override
  ConsumerState<_BookmarksDialog> createState() => _BookmarksDialogState();
}

class _BookmarksDialogState extends ConsumerState<_BookmarksDialog> {
  late final bool _local = ref.read(configProvider).isLocalLibrary;

  /// An empty list is read again: the page may have been loaded before signing in.
  late List<Bookmark>? _bookmarks = _local
      ? ref.read(localBookmarksProvider).forFilm(widget.film.id)
      : widget.film.bookmarks?.isEmpty ?? true
          ? null
          : widget.film.bookmarks;
  Object? _error;

  /// The category being toggled; others wait until it is done.
  String? _pending;

  @override
  void initState() {
    super.initState();
    if (_bookmarks == null) _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final List<Bookmark> bookmarks =
          await ref.read(apiProvider).getFilmBookmarks(widget.film.link);
      if (!mounted) return;
      setState(() => _bookmarks = bookmarks);
      widget.onChanged(bookmarks);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _toggle(Bookmark bookmark) async {
    if (_pending != null) return;
    final bool checked = !(bookmark.isBookmarked ?? false);
    if (_local) {
      ref
          .read(localBookmarksProvider.notifier)
          .toggle(widget.film, bookmark.id, bookmarked: checked);
      return;
    }
    setState(() => _pending = bookmark.id);
    try {
      final api = ref.read(apiProvider);
      if (checked) {
        await api.addBookmark(widget.film.id, bookmark.id);
      } else {
        await api.removeBookmark(widget.film.id, bookmark.id);
      }
      ref.read(bookmarksRevisionProvider.notifier).bump();
      final List<Bookmark> updated = [
        for (final Bookmark b in _bookmarks ?? const [])
          b.id == bookmark.id
              ? Bookmark(
                  id: b.id,
                  title: _withSizeDelta(b.title, checked ? 1 : -1),
                  isBookmarked: checked,
                )
              : b,
      ];
      widget.onChanged(updated);
      if (mounted) setState(() => _bookmarks = updated);
    } catch (error) {
      Messages.error(error);
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_local) {
      ref.listen(localBookmarksProvider, (_, library) {
        final List<Bookmark> bookmarks = library.forFilm(widget.film.id);
        setState(() => _bookmarks = bookmarks);
        widget.onChanged(bookmarks);
      });
    }
    final List<Bookmark>? bookmarks = _bookmarks;
    final Widget body;
    if (bookmarks == null) {
      body = Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: _error == null
              ? SizedBox.square(
                  dimension: 28,
                  child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.text),
                )
              : Text(describeError(_error!), style: TextStyle(color: AppColors.textSecondary)),
        ),
      );
    } else if (bookmarks.isEmpty) {
      body = Padding(
        padding: const EdgeInsets.all(24),
        child: InfoBlock(
          title: t('No bookmarks group'),
          subtitle: _local
              ? t('Create a category to start bookmarking')
              : t('Go to site and create bookmarks group'),
        ),
      );
    } else {
      body = Flexible(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TvShortList(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (int i = 0; i < bookmarks.length; i++)
                  _BookmarkRow(
                    bookmark: bookmarks[i],
                    busy: _pending == bookmarks[i].id,
                    autofocus: i == 0,
                    onSelect: () => _toggle(bookmarks[i]),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
          child: Text(
            t('Bookmarks'),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
        ),
        body,
        if (_local)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: TvButton(
                label: t('New category'),
                icon: LucideIcons.plus,
                autofocus: bookmarks?.isEmpty ?? true,
                onPressed: () => showNewCategoryDialog(context),
              ),
            ),
          ),
      ],
    );
  }
}

class _BookmarkRow extends StatelessWidget {
  const _BookmarkRow({
    required this.bookmark,
    required this.busy,
    required this.autofocus,
    required this.onSelect,
  });

  final Bookmark bookmark;
  final bool busy;
  final bool autofocus;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final bool checked = bookmark.isBookmarked ?? false;
    return TvFocusable(
      autofocus: autofocus,
      onSelect: onSelect,
      ripple: const BorderRadius.all(Radius.circular(12)),
      builder: (context, focused) {
        final Color foreground = focused ? AppColors.textFocused : AppColors.text;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: focused ? AppColors.focused : const Color(0x00000000),
            borderRadius: const BorderRadius.all(Radius.circular(12)),
          ),
          child: Row(
            spacing: 12,
            children: [
              SizedBox.square(
                dimension: 22,
                child: busy
                    ? Padding(
                        padding: const EdgeInsets.all(2),
                        child: CircularProgressIndicator(strokeWidth: 2.5, color: foreground),
                      )
                    : Icon(
                        checked ? LucideIcons.squareCheck : LucideIcons.square,
                        size: 22,
                        color: foreground,
                      ),
              ),
              Expanded(
                child: Text(
                  bookmark.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, color: foreground),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
