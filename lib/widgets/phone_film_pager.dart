import 'dart:math';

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
import 'film_pager.dart';
import 'login_form.dart' show InfoBlock;
import 'phone_film_card.dart';
import 'skeleton.dart';
import 'status_bar_shade.dart';
import 'tv_button.dart';
import 'tv_picker.dart';

const double _padding = 16;
const double _spacing = 8;

/// [FilmPager] on a phone (RN FilmPager): a page of films per menu item to swipe between,
/// with the tabs below them, in reach of the thumb, or above, as set. Pages load when they
/// are first opened.
class PhoneFilmPager extends ConsumerStatefulWidget {
  const PhoneFilmPager({super.key, required this.pager});

  final FilmPager pager;

  @override
  ConsumerState<PhoneFilmPager> createState() => _PhoneFilmPagerState();
}

class _PhoneFilmPagerState extends ConsumerState<PhoneFilmPager> {
  late final bool _hasTabs = widget.pager.menu.any((m) => !m.isHidden);
  late final List<MenuItem> _menu = _hasTabs
      ? [for (final MenuItem m in widget.pager.menu) if (!m.isHidden) m]
      : widget.pager.menu;
  late final List<GlobalKey> _tabKeys = [for (final _ in _menu) GlobalKey()];

  /// Sorting picked per menu item (menu id -> option value).
  final Map<String, String> _selectedSorting = {};

  late int _index = _initialIndex();
  late final PageController _pages = PageController(initialPage: _index);

  /// Where the asked-for menu item is among the ones shown.
  int _initialIndex() {
    final List<MenuItem> all = widget.pager.menu;
    if (all.isEmpty) return 0;
    final MenuItem wanted = all[widget.pager.initialIndex.clamp(0, all.length - 1)];
    return max(0, _menu.indexOf(wanted));
  }

  List<SortingOption> get _sorting => widget.pager.sorting ?? const [];

  @override
  void initState() {
    super.initState();
    if (_index > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealTab(animate: false));
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _revealTab({bool animate = true}) {
    final BuildContext? tab = _tabKeys[_index].currentContext;
    if (tab == null) return;
    Scrollable.ensureVisible(
      tab,
      alignment: 0.5,
      duration: animate ? const Duration(milliseconds: 200) : Duration.zero,
    );
  }

  void _onPageChanged(int index) {
    setState(() => _index = index);
    widget.pager.onMenuChanged?.call(_menu[index]);
    _revealTab();
  }

  Future<void> _onTab(int index) async {
    if (index != _index) {
      // Sliding past pages in between would load them all.
      if ((index - _index).abs() > 1) {
        _pages.jumpToPage(index);
      } else {
        _pages.animateToPage(
          index,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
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
    setState(() => _selectedSorting[menu.id] = sort);
  }

  String? _sortingLabel(MenuItem menu) {
    if (_sorting.isEmpty) return null;
    final String value = _selectedSorting[menu.id] ?? _sorting.first.value;
    return _sorting.firstWhere((o) => o.value == value, orElse: () => _sorting.first).label;
  }

  @override
  Widget build(BuildContext context) {
    final FilmPager pager = widget.pager;
    final bool tabsOnTop = _hasTabs &&
        ref.watch(configProvider.select((c) => c.string('tabPosition') == 'top'));
    return StatusBarShade(
      child: Column(
        children: [
          if (pager.header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(_padding, 4, _padding, 0),
              child: SafeArea(bottom: false, child: pager.header!),
            ),
          if (tabsOnTop)
            SafeArea(
              key: const ValueKey('tabs'),
              top: pager.header == null,
              bottom: false,
              child: _tabs(),
            ),
          // The same whatever is above: the pages keep their films when the tabs move.
          Expanded(
            key: const ValueKey('pages'),
            child: MediaQuery.removePadding(
              context: context,
              // What is above keeps clear of the status bar, so the films need not.
              removeTop: pager.header != null || tabsOnTop,
              child: !pager.enabled
                ? const SizedBox.expand()
                : PageView.builder(
                    controller: _pages,
                    itemCount: _menu.length,
                    onPageChanged: _onPageChanged,
                    itemBuilder: (context, index) {
                      final MenuItem menu = _menu[index];
                      final String? sort = _selectedSorting[menu.id];
                      return _FilmGrid(
                        // Another sorting or search starts over.
                        key: ValueKey((menu.id, sort, pager.resetKey)),
                        fetch: (page) => widget.pager.fetch(menu, page, sort),
                        emptyTitle: pager.emptyTitle,
                        emptySubtitle: pager.emptySubtitle,
                      );
                    },
                  ),
            ),
          ),
          if (_hasTabs && !tabsOnTop) KeyedSubtree(key: const ValueKey('tabs'), child: _tabs()),
        ],
      ),
    );
  }

  Widget _tabs() => SizedBox(
        width: double.infinity,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              for (int i = 0; i < _menu.length; i++)
                _Tab(
                  key: _tabKeys[i],
                  title: _menu[i].title,
                  subtitle: _sortingLabel(_menu[i]),
                  selected: i == _index,
                  onTap: () => _onTab(i),
                ),
            ],
          ),
        ),
      );
}

class _Tab extends StatelessWidget {
  const _Tab({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;

  /// The sorting, shown on the selected tab only.
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: AnimatedOpacity(
            opacity: selected ? 1 : 0.7,
            duration: const Duration(milliseconds: 150),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                    color: AppColors.text,
                  ),
                ),
                if (selected && subtitle != null)
                  Text(subtitle!, style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// An endless grid of films, pulled down to refresh.
class _FilmGrid extends ConsumerStatefulWidget {
  const _FilmGrid({super.key, required this.fetch, this.emptyTitle, this.emptySubtitle});

  final Future<FilmList> Function(int page) fetch;
  final String? emptyTitle;
  final String? emptySubtitle;

  @override
  ConsumerState<_FilmGrid> createState() => _FilmGridState();
}

class _FilmGridState extends ConsumerState<_FilmGrid> with AutomaticKeepAliveClientMixin {
  final ScrollController _scroll = ScrollController();
  List<FilmCard> _items = [];
  int _page = 0;
  int _totalPages = 1;
  bool _loading = false;
  Object? _error;

  /// Bumped on a refresh, so a page asked for before it is dropped.
  int _generation = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _loadMore();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  List<FilmCard> _visible(FilmList list) {
    final Set<String> hidden = ref.read(configProvider).hiddenCountries;
    return hidden.isEmpty
        ? list.films
        : [for (final FilmCard f in list.films) if (!isFilmHidden(f, hidden)) f];
  }

  Future<void> _loadMore() async {
    if (_loading || (_page > 0 && _page >= _totalPages)) return;
    final int generation = _generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final FilmList list = await widget.fetch(_page + 1);
      if (!mounted || generation != _generation) return;
      setState(() {
        _items = [..._items, ..._visible(list)];
        _page++;
        _totalPages = list.totalPages;
        _loading = false;
      });
      _fillScreen();
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  /// The films on screen stay until the new ones are there.
  Future<void> _refresh() async {
    final int generation = ++_generation;
    _loading = true;
    try {
      final FilmList list = await widget.fetch(1);
      if (!mounted || generation != _generation) return;
      setState(() {
        _items = _visible(list);
        _page = 1;
        _totalPages = list.totalPages;
        _error = null;
        _loading = false;
      });
      _fillScreen();
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() => _loading = false);
      Messages.error(error);
    }
  }

  /// Goes on loading while the films do not reach below the screen (a tablet, or most of
  /// a page hidden by country): there would be nothing to scroll to ask for more.
  void _fillScreen() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _onScroll(_scroll.position);
    });
  }

