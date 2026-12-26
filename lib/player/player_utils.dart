import 'dart:io';
import 'dart:ui' show Size;

import 'package:path_provider/path_provider.dart';

import '../api/models.dart';
import '../core/i18n.dart';

/// Quality values that are not a stream of their own (RN Player.config).
const String kMaxQuality = 'max';
const String kAutoQuality = 'auto';

const List<double> kSpeeds = [0.25, 0.5, 0.75, 1, 1.10, 1.25, 1.5, 1.75, 2, 2.25, 2.5, 2.75, 3];

const List<String> kAspectRatios = ['contain', 'cover', 'stretch'];

String aspectRatioLabel(String mode) => switch (mode) {
      'cover' => t('Cover'),
      'stretch' => t('Fill'),
      _ => t('Contain'),
    };

/// expo-video called the stretching mode `fill`; old configs still carry it.
String normalizeAspectRatio(String? value) {
  final String mode = value == 'fill' ? 'stretch' : value ?? '';
  return kAspectRatios.contains(mode) ? mode : kAspectRatios.first;
}

String qualityLabel(String quality) => switch (quality) {
      kMaxQuality => t('Maximum'),
      kAutoQuality => t('Auto'),
      _ => quality,
    };

/// The stream to play for [quality]: `auto` stays itself, and an unknown quality or `max`
/// is the best stream (streams are listed lowest first).
String resolveQuality(FilmVideo video, String quality) {
  if (quality == kAutoQuality || video.streams.isEmpty) return quality;
  final bool known = video.streams.any((s) => s.quality == quality);
  if (!known || quality == kMaxQuality) return video.streams.last.quality;
  return quality;
}

/// One step down from [quality], null at the bottom. `auto` and `max` step down to the
/// best concrete stream, which pins the player to one track.
String? lowerQuality(FilmVideo video, String quality) {
  final List<FilmStream> streams = video.streams;
  if (streams.isEmpty) return null;
  if (quality == kAutoQuality || quality == kMaxQuality) return streams.last.quality;
  final int index = streams.indexWhere((s) => s.quality == quality);
  return index <= 0 ? null : streams[index - 1].quality;
}

FilmStream? streamFor(FilmVideo video, String quality) {
  for (final FilmStream stream in video.streams) {
    if (stream.quality == quality) return stream;
  }
  return null;
}

/// The qualities to offer, best first: the streams, `max`, and `auto` when there is HLS.
List<String> availableQualities(FilmVideo video) {
  final List<String> items = [for (final s in video.streams) s.quality, kMaxQuality];
  if (video.streams.any((s) => s.url.endsWith('m3u8'))) items.add(kAutoQuality);
  return items.reversed.toList();
}

const Map<String, String> _hlsParams = {
  '4k': 'BANDWIDTH=9000000,RESOLUTION=3840x2160',
  '2k': 'BANDWIDTH=6500000,RESOLUTION=2560x1440',
  '1080p Ultra': 'BANDWIDTH=4500000,RESOLUTION=1920x1080',
  '1080p': 'BANDWIDTH=2500000,RESOLUTION=1280x720',
  '720p': 'BANDWIDTH=900000,RESOLUTION=854x480',
  '480p': 'BANDWIDTH=800000,RESOLUTION=640x460',
  '360p': 'BANDWIDTH=500000,RESOLUTION=480x360',
};

/// A master playlist over the HLS streams, written to the cache so the player can pick a
/// track itself (automatic quality). Named by a hash of its content, like the RN app.
Future<String> createMasterPlaylist(List<FilmStream> streams) async {
  final StringBuffer master = StringBuffer('#EXTM3U\n\n');
  for (final FilmStream stream in streams) {
    final String? params = _hlsParams[stream.quality];
    if (params == null) continue;
    master.write('#EXT-X-STREAM-INF:$params\n${stream.url}\n\n');
  }
  final String content = master.toString();

  int hash = 5381;
  for (final int unit in content.codeUnits) {
    hash = ((hash << 5) + hash + unit) & 0xFFFFFFFF;
  }

  final Directory cache = await getTemporaryDirectory();
  final File file = File('${cache.path}/master-${hash.toRadixString(36)}.m3u8');
  await file.writeAsString(content);
  return file.uri.toString();
}

/// The quality a rendered resolution belongs to, for showing what `auto` picked.
String qualityFromResolution(int width) {
  for (final MapEntry<String, String> entry in _hlsParams.entries) {
    if (entry.value.contains('RESOLUTION=$width')) return entry.key;
  }
  return '-';
}

