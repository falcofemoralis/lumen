import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/local_library.dart';
import '../core/messages.dart';
import '../core/network.dart';
import '../core/session.dart';
import '../theme.dart';
import '../widgets/film_pager.dart';
import '../widgets/local_categories.dart';
import '../widgets/login_form.dart';
import '../widgets/phone_header.dart';
import '../widgets/tv_button.dart';

/// The bookmark categories (RN BookmarksScreen), the account's or (local mode) the
/// ones on this device: one pager tab per category, the films of the selected one below.
class BookmarksScreen extends ConsumerWidget {
  const BookmarksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(configProvider.select((c) => c.isLocalLibrary))) {
      return const _LocalBookmarks();
    }
    if (!ref.watch(sessionProvider)) return const LoginForm(autofocus: true);
    return const _Bookmarks();
  }
}

class _LocalBookmarks extends ConsumerStatefulWidget {
  const _LocalBookmarks();

  @override
  ConsumerState<_LocalBookmarks> createState() => _LocalBookmarksState();
}

class _LocalBookmarksState extends ConsumerState<_LocalBookmarks> {
  /// Kept here: the button moves (and the pager is made anew) as the categories change.
  final FocusNode _manageNode = FocusNode(debugLabel: 'manage-categories');

  String? _openCategory;

  @override
  void dispose() {
    _manageNode.dispose();
    super.dispose();
  }

  Future<void> _manage() async {
    await showManageCategoriesDialog(context);
    if (!mounted || !ref.read(isTvProvider)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _manageNode.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final LocalBookmarks bookmarks = ref.watch(localBookmarksProvider);
    final List<LocalCategory> categories = bookmarks.categories;
    final bool idle = FocusManager.instance.primaryFocus is FocusScopeNode?;
    final Widget manage = TvButton(
      label: t('Manage categories'),
      icon: LucideIcons.folderCog,
      focusNode: _manageNode,
      autofocus: categories.isEmpty && idle,
      onPressed: _manage,
    );
    if (categories.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            InfoBlock(
              title: t('No bookmarks group'),
              subtitle: t('Create a category to start bookmarking'),
            ),
            manage,
          ],
        ),
      );
    }
    final bool isTV = ref.watch(isTvProvider);
    final int open = categories.indexWhere((c) => c.id == _openCategory);
    return FilmPager(
      // Starts over, on the same tab, whenever something was added or removed.
      key: ObjectKey(bookmarks),
      menuTrailing: isTV ? manage : null,
      header: isTV
          ? null
          : Align(
              alignment: Alignment.centerRight,
              child: PhoneRoundButton(
                icon: LucideIcons.folderCog,
                label: t('Manage categories'),
                size: 42,
                color: AppColors.button,
                onTap: _manage,
              ),
            ),
      menu: [for (final c in categories) MenuItem(id: c.id, title: c.title, path: '')],
      initialIndex: open < 0 ? 0 : open,
      onMenuChanged: (menu) => _openCategory = menu.id,
      fetch: (menu, _, _) async => FilmList(films: bookmarks.filmsOf(menu.id), totalPages: 1),
      emptyTitle: t('No items'),
      emptySubtitle: t('Add films to this category from the film page'),
    );
  }
}

class _Bookmarks extends ConsumerStatefulWidget {
  const _Bookmarks();

  @override
  ConsumerState<_Bookmarks> createState() => _BookmarksState();
}

class _BookmarksState extends ConsumerState<_Bookmarks> {
  List<Bookmark>? _bookmarks;
  Object? _error;

  /// Bumped on every reload, so the pager starts over with fresh lists.
  int _version = 0;
  int _generation = 0;

  /// The categories page already holds the first page of the first category; it is used
  /// once instead of being fetched again.
  FilmList? _firstPage;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final int generation = ++_generation;
    setState(() => _error = null);
    try {
      final List<Bookmark> bookmarks = await ref.read(apiProvider).getBookmarks();
      if (!mounted || generation != _generation) return;
      setState(() {
        _bookmarks = bookmarks;
        _firstPage = bookmarks.isEmpty ? null : bookmarks.first.filmList;
        _version++;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() => _error = error);
    }
  }

  Future<FilmList> _fetch(MenuItem menu, int page) {
    final FilmList? first = _firstPage;
    if (first != null && page == 1 && menu.id == _bookmarks?.first.id) {
      _firstPage = null;
      return Future.value(first);
    }
    return ref.read(apiProvider).getBookmarkedFilms(Bookmark(id: menu.id, title: menu.title), page);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(reconnectProvider, (_, _) {
      if (_error != null) _load();
    });
    ref.listen(bookmarksRevisionProvider, (_, _) => _load());
    final List<Bookmark>? bookmarks = _bookmarks;

    if (bookmarks == null) {
      if (_error == null) {
        return Center(
          child: SizedBox.square(
            dimension: 32,
            child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.text),
          ),
        );
      }
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Text(
              describeError(_error!),
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary),
            ),
            TvButton(label: t('Retry'), icon: LucideIcons.refreshCw, autofocus: true, onPressed: _load),
          ],
        ),
      );
    }

    if (bookmarks.isEmpty) {
      return Center(
        child: InfoBlock(
          title: t('No bookmarks group'),
          subtitle: t('Go to site and create bookmarks group'),
        ),
      );
    }

    return FilmPager(
      key: ValueKey(_version),
      menu: [for (final b in bookmarks) MenuItem(id: b.id, title: b.title, path: '')],
      fetch: (menu, page, _) => _fetch(menu, page),
      emptyTitle: t('No items'),
      emptySubtitle: t('Add films to this category from the film page'),
    );
  }
}