  void _onScroll(ScrollMetrics metrics) {
    // After an error it is up to the Retry button.
    if (_error == null && metrics.extentAfter < metrics.viewportDimension) _loadMore();
  }

  void _openFilm(FilmCard card) =>
      Navigator.of(context).push(tvRoute<void>(FilmScreen(card: card), safeArea: false));

  int _columns(double width) => phoneGridColumns(
        context,
        columns: ref.watch(configProvider.select((c) => c.numberOfColumnsMobile)).clamp(1, 10),
        width: width,
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen(reconnectProvider, (_, _) {
      if (_error != null) _loadMore();
    });
    final bool showSkeleton = _items.isEmpty && _error == null && _page == 0;
    final double top = MediaQuery.paddingOf(context).top;
    return RefreshIndicator(
      edgeOffset: top,
      onRefresh: _refresh,
      color: AppColors.text,
      backgroundColor: AppColors.backgroundLight,
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (notification) {
          _onScroll(notification.metrics);
          return false;
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            final int columns = _columns(constraints.maxWidth);
            final double cardWidth =
                (constraints.maxWidth - _padding * 2 - _spacing * (columns - 1)) / columns;
            final double cardHeight = phoneFilmCardHeight(context, cardWidth);
            final SliverGridDelegate grid = SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: _spacing,
              crossAxisSpacing: _spacing,
              mainAxisExtent: cardHeight,
            );
            return CustomScrollView(
              controller: _scroll,
              // A short list can be pulled down too.
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  // The status bar is room enough above the films.
                  padding: EdgeInsets.fromLTRB(
                    _padding,
                    top > 0 ? top : _padding,
                    _padding,
                    _padding,
                  ),
                  sliver: showSkeleton
                      ? SliverSkeleton(
                          sliver: SliverGrid.builder(
                            gridDelegate: grid,
                            itemCount: columns * (constraints.maxHeight / cardHeight).ceil(),
                            itemBuilder: (context, index) => PhoneFilmCardSkeleton(width: cardWidth),
                          ),
                        )
                      : SliverGrid.builder(
                          gridDelegate: grid,
                          itemCount: _items.length,
                          itemBuilder: (context, index) {
                            final FilmCard card = _items[index];
                            return PhoneFilmCard(
                              key: ValueKey('${card.id}:$index'),
                              card: card,
                              width: cardWidth,
                              onSelect: () => _openFilm(card),
                            );
                          },
                        ),
                ),
                if (_items.isEmpty && !showSkeleton)
                  SliverFillRemaining(hasScrollBody: false, child: Center(child: _footer()))
                else if (!showSkeleton)
                  SliverToBoxAdapter(child: Center(child: _footer())),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _footer() {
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
          TvButton(label: t('Retry'), icon: LucideIcons.refreshCw, onPressed: _loadMore),
        ],
      );
    } else if (_loading) {
      content = SizedBox.square(
        dimension: 28,
        child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.text),
      );
    } else if (_items.isEmpty) {
      content = InfoBlock(
        title: widget.emptyTitle ?? t('No results found'),
        subtitle: widget.emptySubtitle ?? t('There are no films here yet'),
      );
    } else {
      return const SizedBox.shrink();
    }
    return Padding(padding: const EdgeInsets.fromLTRB(_padding, 0, _padding, 24), child: content);
  }
}