/// What is shown as playing: outside of `auto` the stream is fixed, and the resolution
/// negotiated instead of the picked quality would only confuse.
String renderedQuality(String quality, Size? size) {
  if (size == null) return '-';
  return quality == kAutoQuality ? qualityFromResolution(size.width.round()) : quality;
}

/// `1.5x`, `2x`.
String formatSpeed(num speed) {
  final String text = '$speed';
  return '${text.endsWith('.0') ? text.substring(0, text.length - 2) : text}x';
}

/// `1:02:03` / `2:03`, like the RN convertSecondsToTime.
String formatDuration(int milliseconds) {
  final int total = (milliseconds / 1000).floor().clamp(0, 1 << 31);
  final int hours = total ~/ 3600;
  final int minutes = (total % 3600) ~/ 60;
  final int seconds = total % 60;
  final String ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) return '$hours:${minutes.toString().padLeft(2, '0')}:$ss';
  return '$minutes:$ss';
}

/// `HH:mm`.
String formatClock(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

const Map<String, (List<String>, List<String>)> _dateNames = {
  'en': (
    ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
    ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
  ),
  'ru': (
    ['пн', 'вт', 'ср', 'чт', 'пт', 'сб', 'вс'],
    [
      'янв.', 'февр.', 'мар.', 'апр.', 'мая', 'июн.', //
      'июл.', 'авг.', 'сент.', 'окт.', 'нояб.', 'дек.',
    ],
  ),
  'uk': (
    ['пн', 'вт', 'ср', 'чт', 'пт', 'сб', 'нд'],
    [
      'січ.', 'лют.', 'бер.', 'квіт.', 'трав.', 'черв.', //
      'лип.', 'серп.', 'вер.', 'жовт.', 'лист.', 'груд.',
    ],
  ),
  'es': (
    ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'],
    ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sept', 'oct', 'nov', 'dic'],
  ),
};

/// `чт 24 дек. 21:22`, so that the clock is not taken for a time in the film (RN
/// formatClockDateTime).
String formatClockDate(DateTime time, {String? language}) {
  final (List<String> days, List<String> months) =
      _dateNames[language ?? I18n.language] ?? _dateNames['en']!;
  final String day = time.day.toString().padLeft(2, '0');
  return '${days[time.weekday - 1]} $day ${months[time.month - 1]} ${formatClock(time)}';
}

String episodeTitle(FilmVoice voice) => t('Season {{season}} - Episode {{episode}}', {
      'season': voice.lastSeasonId,
      'episode': voice.lastEpisodeId,
    });

final RegExp _seasonMarker = RegExp(r'(\d+)\s*сезон', caseSensitive: false);
final RegExp _episodeMarker = RegExp(r'(\d+)\s*сери', caseSensitive: false);

int? _markedNumber(String? value, RegExp marker) {
  final RegExpMatch? match = value == null ? null : marker.firstMatch(value);
  return match == null ? null : int.tryParse(match.group(1)!);
}

int? _episodeNumber(String? value) {
  if (value == null) return null;
  final RegExpMatch? match = _episodeMarker.firstMatch(value) ?? RegExp(r'\d+').firstMatch(value);
  if (match == null) return null;
  return int.tryParse(match.groupCount >= 1 ? match.group(1)! : match.group(0)!);
}

/// The schedule's name for the episode playing (RN getScheduleEpisodeName), null when
/// there is nothing to be sure about.
String? scheduleEpisodeName(Film film, FilmVoice voice, {bool withDate = false}) {
  final int? seasonNumber = int.tryParse(voice.lastSeasonId ?? '');
  final int? episodeNumber = int.tryParse(voice.lastEpisodeId ?? '');
  if (!film.hasSeasons || seasonNumber == null || episodeNumber == null || film.schedule.isEmpty) {
    return null;
  }

  Schedule? season;
  for (final Schedule block in film.schedule) {
    if (_markedNumber(block.name, _seasonMarker) == seasonNumber) {
      season = block;
      break;
    }
  }
  if (season == null &&
      film.schedule.length == 1 &&
      _markedNumber(film.schedule.first.name, _seasonMarker) == null) {
    season = film.schedule.first;
  }

  ScheduleItem? item;
  for (final ScheduleItem row in season?.items ?? const <ScheduleItem>[]) {
    if (_episodeNumber(row.name) == episodeNumber) {
      item = row;
      break;
    }
  }
  if (item == null) return null;

  final String name = item.episodeName.isNotEmpty ? item.episodeName : item.episodeNameOriginal ?? '';
  if (name.isEmpty) return null;
  final String date = item.date.trim();
  return withDate && date.isNotEmpty ? '$name ($date)' : name;
}
