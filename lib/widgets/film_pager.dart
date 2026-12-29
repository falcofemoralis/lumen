import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../app/routes.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/messages.dart';
import '../core/network.dart';
import '../screens/film_screen.dart';
import '../theme.dart';
import '../tv/tv_back_to_top.dart';
import '../tv/tv_focus_region.dart';
import '../tv/tv_focusable.dart';
import 'film_card_tile.dart';
import 'phone_film_pager.dart';
import 'skeleton.dart';
import 'tv_button.dart';
import 'tv_picker.dart';

const double _hPadding = 24;
const double _crossSpacing = 16;

/// Leaves room above and below a focused card for its zoom ([kCardFocusScale]).
const double _mainSpacing = 28;

typedef FilmPagerFetch = Future<FilmList> Function(MenuItem menu, int page, String? sort);

/// Cards from countries the user chose to hide (the subtitle lists the countries).
bool isFilmHidden(FilmCard card, Set<String> hidden) =>
    card.subtitle.split(',').map((p) => p.trim().toLowerCase()).any(hidden.contains);

/// Menu tabs with an endless poster grid for each (RN FilmPager): Home, categories,
/// bookmarks, search. A phone gets the [PhoneFilmPager].
///
/// On a TV, resting on a tab switches to it; OK does so at once, and opens the sorting of the
/// active tab (when there is any). The tabs are an ordinary sliver, so they scroll away with the grid and come
/// back when focus moves up to them. A single hidden menu item means no tabs at all.
class FilmPager extends ConsumerWidget {
  const FilmPager({
    super.key,
    required this.menu,
    required this.fetch,
    this.sorting,
    this.initialIndex = 0,
    this.header,
    this.menuTrailing,
    this.onMenuChanged,
    this.enabled = true,
    this.resetKey,
    this.emptyTitle,
    this.emptySubtitle,
    this.focusOnLoad = false,
  });

  final List<MenuItem> menu;
  final FilmPagerFetch fetch;
  final List<SortingOption>? sorting;
  final int initialIndex;

  /// Shown above the grid in place of the menu tabs, scrolling away with it (Search).
  final Widget? header;

  /// Shown after the last menu tab (managing local bookmarks).
  final Widget? menuTrailing;

  /// Another tab was opened.
  final ValueChanged<MenuItem>? onMenuChanged;

  /// False: no grid and nothing loaded (Search without a query).
  final bool enabled;

  /// The list starts over whenever this changes (a new search query).
  final Object? resetKey;

  final String? emptyTitle;
  final String? emptySubtitle;

  /// Moves focus to the first film once a (re)loaded list arrives, wherever it was.
  final bool focusOnLoad;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(isTvProvider) ? _TvFilmPager(pager: this) : PhoneFilmPager(pager: this);
}

/// How long focus rests on a tab before its films are loaded (RN TopMenu).
const Duration _tabDelay = Duration(milliseconds: 650);

/// What was loaded for a tab, shown again when coming back to it.
typedef _TabFilms = ({List<FilmCard> films, int page, int totalPages});

class _TvFilmPager extends ConsumerStatefulWidget {
  const _TvFilmPager({required this.pager});

  final FilmPager pager;

  @override
  ConsumerState<_TvFilmPager> createState() => _TvFilmPagerState();
}

class _TvFilmPagerState extends ConsumerState<_TvFilmPager> {
  FilmPager get _pager => widget.pager;

  final ScrollController _scroll = ScrollController();
  final List<FilmCard> _items = [];

  late final List<MenuItem> _menu = _pager.menu;
  late final bool _hasTabs = _menu.any((m) => !m.isHidden);
  final FocusNode _firstCardNode = FocusNode(debugLabel: 'pager-first-card');
  late final List<FocusNode> _tabNodes = [
    for (final item in _menu) FocusNode(debugLabel: 'tab:${item.id}'),
  ];

  /// Sorting picked per menu item (menu id -> option value).
  final Map<String, String> _selectedSorting = {};

  late int _menuIndex = _pager.initialIndex.clamp(0, _menu.length - 1);

  /// The highlighted tab: ahead of [_menuIndex], whose films are shown, until [_tabTimer]
  /// ends.
  late int _tabIndex = _menuIndex;
  Timer? _tabTimer;
  bool get _tabPending => _tabIndex != _menuIndex;

