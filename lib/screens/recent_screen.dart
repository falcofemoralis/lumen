import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../api/rezka/rezka_api.dart';
import '../app/routes.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/local_library.dart';
import '../core/messages.dart';
import '../core/network.dart';
import '../core/session.dart';
import '../theme.dart';
import '../tv/tv_back_to_top.dart';
import '../tv/tv_focusable.dart';
import '../widgets/film_card_tile.dart' show kPosterAspect;
import '../widgets/login_form.dart';
import '../widgets/phone_poster_row.dart';
import '../widgets/skeleton.dart';
import '../widgets/tv_button.dart';
import '../widgets/tv_dialog.dart';
import '../widgets/tv_picker.dart';
import '../widgets/zoom_row.dart';
import 'film_screen.dart';

/// Rows on screen at once; a row's poster is as tall as the row.
const int _rowsOnScreen = 3;

/// The watch history, the account's or (local mode) this device's (RN RecentScreen): one row
/// per film with its last watched episode, plus buttons to remove it or mark it watched. On
/// a TV, the `recentTwoColumnsTV` setting puts two rows side by side, with the buttons
/// folded into a menu.
class RecentScreen extends ConsumerWidget {
  const RecentScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool local = ref.watch(configProvider.select((c) => c.isLocalLibrary));
    if (!ref.watch(sessionProvider) && !local) return const LoginForm(autofocus: true);
    return _RecentList(key: ValueKey(local), local: local);
  }
}

class _RecentList extends ConsumerStatefulWidget {
  const _RecentList({super.key, required this.local});

  final bool local;

  @override
  ConsumerState<_RecentList> createState() => _RecentListState();
}

class _RecentListState extends ConsumerState<_RecentList> {
  final ScrollController _scroll = ScrollController();
  final List<RecentItem> _items = [];

  /// The first button of every row (Remove, or the menu it is in), to hand focus over when a
  /// row goes away: several can be removed one after another.
  final Map<String, FocusNode> _nodes = {};

  int _page = 0;
  int _totalPages = 1;
  bool _loading = false;
  Object? _error;
  int _generation = 0;

  /// Held for dispose(), where `ref` throws.
  late final RezkaApi _api;

  @override
  void initState() {
    super.initState();
    _api = ref.read(apiProvider);
    if (widget.local) {
      _showLocal();
    } else {
      _loadMore();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    for (final FocusNode node in _nodes.values) {
      node.dispose();
    }
    // The API pages through its own copy of the list; it is fetched again next time.
    _api.unloadRecent();
    super.dispose();
  }

  FocusNode _nodeFor(RecentItem item) =>
      _nodes.putIfAbsent(item.id, () => FocusNode(debugLabel: 'recent:${item.id}'));

  /// The whole history on this device: a single page.
  void _showLocal() {
    _items
      ..clear()
      ..addAll(ref.read(localHistoryProvider).map((item) => item.toRecentItem()));
    _page = 1;
  }

  LocalHistoryNotifier get _localHistory => ref.read(localHistoryProvider.notifier);

  Future<void> _loadMore() async {
    if (_loading || (_page > 0 && _page >= _totalPages)) return;
    final int generation = _generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final Paginated<RecentItem> result = await _api.getRecent(_page + 1);
      if (!mounted || generation != _generation) return;
      setState(() {
        _items.addAll(result.items);
        _page++;
        _totalPages = result.totalPages;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  /// Fetches the list again (something was watched meanwhile). The old rows stay until
  /// the new ones arrive, so a focused row that is still there keeps its focus.
  Future<void> _reload() async {
    final int generation = ++_generation;
    setState(() => _error = null);
    try {
      final Paginated<RecentItem> result = await _api.getRecent(1, refresh: true);
      if (!mounted || generation != _generation) return;
      setState(() {
        _items
          ..clear()
          ..addAll(result.items);
        _page = 1;
        _totalPages = result.totalPages;
        _loading = false;
      });
      _dropUnusedNodes();
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  void _dropUnusedNodes() {
    final Set<String> ids = {for (final i in _items) i.id};
    final List<String> stale = [for (final id in _nodes.keys) if (!ids.contains(id)) id];
    if (stale.isEmpty) return;
    final List<FocusNode> nodes = [for (final id in stale) _nodes.remove(id)!];
    // Still attached to the rows of this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final FocusNode node in nodes) {
        node.dispose();
      }
    });
  }

  void _open(RecentItem item) {
    final FilmCard card = FilmCard(
      id: item.id,
      link: item.link,
      type: FilmType.film,
      poster: item.image,
      title: item.name,
      subtitle: '',
    );
    Navigator.of(context).push(tvRoute<void>(FilmScreen(card: card), safeArea: false));
  }

  void _remove(RecentItem item) {
    final int index = _items.indexWhere((i) => i.id == item.id);
    if (index < 0) return;
    setState(() => _items.removeAt(index));
    _dropUnusedNodes();
    // Focus moves on to the same button of the row that took its place (or the one above at
    // the end).
    if (_items.isNotEmpty && ref.read(isTvProvider)) {
      final FocusNode next = _nodeFor(_items[math.min(index, _items.length - 1)]);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) next.requestFocus();
      });
    }
    if (widget.local) {
      _localHistory.remove(item.id);
    } else {
      _api.removeRecent(item.id).catchError(Messages.error);
    }
  }

