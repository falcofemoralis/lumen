import 'dart:math';
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/links.dart';
import '../theme.dart';
import '../widgets/film_card_tile.dart' show kPosterAspect;
import '../widgets/image_viewer.dart';
import '../widgets/film_pager.dart' show isFilmHidden;
import '../widgets/phone_film_card.dart';
import '../widgets/phone_header.dart';
import '../widgets/phone_text_scale.dart';
import '../widgets/poster_image.dart';
import '../widgets/press_ripple.dart';
import '../widgets/skeleton.dart';
import 'film_sections.dart';

const double _padding = 16;
const double _relatedWidth = 110;

/// Of the round buttons under the poster, before [phoneScaleOf].
const double _actionSize = 44;

/// The poster takes 40% of an upright phone (RN); sideways that would fill the screen.
double _posterWidth(BuildContext context) => min(MediaQuery.sizeOf(context).width * 0.4, 200);

/// What can be done on the film page.
class FilmActions {
  const FilmActions({
    required this.onWatch,
    required this.onContinue,
    required this.resuming,
    required this.onReset,
    required this.onRate,
    required this.onTrailer,
    required this.onComments,
    required this.onBookmark,
    required this.onDownload,
    required this.onShare,
    required this.onCategory,
    required this.onPerson,
    required this.onFilm,
    required this.onFranchise,
    required this.onToggleSchedule,
    required this.onShowSchedule,
  });

  final VoidCallback onWatch;

  /// Null when there is nothing to continue (or the setting is off).
  final VoidCallback? onContinue;

  /// What to continue is being fetched.
  final bool resuming;

  /// Null when there is nothing to reset (or the setting is off).
  final VoidCallback? onReset;

  /// Null when signed out: only an account can rate.
  final VoidCallback? onRate;
  final VoidCallback onTrailer;
  final VoidCallback onComments;
  final VoidCallback onBookmark;
  final VoidCallback onDownload;
  final VoidCallback onShare;

  /// Opens a list of films: a genre, a country, a collection.
  final ValueChanged<String> onCategory;
  final ValueChanged<ActorCard> onPerson;
  final ValueChanged<FilmCard> onFilm;
  final ValueChanged<FranchiseItem> onFranchise;
  final ScheduleToggle onToggleSchedule;
  final VoidCallback onShowSchedule;
}

/// The film page on a phone (port of FilmScreen.component.tsx): the title, the poster and
/// the facts over the blurred poster, a row of round buttons, the description and Watch,
/// then the same blocks as on a TV.
class PhoneFilmView extends StatefulWidget {
  const PhoneFilmView({
    super.key,
    required this.film,
    required this.backdrop,
    required this.actions,
    required this.showVotes,
    required this.showAge,
    required this.showRelated,
    required this.hiddenCountries,
  });

  final Film film;

  /// The poster blurred behind the top of the page.
  final String backdrop;
  final FilmActions actions;
  final bool showVotes;
  final bool showAge;
  final bool showRelated;
  final Set<String> hiddenCountries;

  @override
  State<PhoneFilmView> createState() => _PhoneFilmViewState();
}

