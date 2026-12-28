import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../api/models.dart';
import '../core/i18n.dart';
import '../theme.dart';
import '../tv/tv_focusable.dart';
import 'pending_badge.dart';
import 'poster_image.dart';

/// RN FilmCard.config.ts: POSTER_ASPECT_WIDTH / POSTER_ASPECT_HEIGHT.
const double kPosterAspect = 166 / 250;

/// Title (2 lines of 18) + subtitle (2 lines of 16) + vertical padding (2 * 4).
const double kCardInfoHeight = 76;
const Duration kFocusAnimation = Duration(milliseconds: 150);

/// The zoom of a focused card. Grid spacing must leave room for it: Flutter has no
/// z-index, so a zoomed card would otherwise slide under the next one.
const double kCardFocusScale = 1.08;

/// Total height of a [FilmCardTile] for a given width (poster + text below it).
double filmCardHeight(double width) => width / kPosterAspect + kCardInfoHeight;

/// TV film card (port of FilmCard.component.atv.tsx): type label top right, info
/// (season / episode) bottom left, both on the type's color; when focused the card zooms
/// and its text sits on a light box joined to the poster.
class FilmCardTile extends StatelessWidget {
  const FilmCardTile({
    super.key,
    required this.card,
    required this.width,
    this.onSelect,
    this.onLongSelect,
    this.onFocus,
    this.autofocus = false,
    this.focusNode,
    this.scrollOnFocus = true,
    this.hidden = false,
  });

  final FilmCard card;
  final double width;
  final VoidCallback? onSelect;
  final VoidCallback? onLongSelect;
  final VoidCallback? onFocus;
  final bool autofocus;
  final FocusNode? focusNode;

  /// False when [onFocus] does the scrolling.
  final bool scrollOnFocus;

  /// From a country the user chose not to see: a placeholder in its place.
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final double posterHeight = width / kPosterAspect;
    if (hidden) {
      return TvFocusable(
        autofocus: autofocus,
        focusNode: focusNode,
        onSelect: onSelect,
        onFocus: onFocus,
        scrollOnFocus: scrollOnFocus,
        builder: (context, focused) => Align(
          alignment: Alignment.topCenter,
          child: HiddenPoster(width: width, focused: focused),
        ),
      );
    }
    final Color typeColor = AppColors.filmType(card.type);
    // The poster is built once and handed to the focus builder, so a focus change only
    // re-runs the cheap decoration around it.
    final Widget poster = Stack(
      children: [
        Opacity(
          opacity: card.isPendingRelease ? 0.5 : 1,
          child: PosterImage(
            url: card.poster,
            width: width,
            height: posterHeight,
            borderRadius: BorderRadius.zero,
          ),
        ),
        if (card.isPendingRelease) const Positioned(top: 0, left: 0, child: PendingBadge()),
        Positioned(
          top: 0,
          right: 0,
          child: _Label(text: t(card.type.labelKey), color: typeColor),
        ),
        if (card.info != null && card.info!.isNotEmpty)
          Positioned(
            left: 0,
            bottom: 0,
            child: _Label(text: card.info!, color: typeColor, maxWidth: width),
          ),
      ],
    );

    return TvFocusable(
      autofocus: autofocus,
      focusNode: focusNode,
      onSelect: onSelect,
      onLongSelect: onLongSelect,
      onFocus: onFocus,
      scrollOnFocus: scrollOnFocus,
      builder: (context, focused) => AnimatedScale(
        scale: focused ? kCardFocusScale : 1,
        duration: kFocusAnimation,
        child: ClipRRect(
          borderRadius: const BorderRadius.all(Radius.circular(12)),
          child: SizedBox(
            width: width,
            height: posterHeight + kCardInfoHeight,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClipRRect(
                  borderRadius: focused
                      ? BorderRadius.zero
                      : const BorderRadius.vertical(bottom: Radius.circular(8)),
                  child: poster,
                ),
                Expanded(
                  child: ColoredBox(
                    color: focused ? AppColors.focused : const Color(0x00000000),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            card.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.5,
                              fontWeight: FontWeight.w700,
                              color: focused ? AppColors.textFocused : AppColors.text,
                            ),
                          ),
                          Text(
                            card.subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              height: 1.5,
                              color: focused ? AppColors.textFocused : AppColors.textSecondary,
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
      ),
    );
  }
}

/// Stands in for a film hidden by the user's preferences (RN FilmCard isHidden).
class HiddenPoster extends StatelessWidget {
  const HiddenPoster({super.key, required this.width, this.focused = false});

  final double width;
  final bool focused;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: width / kPosterAspect,
    padding: const EdgeInsets.all(6),
    decoration: BoxDecoration(
      color: AppColors.backgroundLight,
      borderRadius: const BorderRadius.all(Radius.circular(12)),
      border: Border.all(color: focused ? AppColors.focused : const Color(0x00000000), width: 2),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 8,
      children: [
        Icon(LucideIcons.ban, size: 32, color: AppColors.textSecondary),
        Text(
          t('Hidden based on your preferences'),
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.textSecondary),
        ),
      ],
    ),
  );
}

class _Label extends StatelessWidget {
  const _Label({required this.text, required this.color, this.maxWidth});

  final String text;
  final Color color;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth ?? double.infinity),
      child: ColoredBox(
        color: color,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          child: Text(
            text,
            style: const TextStyle(fontSize: 12, height: 1.4, color: AppColors.textOnContrast),
          ),
        ),
      ),
    );
  }
}
