import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../core/config.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../theme.dart';
import '../tv/tv_focusable.dart';
import 'phone_sheet.dart';
import 'tv_dialog.dart';
import 'tv_picker.dart';

/// How popular each voice of [film] is with the site's visitors (RN PlayerVideoRating).
/// On a phone in a bottom sheet.
Future<void> showVoiceRatings(BuildContext context, Film film) {
  final List<VoiceRating> ratings = film.voiceRating;
  if (!ProviderScope.containerOf(context, listen: false).read(isTvProvider)) {
    return showPhoneSheet<void>(
      context,
      builder: (context, controller) => ListView.builder(
        controller: controller,
        padding: EdgeInsets.fromLTRB(8, 0, 8, 8 + MediaQuery.paddingOf(context).bottom),
        itemCount: ratings.length,
        itemBuilder: (context, index) => _RatingRow(rating: ratings[index], autofocus: false),
      ),
    );
  }
  return showTvDialog<void>(
    context,
    label: t('Search voice'),
    side: true,
    builder: (context) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: TvShortList(
        rowHeight: 50,
        child: ListView.builder(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          itemCount: ratings.length,
          itemBuilder: (context, index) =>
              _RatingRow(rating: ratings[index], autofocus: index == 0),
        ),
      ),
    ),
  );
}

class _RatingRow extends StatelessWidget {
  const _RatingRow({required this.rating, required this.autofocus});

  final VoiceRating rating;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    // Nothing to select, but the remote scrolls by moving over the rows.
    return TvFocusable(
      autofocus: autofocus,
      builder: (context, focused) {
        final Color color = focused ? AppColors.textFocused : AppColors.text;
        return Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: focused ? AppColors.focused : const Color(0x00000000),
            borderRadius: const BorderRadius.all(Radius.circular(8)),
          ),
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Row(
                      spacing: 8,
                      children: [
                        Flexible(
                          child: Text(rating.title, style: TextStyle(fontSize: 14, color: color)),
                        ),
                        if (rating.img case final String img when img.isNotEmpty)
                          Image(
                            image: CachedNetworkImageProvider(img),
                            width: 20,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                      ],
                    ),
                    ClipRRect(
                      borderRadius: const BorderRadius.all(Radius.circular(3)),
                      child: LinearProgressIndicator(
                        value: (rating.rating / 100).clamp(0, 1),
                        minHeight: 6,
                        color: AppColors.secondary,
                        backgroundColor: AppColors.backgroundLighter,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 56,
                child: Text(
                  '${formatRating(rating.rating)}%',
                  textAlign: TextAlign.end,
                  style: TextStyle(fontSize: 14, color: color),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