class _PhoneFilmViewState extends State<PhoneFilmView> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Film get _film => widget.film;
  FilmActions get _actions => widget.actions;

  @override
  Widget build(BuildContext context) {
    final Film film = _film;
    final Color shade = AppColors.background.withValues(alpha: 0.8);
    final List<ActorCard> people = [...film.directors, ...film.actors];
    return Stack(
      children: [
        _Backdrop(url: widget.backdrop, scroll: _scroll),
        SingleChildScrollView(
          controller: _scroll,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ColoredBox(
                color: shade,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(height: MediaQuery.paddingOf(context).top),
                    PhoneHeader(
                      action: PhoneRoundButton(
                        icon: LucideIcons.forward,
                        label: t('Share'),
                        onTap: _actions.onShare,
                      ),
                    ),
                    _Padded(child: _buildTitle()),
                    if (film.genres.isNotEmpty) _buildGenres(),
                    const SizedBox(height: 16),
                    _Padded(child: _buildMain()),
                  ],
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [shade, AppColors.background],
                  ),
                ),
                child: _buildActions(),
              ),
              ColoredBox(
                color: AppColors.background,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (film.description case final String description when description.isNotEmpty)
                      _Padded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: Text(
                            description,
                            style: TextStyle(
                              fontSize: 16,
                              height: 1.45,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    _Padded(child: _buildPlay()),
                    if (people.isNotEmpty) _buildPeople(people),
                    if (film.franchise.isNotEmpty)
                      _Section(
                        title: t('Franchise'),
                        // The rows have 8 of their own.
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: _padding - 8),
                          child: FranchiseList(items: film.franchise, onOpen: _actions.onFranchise),
                        ),
                      ),
                    if (film.schedule.isNotEmpty)
                      _Section(
                        title: t('Schedule'),
                        child: _Padded(
                          child: ScheduleSection(
                            schedule: film.schedule,
                            phone: true,
                            onToggle: _actions.onToggleSchedule,
                            onShowAll: _actions.onShowSchedule,
                          ),
                        ),
                      ),
                    if (film.includedIn.isNotEmpty || film.fromCollections.isNotEmpty)
                      _Section(
                        title: t('Included in'),
                        child: _Padded(
                          child: IncludedInCards(
                            film: film,
                            onOpen: (item) => _actions.onCategory(item.link),
                          ),
                        ),
                      ),
                    if (widget.showRelated && film.related.isNotEmpty) _buildRelated(),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ],
          ),
        ),
        _StatusBarShade(scroll: _scroll),
      ],
    );
  }

  Widget _buildTitle() {
    final String original = _film.originalTitle ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _film.title,
          style: const TextStyle(fontSize: 20, height: 1.3, fontWeight: FontWeight.w700),
        ),
        if (original.isNotEmpty)
          Text(original, style: TextStyle(fontSize: 16, color: AppColors.textSecondary)),
      ],
    );
  }

  Widget _buildGenres() {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: _padding),
        child: Row(
          spacing: 8,
          children: [
            for (final CollectionItem genre in _film.genres)
              _Chip(text: genre.name, onTap: () => _actions.onCategory(genre.link)),
          ],
        ),
      ),
    );
  }

  Widget _buildMain() {
    final double width = _posterWidth(context);
    final Film film = _film;
    final String largePoster = film.largePoster ?? '';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 16,
      children: [
        GestureDetector(
          onTap: () => showImageViewer(context, largePoster.isEmpty ? film.poster : largePoster),
          child: PosterImage(
            url: film.poster,
            width: width,
            height: width / kPosterAspect,
            borderRadius: const BorderRadius.all(Radius.circular(16)),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              for (final Rating rating in [...film.ratings, ?film.mainRating]) _buildRating(rating),
              if (film.releaseDate case final String date when date.isNotEmpty)
                _Fact(label: t('Release date'), text: date),
              if (film.duration case final String duration when duration.isNotEmpty)
                _Fact(label: t('Time'), text: duration),
              if (film.directors.isNotEmpty)
                _Links(
                  label: t('Director'),
                  children: [
                    for (final ActorCard person in film.directors)
                      _Chip(text: person.name, onTap: () => _actions.onPerson(person)),
                  ],
                ),
              if (film.countries.isNotEmpty)
                _Links(
                  label: t('Country'),
                  children: [
                    for (final CollectionItem country in film.countries)
                      _Chip(text: country.name, onTap: () => _actions.onCategory(country.link)),
                  ],
                ),
              if (film.age case final String age when widget.showAge && age.isNotEmpty)
                _Fact(label: t('Age'), text: age),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRating(Rating rating) {
    final String value = formatRating(rating.rating);
    final String link = rating.link ?? '';
    final Widget fact = _Fact(
      label: rating.name,
      text: widget.showVotes && rating.votes > 0 ? '$value (${rating.votes})' : value,
      underlined: link.isNotEmpty,
    );
    return link.isEmpty
        ? fact
        : GestureDetector(onTap: () => openLinkInBrowser(link), child: fact);
  }

  Widget _buildActions() {
    final bool bookmarked = _film.bookmarks?.any((b) => b.isBookmarked ?? false) ?? false;
    final VoidCallback? onRate = _actions.onRate;
    return Padding(
      padding: const EdgeInsets.fromLTRB(_padding, 20, _padding, 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          if (onRate != null)
            _ActionButton(
              icon: LucideIcons.star,
              label: t('Rate'),
              onTap: _film.isRatingPosted ? null : onRate,
            ),
          _ActionButton(
            icon: LucideIcons.clapperboard,
            label: t('Trailer'),
            onTap: _actions.onTrailer,
          ),
          _ActionButton(
            icon: LucideIcons.messageSquareText,
            label: t('Comments'),
            onTap: _actions.onComments,
          ),
          _ActionButton(
            icon: bookmarked ? LucideIcons.bookmarkCheck : LucideIcons.bookmark,
            label: t('Bookmark'),
            onTap: _actions.onBookmark,
          ),
          _ActionButton(
            icon: LucideIcons.download,
            label: t('Download'),
            onTap: _actions.onDownload,
          ),
        ],
      ),
    );
  }

  Widget _buildPlay() {
    if (_film.isPendingRelease) {
      return _Notice(
        icon: LucideIcons.clock,
        text: t('We are waiting for the film in the good quality'),
      );
    }
    if (_film.isRestricted) {
      return _Notice(
        icon: LucideIcons.shieldOff,
        text: t('Unfortunately, this video is not available in your region'),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          _PlayButton(
            label: t('Watch Now'),
            icon: LucideIcons.play,
            onTap: _actions.onWatch,
          ),
          if (_actions.onContinue case final VoidCallback onContinue)
            _PlayButton(
              label: t('Continue Watching'),
              icon: LucideIcons.arrowRight,
              outlined: true,
              busy: _actions.resuming,
              onTap: onContinue,
            ),
          if (_actions.onReset case final VoidCallback onReset)
            _PlayButton(
              label: t('Reset timecodes'),
              icon: LucideIcons.rotateCcw,
              outlined: true,
              muted: true,
              onTap: onReset,
            ),
        ],
      ),
    );
  }

  Widget _buildPeople(List<ActorCard> people) {
    return _Section(
      title: t('Actors'),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: _padding),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            for (final ActorCard person in people)
              _Person(person: person, onTap: () => _actions.onPerson(person)),
          ],
        ),
      ),
    );
  }

  Widget _buildRelated() {
    final List<FilmCard> related = _film.related;
    return _Section(
      title: t('Related'),
      child: SizedBox(
        height: phoneFilmCardHeight(context, _relatedWidth),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: _padding),
          itemCount: related.length,
          separatorBuilder: (context, index) => const SizedBox(width: 12),
          itemBuilder: (context, index) => SizedBox(
            width: _relatedWidth,
            child: PhoneFilmCard(
              card: related[index],
              width: _relatedWidth,
              hidden: isFilmHidden(related[index], widget.hiddenCountries),
              onSelect: () => _actions.onFilm(related[index]),
            ),
          ),
        ),
      ),
    );
  }
}

