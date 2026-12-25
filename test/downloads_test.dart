import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/api/models.dart';
import 'package:lumen/downloads/download_models.dart';

/// As the RN app stores one.
Map<String, Object?> rnEntry({
  required String destination,
  String quality = '720p',
  String? season,
  String? episode,
  String voice = '56',
  bool isPartial = false,
}) =>
    {
      'id': destination,
      'url': 'https://cdn.example/$destination',
      'destination': destination,
      'folder': '/d/Film-1',
      'quality': quality,
      'subtitles': [
        {'name': 'Русский', 'languageCode': 'ru', 'url': '$destination.vtt', 'isDefault': true},
      ],
      'seasonId': ?season,
      'episodeId': ?episode,
      'voiceId': voice,
      'isPartial': isPartial,
      'film': {
        'id': '1',
        'link': '/films/1.html',
        'type': 'SERIES',
        'poster': '/d/Film-1/poster.jpg',
        'title': 'Film',
        'hasVoices': true,
        'hasSeasons': season != null,
        'voices': [
          {'id': '56', 'identifier': '56', 'title': 'Dub', 'seasons': <Object?>[]},
          {'id': '7', 'identifier': '7', 'title': 'Original'},
        ],
      },
    };

void main() {
  test('an RN entry survives a round trip', () {
    final DownloadEntry entry =
        DownloadEntry.fromJson(rnEntry(destination: '/a', season: '2', episode: '5'))!;
    expect(entry.label, 'S2 E5 720p');
    expect(entry.film.type, FilmType.series);
    expect(entry.film.poster, '/d/Film-1/poster.jpg');
    expect(entry.subtitles.single.url, '/a.vtt');
    expect(DownloadEntry.fromJson(entry.toJson())!.toJson(), entry.toJson());
    expect(DownloadEntry.fromJson('junk'), isNull);
    expect(DownloadEntry.fromJson({'id': 'x'}), isNull);
  });

  test('episodes are grouped by voice and season, in order', () {
    final List<DownloadEntry> entries = [
      for (final json in [
        rnEntry(destination: '/s2e1', season: '2', episode: '1'),
        rnEntry(destination: '/s1e10', season: '1', episode: '10'),
        rnEntry(destination: '/s1e2-1080', season: '1', episode: '2', quality: '1080p'),
        rnEntry(destination: '/s1e2-360', season: '1', episode: '2', quality: '360p'),
        rnEntry(destination: '/o', season: '1', episode: '1', voice: '7'),
        rnEntry(destination: '/partial', season: '3', episode: '1', isPartial: true),
        rnEntry(destination: '/gone', season: '4', episode: '1'),
      ])
        DownloadEntry.fromJson(json)!,
    ];
    final DownloadedFilm film = groupDownloads(entries, {
      '/s2e1': 10, '/s1e10': 10, '/s1e2-1080': 10, '/s1e2-360': 10, '/o': 10, '/partial': 5,
    }).single;

    expect(film.bytes, 50);
    expect(film.isPlayable, isTrue);
    expect(film.unfinished.single.destination, '/partial');
    expect(film.film.voices.map((v) => v.id), ['56', '7']);
    final List<Season> seasons = film.film.voices.first.seasons;
    expect(seasons.map((s) => s.seasonId), ['1', '2']);
    expect(seasons.first.episodes.map((e) => e.episodeId), ['2', '10']);
    expect(seasons.first.episodes.first.video!.streams.map((s) => s.url), ['/s1e2-360', '/s1e2-1080']);
  });

  test('a film that is still downloading can not be played', () {
    final DownloadedFilm film = groupDownloads(
      [DownloadEntry.fromJson(rnEntry(destination: '/a', isPartial: true))!],
      const {},
    ).single;
    expect(film.isPlayable, isFalse);
    expect(film.unfinished, hasLength(1));
  });

  test('names and extensions', () {
    expect(normalizeName(' Кто: "я"? / он '), 'Кто-я-он');
    expect(normalizeName('а' * 100).length, 60);
    expect(urlExtension('https://a.b/c/sub.vtt?x=1.srt', 'mp4'), 'vtt');
    expect(urlExtension('https://a.b/c/file.mp4:hls:manifest.m3u8', 'mp4'), 'm3u8');
    expect(urlExtension('https://a.b/c/file', 'mp4'), 'mp4');
    expect(formatBytes(1536), '1.5 KB');
  });
}