  /// Down was pressed on a tab whose films are not there yet: focus follows once they are.
  bool _enterOnLoad = false;

  final Map<String, _TabFilms> _loadedTabs = {};

  int _page = 0;
  int _totalPages = 1;
  bool _loading = false;
  Object? _error;

  /// Bumped on every list reset so responses for the previous one are dropped.
  int _generation = 0;

  bool get _hasMore => _page < _totalPages;

  List<SortingOption> get _sorting => _pager.sorting ?? const [];

  @override
  void initState() {
    super.initState();
    if (_pager.enabled) _loadMore();
  }

  @override
  void didUpdateWidget(_TvFilmPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_pager.resetKey != oldWidget.pager.resetKey || _pager.enabled != oldWidget.pager.enabled) {
      _loadedTabs.clear();
      // Mid-build: clear now (build follows anyway), scroll and load after the frame.
      _clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_scroll.hasClients) _scroll.jumpTo(0);
        if (_pager.enabled) _loadMore();
      });
    }
  }

  @override
  void dispose() {
    _tabTimer?.cancel();
    _scroll.dispose();
    _firstCardNode.dispose();
    for (final node in _tabNodes) {
      node.dispose();
    }
    super.dispose();
  }

  Future<void> _loadMore() async {
    if (_loading || (_page > 0 && !_hasMore)) return;
    final int generation = _generation;
    final MenuItem menu = _menu[_menuIndex];
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final FilmList list = await _pager.fetch(menu, _page + 1, _selectedSorting[menu.id]);
      if (!mounted || generation != _generation) return;
      final Set<String> hidden = ref.read(configProvider).hiddenCountries;
      setState(() {
        _items.addAll(hidden.isEmpty ? list.films : list.films.where((f) => !isFilmHidden(f, hidden)));
        _page++;
        _totalPages = list.totalPages;
        _loading = false;
      });
      if (_page == 1 && _items.isNotEmpty) {
        // Unless focus has moved on from the tab meanwhile.
        final bool enter = _enterOnLoad && _tabNodes[_menuIndex].hasFocus;
        if (_pager.focusOnLoad || enter) _focusFirstCard();
      }
      _enterOnLoad = false;
      // An empty grid takes no focus: start on the tabs instead.
      if (_items.isEmpty && _hasTabs) _focusSelectedTabIfIdle();
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  void _focusFirstCard() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _firstCardNode.requestFocus();
    });
  }

  void _focusSelectedTabIfIdle() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || FocusManager.instance.primaryFocus is! FocusScopeNode?) return;
      _tabNodes[_menuIndex].requestFocus();
    });
  }

  void _clear() {
    _items.clear();
    _page = 0;
    _totalPages = 1;
    _loading = false;
    _error = null;
    _generation++;
  }

  void _reset() {
    setState(_clear);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (_pager.enabled) _loadMore();
  }

  void _onTabFocused(int index) {
    // Focus coming back from the grid touches the nearest tab on its way to the active one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || index == _tabIndex || !_tabNodes[index].hasFocus) return;
      setState(() => _tabIndex = index);
      _tabTimer?.cancel();
      _tabTimer = Timer(_tabDelay, _openTab);
    });
  }

  /// Shows the films of the highlighted tab.
  void _openTab() {
    _tabTimer?.cancel();
    if (!_tabPending) return;
    if (_page > 0) {
      _loadedTabs[_menu[_menuIndex].id] = (
        films: [..._items],
        page: _page,
        totalPages: _totalPages,
      );
    }
    _menuIndex = _tabIndex;
    _enterOnLoad = false;
    final MenuItem menu = _menu[_menuIndex];
    _pager.onMenuChanged?.call(menu);
    final _TabFilms? loaded = _loadedTabs.remove(menu.id);
    if (loaded == null) {
      _reset();
      return;
    }
    setState(() {
      _clear();
      _items.addAll(loaded.films);
      _page = loaded.page;
      _totalPages = loaded.totalPages;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// Down on a tab that is not open yet: its films, not the ones still shown.
  bool _onTabsEdge(TraversalDirection direction) {
    if (direction != TraversalDirection.down || !_tabPending) return false;
    _openTab();
    if (_items.isNotEmpty) {
      _focusFirstCard();
    } else {
      _enterOnLoad = true;
    }
    return true;
  }

  Future<void> _onTab(int index) async {
    if (index != _menuIndex) {
      _tabIndex = index;
      _openTab();
      return;
    }
    if (_sorting.isEmpty) return;
    final MenuItem menu = _menu[index];
    final String current = _selectedSorting[menu.id] ?? _sorting.first.value;
    final String? sort = await showTvPicker<String>(
      context,
      title: menu.title,
      options: [for (final o in _sorting) TvPickerOption(o.label, o.value)],
      selected: current,
    );
    if (sort == null || !mounted || sort == current) return;
    _selectedSorting[menu.id] = sort;
    _reset();
  }

  void _onCardFocused(int index, int columns) {
    // Start loading the next page three rows before the end.
    if (index >= _items.length - columns * 3) _loadMore();
  }

  void _openFilm(FilmCard card) {
    Navigator.of(context).push(tvRoute<void>(FilmScreen(card: card), safeArea: false));
  }

  String? _sortingLabel(MenuItem menu) {
    if (_sorting.isEmpty) return null;
    final String value = _selectedSorting[menu.id] ?? _sorting.first.value;
    return _sorting.firstWhere((o) => o.value == value, orElse: () => _sorting.first).label;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(reconnectProvider, (_, _) {
      if (_error != null) _loadMore();
    });
    final int columns = ref.watch(configProvider.select((c) => c.numberOfColumnsTV)).clamp(3, 10);
    final bool showSkeleton =
        _pager.enabled && _items.isEmpty && _error == null && (_loading || _page == 0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final double available = constraints.maxWidth - _hPadding * 2;
        final double cardWidth = (available - _crossSpacing * (columns - 1)) / columns;
        final double cardHeight = filmCardHeight(cardWidth);
        final SliverGridDelegate grid = SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: _mainSpacing,
          crossAxisSpacing: _crossSpacing,
          mainAxisExtent: cardHeight,
        );

        return TvBackToTop(
          first: _firstCardNode,
          // Not to the films of a tab that is being left.
          enabled: !_tabPending,
          child: CustomScrollView(
            controller: _scroll,
            // Keep two rows built below the viewport so D-pad Down always finds a target.
            scrollCacheExtent: ScrollCacheExtent.pixels((cardHeight + _mainSpacing) * 2),
            slivers: [
              if (_pager.header != null)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(_hPadding, 12, _hPadding, 12),
                  sliver: SliverToBoxAdapter(child: _pager.header),
                )
              else if (_hasTabs)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(_hPadding, 12, _hPadding, 12),
                  sliver: SliverToBoxAdapter(
                    child: _MenuTabs(
                      menu: _menu,
                      selected: _tabIndex,
                      pending: _tabPending,
                      nodes: _tabNodes,
                      sortingLabel: _sortingLabel(_menu[_tabIndex]),
                      trailing: _pager.menuTrailing,
                      onFocus: _onTabFocused,
                      onEdge: _onTabsEdge,
                      onSelect: _onTab,
                    ),
                  ),
                )
              else
                const SliverToBoxAdapter(child: SizedBox(height: 20)),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: _hPadding, vertical: 8),
                sliver: !_pager.enabled
                    ? const SliverToBoxAdapter(child: SizedBox.shrink())
                    : showSkeleton
                    ? SliverSkeleton(
                        sliver: SliverGrid.builder(
                          gridDelegate: grid,
                          itemCount: columns * 2,
                          itemBuilder: (context, index) => const _CardSkeleton(),
                        ),
                      )
                    : SliverGrid.builder(
                        gridDelegate: grid,
                        itemCount: _items.length,
                        itemBuilder: (context, index) {
                          final FilmCard card = _items[index];
                          return FilmCardTile(
                            key: ValueKey('${card.id}:$index'),
                            focusNode: index == 0 ? _firstCardNode : null,
                            card: card,
                            width: cardWidth,
                            // First card gets focus on start, but only if nothing real is
                            // focused yet (the user may already be in the drawer when the
                            // first page lands).
                            autofocus:
                                index == 0 && FocusManager.instance.primaryFocus is FocusScopeNode?,
                            onFocus: () => _onCardFocused(index, columns),
                            onSelect: () => _openFilm(card),
                          );
                        },
                      ),
              ),
              if (_pager.enabled && !showSkeleton) SliverToBoxAdapter(child: _buildFooter()),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFooter() {
    final Widget content;
    if (_error != null) {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          Text(
            describeError(_error!),
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary),
          ),
          TvButton(
            label: t('Retry'),
            icon: LucideIcons.refreshCw,
            // Nothing else to focus on an empty page.
            autofocus: _items.isEmpty,
            onPressed: _loadMore,
          ),
        ],
      );
    } else if (_loading) {
      content = SizedBox.square(
        dimension: 28,
        child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.text),
      );
    } else if (_items.isEmpty) {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Text(_pager.emptyTitle ?? t('No results found'), style: const TextStyle(fontSize: 18)),
          Text(
            _pager.emptySubtitle ?? t('There are no films here yet'),
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ],
      );
    } else {
      content = const SizedBox.shrink();
    }
    // Extra space at the end so the last row can still scroll up to the focus position.
    return Padding(
      padding: EdgeInsets.only(top: 24, bottom: _items.isEmpty ? 24 : 240),
      child: Center(child: content),
    );
  }
}

