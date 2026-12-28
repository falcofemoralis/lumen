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
import '../tv/tv_focus_region.dart';
import '../tv/tv_scroll.dart';
import '../widgets/film_card_tile.dart';
import '../widgets/film_pager.dart' show isFilmHidden;
import '../widgets/image_viewer.dart';
import '../widgets/phone_film_card.dart';
import '../widgets/poster_image.dart';
import '../widgets/skeleton.dart';
import '../widgets/status_bar_shade.dart';
import '../widgets/tv_button.dart';
import 'film_screen.dart';

/// Photo proportions on the site.
const double _photoAspect = 12 / 19;

/// The heading of a role; as high as its placeholder ([_roleHeight]).
const TextStyle _roleStyle = TextStyle(fontSize: 20, height: 1.4, fontWeight: FontWeight.w700);

double _roleHeight(BuildContext context) => MediaQuery.textScalerOf(context).scale(20) * 1.4;

/// How the films are laid out, the same while they load.
typedef _FilmsGrid = ({
  double padding,
  int columns,
  double cardWidth,
  SliverGridDelegateWithFixedCrossAxisCount delegate,
});

/// A person's page (port of the RN ActorScreen): photo and details on top, then
/// the films of each of their roles (actor, director...) as grids.
class ActorScreen extends ConsumerStatefulWidget {
  const ActorScreen({super.key, required this.link});

  final String link;

  @override
  ConsumerState<ActorScreen> createState() => _ActorScreenState();
}

class _ActorScreenState extends ConsumerState<ActorScreen> {
  final ScrollController _scroll = ScrollController();
  Actor? _actor;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final Actor actor = await ref.read(apiProvider).getActorDetails(widget.link);
      if (mounted) setState(() => _actor = actor);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  void _openFilm(FilmCard card) {
    Navigator.of(context).push(tvRoute<void>(FilmScreen(card: card), safeArea: false));
  }

  /// The first row sits right under the details: focusing it shows the page top rather
  /// than pulling the row up to the focus position.
  void _showTop() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(0, duration: kTvScrollDuration, curve: kTvScrollCurve);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(reconnectProvider, (_, _) {
      if (_error != null) _load();
    });
    final bool isTV = ref.watch(isTvProvider);
    final Actor? actor = _actor;
    final Object? error = _error;
    return Scaffold(
      body: StatusBarShade(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final double photoWidth =
                (constraints.maxWidth * (isTV ? 0.15 : 0.3)).clamp(100, 180);
            if (actor != null) return _buildActor(actor, constraints.maxWidth, photoWidth, isTV);
            if (error != null) {
              return TvFocusRegion(
                debugLabel: 'actor-error',
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 16,
                    children: [
                      Text(
                        describeError(error),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 16, color: AppColors.textSecondary),
                      ),
                      TvButton(
                        label: t('Retry'),
                        icon: LucideIcons.refreshCw,
                        autofocus: true,
                        onPressed: _load,
                      ),
                    ],
                  ),
                ),
              );
            }
            return _ActorSkeleton(
              photoWidth: photoWidth,
              grid: _gridFor(constraints.maxWidth, isTV),
              isTV: isTV,
            );
          },
        ),
      ),
    );
  }

  _FilmsGrid _gridFor(double maxWidth, bool isTV) {
    final int columns = isTV
        ? ref.watch(configProvider.select((c) => c.numberOfColumnsTV)).clamp(3, 10)
        : phoneGridColumns(
            context,
            columns:
                ref.watch(configProvider.select((c) => c.numberOfColumnsMobile)).clamp(1, 10),
            width: maxWidth,
          );
    final double hPadding = isTV ? 24 : 16;
    final double crossSpacing = isTV ? 16 : 8;
    // On a TV with room above and below a focused card for its zoom.
    final double mainSpacing = isTV ? 28 : 8;
    final double cardWidth =
        (maxWidth - hPadding * 2 - crossSpacing * (columns - 1)) / columns;
    return (
      padding: hPadding,
      columns: columns,
      cardWidth: cardWidth,
      delegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisSpacing: mainSpacing,
        crossAxisSpacing: crossSpacing,
        mainAxisExtent:
            isTV ? filmCardHeight(cardWidth) : phoneFilmCardHeight(context, cardWidth),
      ),
    );
  }

  Widget _buildActor(Actor actor, double maxWidth, double photoWidth, bool isTV) {
    final _FilmsGrid grid = _gridFor(maxWidth, isTV);
    final double hPadding = grid.padding;
    final double cardWidth = grid.cardWidth;
    final Set<String> hidden = ref.watch(configProvider).hiddenCountries;
    final List<ActorRole> roles = actor.roles.where((r) => r.films.isNotEmpty).toList();
    return TvFocusRegion(
      debugLabel: 'actor',
      child: CustomScrollView(
        controller: _scroll,
        scrollCacheExtent: ScrollCacheExtent.pixels(
          (grid.delegate.mainAxisExtent! + grid.delegate.mainAxisSpacing) * 2,
        ),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              hPadding,
              16 + MediaQuery.paddingOf(context).top,
              hPadding,
              8,
            ),
            sliver: SliverToBoxAdapter(child: _ActorHeader(actor: actor, photoWidth: photoWidth, isTV: isTV)),
          ),
          for (int r = 0; r < roles.length; r++) ...[
            SliverPadding(
              padding: EdgeInsets.fromLTRB(hPadding, 20, hPadding, 4),
              sliver: SliverToBoxAdapter(
                child: Text(
                  roles[r].role,
                  style: _roleStyle,
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: hPadding, vertical: 8),
              sliver: SliverGrid.builder(
                gridDelegate: grid.delegate,
                itemCount: roles[r].films.length,
                itemBuilder: (context, index) {
                  final FilmCard card = roles[r].films[index];
                  if (!isTV) {
                    return PhoneFilmCard(
                      card: card,
                      width: cardWidth,
                      hidden: isFilmHidden(card, hidden),
                      onSelect: () => _openFilm(card),
                    );
                  }
                  final bool firstRow = r == 0 && index < grid.columns;
                  return FilmCardTile(
                    card: card,
                    width: cardWidth,
                    hidden: isFilmHidden(card, hidden),
                    autofocus: r == 0 && index == 0,
                    // Not both: the page would jump to the card and back when it opens.
                    scrollOnFocus: !firstRow,
                    onFocus: firstRow ? _showTop : null,
                    onSelect: () => _openFilm(card),
                  );
                },
              ),
            ),
          ],
          if (roles.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(48),
                child: Center(
                  child: Text(
                    t('There are no films here yet'),
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ),
              ),
            ),
          SliverToBoxAdapter(child: SizedBox(height: isTV ? 200 : 24)),
        ],
      ),
    );
  }
}

