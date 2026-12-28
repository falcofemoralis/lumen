import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../app/routes.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/messages.dart';
import '../core/network.dart';
import '../theme.dart';
import '../tv/tv_back_to_top.dart';
import '../tv/tv_focusable.dart';
import '../widgets/film_card_tile.dart' show kFocusAnimation;
import '../widgets/poster_image.dart';
import '../widgets/skeleton.dart';
import '../widgets/status_bar_shade.dart';
import '../widgets/tv_button.dart';
import 'category_screen.dart';

/// Image size of a collection on the site.
const double _imageAspect = 208 / 120;

/// The site's collections (port of the RN CollectionScreen, opened from Search):
/// a grid of their images, each opening its films as a category.
class CollectionScreen extends ConsumerStatefulWidget {
  const CollectionScreen({super.key});

  @override
  ConsumerState<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends ConsumerState<CollectionScreen> {
  final List<ContentCollection> _items = [];
  int _page = 0;
  int _totalPages = 1;
  bool _loading = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || (_page > 0 && _page >= _totalPages)) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final Paginated<ContentCollection> page =
          await ref.read(apiProvider).getCollections(_page + 1);
      if (!mounted) return;
      setState(() {
        _items.addAll(page.items);
        _page++;
        _totalPages = page.totalPages;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  void _open(ContentCollection collection) {
    Navigator.of(context)
        .push(tvRoute<void>(CategoryScreen(link: collection.url), safeArea: false));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(reconnectProvider, (_, _) {
      if (_error != null) _loadMore();
    });
    final bool isTV = ref.watch(isTvProvider);
    final Size screen = MediaQuery.sizeOf(context);
    final int columns = isTV ? 3 : (screen.width > screen.height ? 4 : 2);
    final double padding = isTV ? 24 : 16;
    final double top = MediaQuery.paddingOf(context).top;
    final double gap = isTV ? 16 : 6;
    return Scaffold(
      body: StatusBarShade(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final double width =
                (constraints.maxWidth - padding * 2 - gap * (columns - 1)) / columns;
            final double height = width / _imageAspect;
            final SliverGridDelegate grid = SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: gap,
              crossAxisSpacing: gap,
              mainAxisExtent: height,
            );
            final bool skeleton = _items.isEmpty && _error == null;
            return TvBackToTop(
              enabled: isTV,
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(padding, padding + top, padding, 0),
                    sliver: skeleton
                        ? SliverSkeleton(
                            sliver: SliverGrid.builder(
                              gridDelegate: grid,
                              itemCount: columns * 3,
                              itemBuilder: (context, index) => SkeletonBox(radius: 12),
                            ),
                          )
                        : SliverGrid.builder(
                            gridDelegate: grid,
                            itemCount: _items.length,
                            itemBuilder: (context, index) {
                              // Nothing gets focus on a phone: tiles near the end being built
                              // is what asks for more.
                              if (!isTV && _error == null && index >= _items.length - columns * 2) {
                                WidgetsBinding.instance.addPostFrameCallback((_) {
                                  if (mounted && _error == null) _loadMore();
                                });
                              }
                              return _CollectionTile(
                              collection: _items[index],
                              width: width,
                              height: height,
                              autofocus: index == 0,
                              onFocus: () {
                                if (index >= _items.length - columns * 2) _loadMore();
                              },
                              onSelect: () => _open(_items[index]),
                            );
                            },
                          ),
                  ),
                  SliverToBoxAdapter(child: _buildFooter(isTV ? 160 : 24)),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildFooter(double bottom) {
    final Object? error = _error;
    final Widget content;
    if (error != null) {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          Text(
            describeError(error),
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary),
          ),
          TvButton(
            label: t('Retry'),
            icon: LucideIcons.refreshCw,
            autofocus: _items.isEmpty,
            onPressed: _loadMore,
          ),
        ],
      );
    } else if (_loading && _items.isNotEmpty) {
      content = SizedBox.square(
        dimension: 28,
        child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.text),
      );
    } else {
      content = const SizedBox.shrink();
    }
    return Padding(
      padding: EdgeInsets.only(top: 24, bottom: bottom),
      child: Center(child: content),
    );
  }
}

/// The collection's image with its film count in the top corner and its title along the
/// bottom; a light border when focused.
class _CollectionTile extends StatelessWidget {
  const _CollectionTile({
    required this.collection,
    required this.width,
    required this.height,
    required this.autofocus,
    required this.onFocus,
    required this.onSelect,
  });

  final ContentCollection collection;
  final double width;
  final double height;
  final bool autofocus;
  final VoidCallback onFocus;
  final VoidCallback onSelect;

  static const Color _label = Color(0xCC000000);

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      autofocus: autofocus,
      onFocus: onFocus,
      onSelect: onSelect,
      ripple: const BorderRadius.all(Radius.circular(12)),
      builder: (context, focused) => AnimatedContainer(
        duration: kFocusAnimation,
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.all(Radius.circular(12)),
          border: Border.all(
            color: focused ? AppColors.focused : const Color(0x00000000),
            width: 3,
          ),
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.all(Radius.circular(9)),
          child: Stack(
            fit: StackFit.expand,
            children: [
              PosterImage(url: collection.image, width: width, height: height),
              Positioned(
                top: 0,
                right: 0,
                child: ColoredBox(
                  color: _label,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    child: Text(
                      '${collection.amount}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textOnContrast),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: ColoredBox(
                  color: _label,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Text(
                      collection.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, color: AppColors.textOnContrast),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