/// RN FilmCard.thumbnail: poster, a title line and a short subtitle line.
class _CardSkeleton extends StatelessWidget {
  const _CardSkeleton();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          SkeletonBox(width: constraints.maxWidth, height: constraints.maxWidth / kPosterAspect),
          SkeletonBox(width: constraints.maxWidth, height: 16),
          const SkeletonBox(width: 40, height: 10),
        ],
      ),
    );
  }
}

class _MenuTabs extends StatelessWidget {
  const _MenuTabs({
    required this.menu,
    required this.selected,
    required this.nodes,
    required this.sortingLabel,
    required this.trailing,
    required this.pending,
    required this.onFocus,
    required this.onEdge,
    required this.onSelect,
  });

  final List<MenuItem> menu;
  final int selected;

  /// The films of the selected tab are not shown yet.
  final bool pending;
  final ValueChanged<int> onFocus;
  final bool Function(TraversalDirection direction) onEdge;
  final List<FocusNode> nodes;
  final String? sortingLabel;
  final Widget? trailing;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return TvFocusRegion(
      debugLabel: 'pager-tabs',
      // Down leaves to the grid; coming back up always lands on the selected tab.
      escape: {if (!pending) TraversalDirection.down},
      onEdge: onEdge,
      entryFocus: () => nodes[selected],
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Row(
          spacing: 8,
          children: [
            for (int i = 0; i < menu.length; i++)
              if (!menu[i].isHidden)
                _MenuTab(
                  title: menu[i].title,
                  subtitle: i == selected ? sortingLabel : null,
                  focusNode: nodes[i],
                  selected: i == selected,
                  onFocus: () => onFocus(i),
                  onSelect: () => onSelect(i),
                ),
            if (trailing != null) Padding(padding: const EdgeInsets.only(left: 8), child: trailing),
          ],
        ),
      ),
    );
  }
}

/// A tab of the TV pager: plain text; the active one is a dark blue pill with its
/// sorting below the title; the focused one is light.
class _MenuTab extends StatelessWidget {
  const _MenuTab({
    required this.title,
    required this.subtitle,
    required this.focusNode,
    required this.selected,
    required this.onFocus,
    required this.onSelect,
  });

  final String title;
  final String? subtitle;
  final FocusNode focusNode;
  final bool selected;
  final VoidCallback onFocus;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      focusNode: focusNode,
      onFocus: onFocus,
      onSelect: onSelect,
      builder: (context, focused) {
        final Color background = focused
            ? AppColors.focused
            : selected
                ? AppColors.tertiary
                : const Color(0x00000000);
        final Color foreground = focused
            ? AppColors.textFocused
            : selected
                ? AppColors.textOnTertiary
                : AppColors.text;
        return AnimatedContainer(
          duration: kFocusAnimation,
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          decoration: BoxDecoration(
            color: background,
            borderRadius: const BorderRadius.all(Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(title, style: TextStyle(fontSize: 14, color: foreground)),
              if (subtitle != null)
                Text(subtitle!, style: TextStyle(fontSize: 11, color: foreground)),
            ],
          ),
        );
      },
    );
  }
}