class _ActorHeader extends StatelessWidget {
  const _ActorHeader({required this.actor, required this.photoWidth, required this.isTV});

  final Actor actor;
  final bool isTV;
  final double photoWidth;

  @override
  Widget build(BuildContext context) {
    final List<String> details = [?actor.dob, ?actor.birthPlace, ?actor.height]
        .where((d) => d.trim().isNotEmpty)
        .toList();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: isTV ? 24 : 16,
      children: [
        GestureDetector(
          onTap: isTV ? null : () => showImageViewer(context, actor.photo),
          child: PosterImage(
            url: actor.photo,
            width: photoWidth,
            height: photoWidth / _photoAspect,
            borderRadius: const BorderRadius.all(Radius.circular(16)),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                actor.name,
                style: TextStyle(fontSize: isTV ? 28 : 24, fontWeight: FontWeight.w700),
              ),
              if (actor.originalName.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    actor.originalName,
                    style: TextStyle(
                      fontSize: isTV ? 15 : 16,
                      color: AppColors.textSecondary.withValues(alpha: 0.6),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              for (final String detail in details)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(detail, style: const TextStyle(fontSize: 14)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// RN ActorScreen thumbnail: the photo, five detail lines and the first films as placeholder
/// boxes, where the real ones will be.
class _ActorSkeleton extends StatelessWidget {
  const _ActorSkeleton({required this.photoWidth, required this.grid, required this.isTV});

  final double photoWidth;
  final _FilmsGrid grid;
  final bool isTV;

  @override
  Widget build(BuildContext context) {
    return Skeleton(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          grid.padding,
          16 + MediaQuery.paddingOf(context).top,
          grid.padding,
          0,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: isTV ? 24 : 16,
              children: [
                SkeletonBox(width: photoWidth, height: photoWidth / _photoAspect, radius: 16),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    for (int i = 0; i < 5; i++) SkeletonBox(width: i == 0 ? 180 : 140, height: 24),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 28),
            SkeletonBox(width: 180, height: _roleHeight(context)),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              primary: false,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              gridDelegate: grid.delegate,
              itemCount: grid.columns * (isTV ? 2 : 4),
              itemBuilder: (context, index) => PhoneFilmCardSkeleton(width: grid.cardWidth),
            ),
          ],
        ),
      ),
    );
  }
}