/// What [PhoneFilmView.backdrop] is drawn from, for loading it ahead. Small: it is blurred.
ImageProvider backdropImage(String url) =>
    ResizeImage(CachedNetworkImageProvider(url), width: 120);

/// The blurred poster behind the top of the page, moving away slower than the page.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.url, required this.scroll});

  final String url;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return const SizedBox.shrink();
    final Size size = MediaQuery.sizeOf(context);
    // Drawn once: scrolling only moves the layer.
    final Widget image = RepaintBoundary(
      child: ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: 12, sigmaY: 12, tileMode: TileMode.clamp),
        child: Image(
          image: backdropImage(url),
          width: size.width,
          height: size.height,
          fit: BoxFit.cover,
          // Loaded ahead, it is there with the page; else it fades in.
          frameBuilder: (context, child, frame, synchronous) => synchronous
              ? child
              : AnimatedOpacity(
                  opacity: frame == null ? 0 : 1,
                  duration: const Duration(milliseconds: 200),
                  child: child,
                ),
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
    return Positioned.fill(
      child: ClipRect(
        child: AnimatedBuilder(
          animation: scroll,
          builder: (context, child) => Transform.translate(
            offset: Offset(0, scroll.hasClients ? -max(0, scroll.offset) * 0.25 : 0),
            child: child,
          ),
          child: image,
        ),
      ),
    );
  }
}

/// Keeps the clock readable once the page scrolls under it.
class _StatusBarShade extends StatelessWidget {
  const _StatusBarShade({required this.scroll});

  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      height: MediaQuery.paddingOf(context).top,
      child: AnimatedBuilder(
        animation: scroll,
        builder: (context, _) => ColoredBox(
          color: AppColors.background.withValues(
            alpha: scroll.hasClients ? (scroll.offset / 60).clamp(0, 0.9).toDouble() : 0,
          ),
        ),
      ),
    );
  }
}

