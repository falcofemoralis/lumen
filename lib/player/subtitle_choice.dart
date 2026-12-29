import '../api/models.dart';
import '../core/config.dart';

/// The languages last picked, kept while two subtitles are on.
const String kMainSubtitleKey = 'playerSubtitlesLanguage';
const String kSecondSubtitleKey = 'playerSecondSubtitlesLanguage';

/// The subtitles shown at once: [main] is the player's own.
typedef SubtitleChoice = ({Subtitle? main, Subtitle? second});

/// What to show in [video].
///
/// With one subtitle it is the one the site marks, for every video anew. With two
/// (`playerDualSubtitles`), it is the languages last picked: people who read two pick the same
/// ones for every episode. [mainOff] is the main one switched off in this player, which holds
/// for the next episodes but not for the next film.
SubtitleChoice chooseSubtitles(FilmVideo video, DeviceConfig config, {bool mainOff = false}) {
  Subtitle? marked;
  for (final Subtitle subtitle in video.subtitles) {
    if (subtitle.isDefault) {
      marked = subtitle;
      break;
    }
  }
  if (!config.flag('playerDualSubtitles')) return (main: marked, second: null);

  final Subtitle? main =
      mainOff ? null : subtitleIn(video, config.string(kMainSubtitleKey)) ?? marked;
  final Subtitle? second = subtitleIn(video, config.string(kSecondSubtitleKey));
  return (main: main, second: identical(second, main) ? null : second);
}

/// The subtitle of [video] in [language], null if there is none.
Subtitle? subtitleIn(FilmVideo video, String? language) {
  if (language == null) return null;
  for (final Subtitle subtitle in video.subtitles) {
    if (subtitle.languageCode == language && subtitle.url.isNotEmpty) return subtitle;
  }
  return null;
}
