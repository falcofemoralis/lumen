import 'dart:math';

import 'package:flutter/widgets.dart';

import '../api/models.dart';
import '../core/i18n.dart';
import '../theme.dart';
import '../tv/tv_focusable.dart';
import 'film_card_tile.dart' show HiddenPoster, kPosterAspect;
import 'pending_badge.dart';
import 'poster_image.dart';
import 'skeleton.dart';

const double _titleSize = 12;
const double _subtitleSize = 10;
const double _lineHeight = 1.3;

/// Total height of a [PhoneFilmCard]: the poster, and two lines each of title and subtitle
/// at the text size set on the phone.
double phoneFilmCardHeight(BuildContext context, double width) {
  final TextScaler scaler = MediaQuery.textScalerOf(context);
  return width / kPosterAspect +
      8 +
      4 +
      (scaler.scale(_titleSize) + scaler.scale(_subtitleSize)) * _lineHeight * 2 +
      1;
}

/// Phone film card (port of FilmCard.component.tsx): the poster with the type and the
/// season / episode on it, the text right below.
class PhoneFilmCard extends StatelessWidget {
  const PhoneFilmCard({
    super.key,
    required this.card,
    required this.width,
    this.onSelect,
    this.onLongSelect,
    this.hidden = false,
  });

  final FilmCard card;
  final double width;
  final VoidCallback? onSelect;
  final VoidCallback? onLongSelect;

  /// From a country the user chose not to see: a placeholder in its place.
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    if (hidden) {
      return TvFocusable(
        onSelect: onSelect,
        ripple: const BorderRadius.all(Radius.circular(12)),
        builder: (context, focused) => Align(
          alignment: Alignment.topCenter,
          child: HiddenPoster(width: width),
        ),
      );
    }
    final Color typeColor = AppColors.filmType(card.type);
    final String info = card.info ?? '';
    return TvFocusable(
      onSelect: onSelect,
      onLongSelect: onLongSelect,
      ripple: const BorderRadius.all(Radius.circular(12)),
      builder: (context, focused) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            child: Stack(
              children: [
                Opacity(
                  opacity: card.isPendingRelease ? 0.5 : 1,
                  child: PosterImage(
                    url: card.poster,
                    width: width,
                    height: width / kPosterAspect,
                    borderRadius: BorderRadius.zero,
                  ),
                ),
                if (card.isPendingRelease)
                  const Positioned(top: 0, left: 0, child: PendingBadge()),
                Positioned(
                  top: 0,
                  right: 0,
                  child: _Label(text: t(card.type.labelKey), color: typeColor, maxWidth: width),
                ),
                if (info.isNotEmpty)
                  Positioned(
                    left: 0,
                    bottom: 0,
                    child: _Label(text: info, color: typeColor, maxWidth: width),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            card.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: _titleSize,
              height: _lineHeight,
              fontWeight: FontWeight.w700,
              color: AppColors.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            card.subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: _subtitleSize,
              height: _lineHeight,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// A [PhoneFilmCard] that is still loading; put it inside a [Skeleton].
class PhoneFilmCardSkeleton extends StatelessWidget {
  const PhoneFilmCardSkeleton({super.key, required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        SkeletonBox(width: width, height: width / kPosterAspect),
        SkeletonBox(width: width, height: 12, radius: 6),
        const SkeletonBox(width: 40, height: 10, radius: 5),
      ],
    );
  }
}

class _Label extends StatelessWidget {
  const _Label({required this.text, required this.color, required this.maxWidth});

  final String text;
  final Color color;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: ColoredBox(
        color: color,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Text(
            text,
            style: const TextStyle(fontSize: 10, height: 1.3, color: AppColors.textOnContrast),
          ),
        ),
      ),
    );
  }
}

/// How many cards fit side by side in [width]. The setting ([columns]) is for a phone held
/// upright; sideways the posters keep their size.
int phoneGridColumns(BuildContext context, {required int columns, required double width}) {
  final Size screen = MediaQuery.sizeOf(context);
  return screen.width <= screen.height
      ? columns
      : max(columns, (width / (screen.shortestSide / columns)).round());
}