/// RN FilmScreen.thumbnail: the top of the page as placeholder boxes, or [error] in its
/// place, with the way back there already.
class PhoneFilmPlaceholder extends StatelessWidget {
  const PhoneFilmPlaceholder({super.key, this.error});

  final Widget? error;

  @override
  Widget build(BuildContext context) {
    final double width = _posterWidth(context);
    final double action = _actionSize * phoneScaleOf(context);
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PhoneHeader(),
          Expanded(
            child: error ??
                Skeleton(
                  child: SingleChildScrollView(
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: _padding),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SkeletonBox(height: 24),
                        const SizedBox(height: 8),
                        const SkeletonBox(width: 180, height: 20),
                        const SizedBox(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 16,
                          children: [
                            SkeletonBox(width: width, height: width / kPosterAspect, radius: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 12,
                                children: [
                                  for (int i = 0; i < 5; i++)
                                    SkeletonBox(width: 32.0 * (i + 1), height: 16, radius: 6),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            for (int i = 0; i < 4; i++)
                              SkeletonBox(width: action, height: action, radius: action / 2),
                          ],
                        ),
                        const SizedBox(height: 20),
                        const SkeletonBox(height: 160),
                      ],
                    ),
                  ),
                ),
          ),
        ],
      ),
    );
  }
}

class _Padded extends StatelessWidget {
  const _Padded({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.symmetric(horizontal: _padding), child: child);
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Padded(
            child: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.text, this.underlined = false});

  final String label;
  final String text;
  final bool underlined;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$label:',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              decoration: underlined ? TextDecoration.underline : null,
            ),
          ),
          TextSpan(text: ' $text'),
        ],
      ),
      style: TextStyle(fontSize: 14, height: 1.3, color: AppColors.text),
    );
  }
}

class _Links extends StatelessWidget {
  const _Links({required this.label, required this.children});

  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('$label:', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        ...children,
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressRipple(
      onTap: onTap,
      color: AppColors.chip,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(text, style: TextStyle(fontSize: 14, color: AppColors.text)),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final double scale = phoneScaleOf(context);
    return PhoneRoundButton(
      icon: icon,
      label: label,
      size: _actionSize * scale,
      iconSize: 20 * scale,
      onTap: onTap,
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.outlined = false,
    this.muted = false,
    this.busy = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool outlined;

  /// Grey, for what is not about watching.
  final bool muted;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final Color color = muted
        ? AppColors.text
        : outlined
        ? AppColors.secondary
        : AppColors.textOnContrast;
    return Semantics(
      button: true,
      child: PressRipple(
        onTap: busy ? null : onTap,
        color: outlined ? AppColors.background : AppColors.secondary,
        border: Border.all(
          color: muted ? AppColors.textSecondary.withValues(alpha: 0.5) : AppColors.secondary,
          width: 2,
        ),
        borderRadius: const BorderRadius.all(Radius.circular(23)),
        child: SizedBox(
          height: 46,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 8,
            children: [
              if (busy)
                SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: color),
                )
              else
                Icon(icon, size: 20, color: color),
              Text(
                label,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Why the film cannot be watched.
class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        spacing: 8,
        children: [
          Icon(icon, size: 28, color: AppColors.text),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
        ],
      ),
    );
  }
}

class _Person extends StatelessWidget {
  const _Person({required this.person, required this.onTap});

  static const double _width = 90;
  static const double _photoHeight = 130;

  final ActorCard person;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressRipple(
      borderRadius: const BorderRadius.all(Radius.circular(12)),
      onTap: onTap,
      child: SizedBox(
        width: _width,
        child: Column(
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.all(Radius.circular(12)),
              child: SizedBox(
                width: _width,
                height: _photoHeight,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (person.photo.isEmpty)
                      ColoredBox(
                        color: AppColors.thumbnail,
                        child: Icon(LucideIcons.user, size: 40, color: AppColors.textSecondary),
                      )
                    else
                      PosterImage(
                        url: person.photo,
                        width: _width,
                        height: _photoHeight,
                        borderRadius: BorderRadius.zero,
                      ),
                    if (person.isDirector)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: ColoredBox(
                          color: const Color(0x99000000),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                            child: Row(
                              spacing: 4,
                              children: [
                                const Icon(LucideIcons.star, size: 12, color: Color(0xFFFFEB3B)),
                                Expanded(
                                  child: Text(
                                    t('Director'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textOnContrast,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              [person.name, ?person.job].join('\n'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, height: 1.35),
            ),
          ],
        ),
      ),
    );
  }
}