  Future<void> _toggleWatched(RecentItem item) async {
    // Marking as watched also stops the new episode notifications, so it asks first;
    // showing it again does not.
    if (!item.isWatched) {
      final bool confirmed = await showTvConfirm(
        context,
        title: t('Are you sure?'),
        message: t('Are you sure you want to hide this item?'),
      );
      if (!confirmed || !mounted) return;
    }
    if (widget.local) return _localHistory.setWatched(item.id, !item.isWatched);
    final int index = _items.indexWhere((i) => i.id == item.id);
    if (index < 0) return;
    setState(() => _items[index] = _withWatched(item, !item.isWatched));
    try {
      await _api.hideRecent(item.id);
    } catch (error) {
      Messages.error(error);
      // Put the row back the way the site still has it.
      final int current = _items.indexWhere((i) => i.id == item.id);
      if (mounted && current >= 0) setState(() => _items[current] = _withWatched(item, item.isWatched));
    }
  }

  Future<void> _openActions(RecentItem item) async {
    final String? action = await showTvPicker<String>(
      context,
      title: item.name,
      options: [
        TvPickerOption(t('Remove'), 'remove'),
        TvPickerOption(item.isWatched ? t('Show') : t('Hide'), 'hide'),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case 'remove':
        _remove(item);
      case 'hide':
        await _toggleWatched(item);
    }
  }

  static RecentItem _withWatched(RecentItem item, bool watched) => RecentItem(
        id: item.id,
        link: item.link,
        image: item.image,
        date: item.date,
        name: item.name,
        info: item.info,
        additionalInfo: item.additionalInfo,
        isWatched: watched,
      );

  @override
  Widget build(BuildContext context) {
    ref.listen(reconnectProvider, (_, _) {
      if (_error != null) _items.isEmpty ? _reload() : _loadMore();
    });
    if (widget.local) {
      ref.listen(localHistoryProvider, (_, _) {
        setState(_showLocal);
        _dropUnusedNodes();
      });
    } else {
      ref.listen(recentRevisionProvider, (_, _) => _reload());
    }
    if (!ref.watch(isTvProvider)) return _buildPhone();
    final bool twoColumns = ref.watch(configProvider.select((c) => c.flag('recentTwoColumnsTV')));
    final int columns = twoColumns ? 2 : 1;
    // Two half-width rows have less room to grow into: a smaller zoom, a wider gutter.
    final double zoom = twoColumns ? 1.06 : 1.1;
    final double gap = twoColumns ? 32 : 8;

    return LayoutBuilder(
      builder: (context, constraints) {
        // A focused row grows around its centre: the padding keeps that inside the view.
        final double bleed = (zoom - 1) / 2;
        final double padV = math.max(24, constraints.maxHeight / _rowsOnScreen * bleed);
        final double padH = math.max(24, constraints.maxWidth / columns * bleed);
        final double rowHeight = (constraints.maxHeight - padV * 2) / _rowsOnScreen - gap;
        final SliverGridDelegate grid = SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisExtent: rowHeight,
          mainAxisSpacing: gap,
          crossAxisSpacing: gap,
        );

        if (_items.isEmpty && _error == null && (_loading || _page == 0)) {
          return _RecentSkeleton(padding: EdgeInsets.symmetric(horizontal: padH, vertical: padV), grid: grid);
        }
        if (_items.isEmpty && _error == null) {
          return Center(
            child: InfoBlock(
              title: t('No recent items'),
              subtitle: t('You have not watched any films yet'),
            ),
          );
        }

        return TvBackToTop(
          child: CustomScrollView(
            controller: _scroll,
            scrollCacheExtent: ScrollCacheExtent.pixels(rowHeight * 2),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(padH, padV, padH, 0),
                sliver: SliverGrid.builder(
                  gridDelegate: grid,
                  itemCount: _items.length,
                  itemBuilder: (context, index) {
                    final RecentItem item = _items[index];
                    return _RecentRow(
                      key: ValueKey(item.id),
                      item: item,
                      actionNode: _nodeFor(item),
                      autofocus: index == 0 && FocusManager.instance.primaryFocus is FocusScopeNode?,
                      zoom: zoom,
                      compactActions: twoColumns,
                      onSelect: () => _open(item),
                      onFocus: () {
                        if (index >= _items.length - columns * 3) _loadMore();
                      },
                      onRemove: () => _remove(item),
                      onToggleWatched: () => _toggleWatched(item),
                      onActions: () => _openActions(item),
                    );
                  },
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  // Room below the last row for its zoom and for centring it.
                  padding: EdgeInsets.only(top: 24, bottom: math.max(padV, rowHeight * bleed + 24)),
                  child: Center(child: _buildFooter()),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  bool _onScroll(ScrollUpdateNotification notification) {
    final ScrollMetrics metrics = notification.metrics;
    // After an error it is up to the Retry button.
    if (_error == null && metrics.extentAfter < metrics.viewportDimension) _loadMore();
    return false;
  }

  Widget _buildPhone() {
    if (_items.isEmpty && _error == null && (_loading || _page == 0)) {
      return const PhonePage(child: PhonePosterRowsSkeleton());
    }
    return PhonePage(
      child: PhoneRefresh(
        onRefresh: widget.local ? () async => setState(_showLocal) : _reload,
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: _onScroll,
          child: CustomScrollView(
            controller: _scroll,
            // A short list can be pulled down too.
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
                sliver: SliverList.separated(
                  itemCount: _items.length,
                  separatorBuilder: (_, _) => const PhoneRowDivider(),
                  itemBuilder: (context, index) {
                    final RecentItem item = _items[index];
                    return _PhoneRecentRow(
                      key: ValueKey(item.id),
                      item: item,
                      onTap: () => _open(item),
                      onRemove: () => _remove(item),
                      onToggleWatched: () => _toggleWatched(item),
                    );
                  },
                ),
              ),
              if (_items.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: _error != null
                        ? _buildFooter()
                        : InfoBlock(
                            title: t('No recent items'),
                            subtitle: t('You have not watched any films yet'),
                          ),
                  ),
                )
              else
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Center(child: _buildFooter()),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFooter() {
    if (_error != null) {
      return Column(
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
            autofocus: _items.isEmpty,
            onPressed: _items.isEmpty ? _reload : _loadMore,
          ),
        ],
      );
    }
    if (_loading) {
      return SizedBox.square(
        dimension: 28,
        child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.text),
      );
    }
    return const SizedBox.shrink();
  }
}

/// One history entry: the film (poster and text) and its action buttons.
class _RecentRow extends StatelessWidget {
  const _RecentRow({
    super.key,
    required this.item,
    required this.actionNode,
    required this.autofocus,
    required this.zoom,
    required this.compactActions,
    required this.onSelect,
    required this.onFocus,
    required this.onRemove,
    required this.onToggleWatched,
    required this.onActions,
  });

  final RecentItem item;

  /// Of the first button.
  final FocusNode actionNode;
  final bool autofocus;
  final double zoom;
  final bool compactActions;
  final VoidCallback onSelect;
  final VoidCallback onFocus;
  final VoidCallback onRemove;
  final VoidCallback onToggleWatched;
  final VoidCallback onActions;

  @override
  Widget build(BuildContext context) {
    return ZoomRow(
      zoom: zoom,
      children: [
        Expanded(
          child: TvFocusable(
            autofocus: autofocus,
            onSelect: onSelect,
            onFocus: onFocus,
            builder: (context, focused) => _RecentItemView(item: item, focused: focused),
          ),
        ),
        if (compactActions)
          RoundIconButton(icon: LucideIcons.ellipsisVertical, focusNode: actionNode, onPressed: onActions)
        else ...[
          RoundIconButton(icon: LucideIcons.trash2, focusNode: actionNode, onPressed: onRemove),
          RoundIconButton(
            icon: item.isWatched ? LucideIcons.eyeOff : LucideIcons.eye,
            onPressed: onToggleWatched,
          ),
        ],
      ],
    );
  }
}

/// [_RecentRow] on a phone.
class _PhoneRecentRow extends StatelessWidget {
  const _PhoneRecentRow({
    super.key,
    required this.item,
    required this.onTap,
    required this.onRemove,
    required this.onToggleWatched,
  });

  final RecentItem item;
  final VoidCallback onTap;
  final VoidCallback onRemove;
  final VoidCallback onToggleWatched;

  @override
  Widget build(BuildContext context) {
    final TextStyle small = TextStyle(fontSize: 14, color: AppColors.textSecondary);
    return PhonePosterRow(
      poster: item.image,
      opacity: item.isWatched ? 0.5 : 1,
      onTap: onTap,
      actions: [
        PhoneRowButton(icon: LucideIcons.trash2, label: t('Remove'), onTap: onRemove),
        PhoneRowButton(
          icon: item.isWatched ? LucideIcons.eyeOff : LucideIcons.eye,
          label: item.isWatched ? t('Show') : t('Hide'),
          onTap: onToggleWatched,
        ),
      ],
      children: [
        Text(item.name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        if (item.date.isNotEmpty) Text(item.date, style: small),
        if (item.info case final String info when info.isNotEmpty)
          Text(info, style: const TextStyle(fontSize: 14)),
        if (item.additionalInfo case final String additional when additional.isNotEmpty)
          Text(additional, style: small),
      ],
    );
  }
}

class _RecentItemView extends StatelessWidget {
  const _RecentItemView({required this.item, required this.focused});

  final RecentItem item;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final String? info = item.info?.isNotEmpty == true ? item.info : null;
    final String? additional = item.additionalInfo?.isNotEmpty == true ? item.additionalInfo : null;
    return PosterRowView(
      poster: item.image,
      focused: focused,
      opacity: item.isWatched ? 0.5 : 0.7,
      children: [
        Text(
          item.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        Text(
          item.date,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
        if (info != null)
          Text(info, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
        if (additional != null)
          Text(
            additional,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
      ],
    );
  }
}

class _RecentSkeleton extends StatelessWidget {
  const _RecentSkeleton({required this.padding, required this.grid});

  final EdgeInsets padding;
  final SliverGridDelegate grid;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      physics: const NeverScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: padding,
          sliver: SliverSkeleton(
            sliver: SliverGrid.builder(
              gridDelegate: grid,
              itemCount: _rowsOnScreen * 2,
              itemBuilder: (context, index) => LayoutBuilder(
                builder: (context, constraints) => Row(
                  spacing: 24,
                  children: [
                    SkeletonBox(
                      width: constraints.maxHeight * kPosterAspect,
                      height: constraints.maxHeight,
                      radius: 8,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 8,
                        children: [
                          FractionallySizedBox(widthFactor: 0.6, child: const SkeletonBox(height: 30)),
                          FractionallySizedBox(widthFactor: 0.1, child: const SkeletonBox(height: 20)),
                          FractionallySizedBox(widthFactor: 0.3, child: const SkeletonBox(height: 20)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
