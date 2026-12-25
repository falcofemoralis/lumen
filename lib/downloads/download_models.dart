import '../api/models.dart';
import '../core/i18n.dart';

/// One file picked in the selector, to be downloaded.
class DownloadLink {
  const DownloadLink({
    required this.stream,
    required this.voice,
    required this.subtitles,
    this.seasonId,
    this.episodeId,
  });

  final FilmStream stream;
  final FilmVoice voice;
  final List<Subtitle> subtitles;
  final String? seasonId;
  final String? episodeId;
}

enum DownloadStatus { queued, running, paused, failed, done }

/// A transfer as the native side reports it (DownloadTask.kt).
class DownloadTask {
  const DownloadTask({
    required this.id,
    required this.destination,
    required this.status,
    this.auxiliary = false,
    this.error,
    this.downloaded = 0,
    this.total = 0,
  });

  factory DownloadTask.fromMap(Map<Object?, Object?> map) => DownloadTask(
        id: map['id'] as String,
        destination: map['destination'] as String,
        status: DownloadStatus.values.asNameMap()[map['state']] ?? DownloadStatus.failed,
        auxiliary: map['auxiliary'] == true,
        error: map['error'] as String?,
        downloaded: (map['downloaded'] as num?)?.toInt() ?? 0,
        total: (map['total'] as num?)?.toInt() ?? 0,
      );

  final String id;
  final String destination;
  final DownloadStatus status;

  /// A poster or a subtitle.
  final bool auxiliary;

  /// `link`, `space`, `file` or `network`.
  final String? error;
  final int downloaded;
  final int total;

  bool get isActive => status == DownloadStatus.queued || status == DownloadStatus.running;
  double get fraction => total > 0 ? (downloaded / total).clamp(0.0, 1.0) : 0;

  @override
  bool operator ==(Object other) =>
      other is DownloadTask &&
      other.id == id &&
      other.destination == destination &&
      other.status == status &&
      other.auxiliary == auxiliary &&
      other.error == error &&
      other.downloaded == downloaded &&
      other.total == total;

  @override
  int get hashCode => Object.hash(id, destination, status, auxiliary, error, downloaded, total);
}

/// What a downloaded file is. Stored like the RN app's DownloadFileInterface, by
/// destination under `taskIds` in the `downloads` storage, so its downloads carry over.
class DownloadEntry {
  const DownloadEntry({
    required this.id,
    required this.url,
    required this.destination,
    required this.folder,
    required this.film,
    required this.quality,
    this.subtitles = const [],
    this.seasonId,
    this.episodeId,
    this.voiceId,
    this.isPartial = false,
  });

  /// Null for something that is not an entry.
  static DownloadEntry? fromJson(Object? json) {
    if (json is! Map || json['film'] is! Map) return null;
    final Object? id = json['id'];
    final Object? destination = json['destination'];
    if (id is! String || destination is! String) return null;
    return DownloadEntry(
      id: id,
      url: json['url'] as String? ?? '',
      destination: destination,
      folder: json['folder'] as String? ?? '',
      film: _filmFromJson((json['film'] as Map).cast()),
      quality: json['quality'] as String? ?? '',
      subtitles: [for (final Map<String, Object?> s in _maps(json['subtitles'])) _subtitleFromJson(s)],
      seasonId: json['seasonId'] as String?,
      episodeId: json['episodeId'] as String?,
      voiceId: json['voiceId'] as String?,
      isPartial: json['isPartial'] == true,
    );
  }

  final String id;
  final String url;
  final String destination;
  final String folder;

  /// Only what the downloads page and the player need; its poster is a local path.
  final Film film;
  final String quality;

  /// Their urls are local paths. Slots without a file have an empty one.
  final List<Subtitle> subtitles;
  final String? seasonId;
  final String? episodeId;
  final String? voiceId;

  /// Not whole yet, so not to be offered for playback.
  final bool isPartial;

  DownloadEntry copyWith({String? url, Film? film, String? voiceId, bool? isPartial}) =>
      DownloadEntry(
        id: id,
        url: url ?? this.url,
        destination: destination,
        folder: folder,
        film: film ?? this.film,
        quality: quality,
        subtitles: subtitles,
        seasonId: seasonId,
        episodeId: episodeId,
        voiceId: voiceId ?? this.voiceId,
        isPartial: isPartial ?? this.isPartial,
      );

  /// With its files in another [folder].
  DownloadEntry movedTo(String folder) {
    String moved(String path) => path.startsWith('/') ? '$folder/${path.split('/').last}' : path;
    return DownloadEntry(
      id: id,
      url: url,
      destination: moved(destination),
      folder: folder,
      film: describeFilm(film, voices: film.voices, poster: moved(film.poster)),
      quality: quality,
      subtitles: [
        for (final Subtitle s in subtitles)
          Subtitle(
            name: s.name,
            languageCode: s.languageCode,
            url: moved(s.url),
            isDefault: s.isDefault,
          ),
      ],
      seasonId: seasonId,
      episodeId: episodeId,
      voiceId: voiceId,
      isPartial: isPartial,
    );
  }

  /// "S1 E2 720p"
  String get label => [
        if (seasonId?.isNotEmpty ?? false) 'S$seasonId',
        if (episodeId?.isNotEmpty ?? false) 'E$episodeId',
        quality,
      ].join(' ');

  bool isSameVideo(DownloadEntry other) =>
      film.id == other.film.id &&
      voiceId == other.voiceId &&
      (seasonId ?? '') == (other.seasonId ?? '') &&
      (episodeId ?? '') == (other.episodeId ?? '') &&
      quality == other.quality;

  Map<String, Object?> toJson() => {
        'id': id,
        'url': url,
        'destination': destination,
        'folder': folder,
        'film': _filmToJson(film),
        'quality': quality,
        'subtitles': [
          for (final Subtitle s in subtitles)
            {'name': s.name, 'languageCode': s.languageCode, 'url': s.url, 'isDefault': s.isDefault},
        ],
        'seasonId': ?seasonId,
        'episodeId': ?episodeId,
        'voiceId': ?voiceId,
        'isPartial': isPartial,
      };
}

/// What is kept of a film with its downloads: enough for the downloads page and the player.
Film describeFilm(Film film, {required List<FilmVoice> voices, required String poster}) => Film(
      id: film.id,
      link: film.link,
      type: film.type,
      title: film.title,
      poster: poster,
      originalTitle: film.originalTitle,
      releaseDate: film.releaseDate,
      countries: film.countries,
      genres: film.genres,
      voices: voices,
      hasVoices: film.hasVoices,
      hasSeasons: film.hasSeasons,
    );

/// A film with something downloaded, or being downloaded.
class DownloadedFilm {
  const DownloadedFilm({required this.film, required this.entries, required this.bytes});

  /// Its voices, seasons and episodes are the ones that are here, with their videos.
  final Film film;
  final List<DownloadEntry> entries;

  /// Of the whole files.
  final int bytes;

  bool get isPlayable => film.voices.any(
        (v) => (v.video?.streams.isNotEmpty ?? false) || v.seasons.any((s) => s.episodes.isNotEmpty),
      );

  List<DownloadEntry> get unfinished => [for (final e in entries) if (e.isPartial) e];
}

/// Lowest first, as streams are listed everywhere.
const List<String> _qualities = ['360p', '480p', '720p', '1080p', '1080p ultra', '2k', '4k'];

int _qualityRank(String quality) => _qualities.indexOf(quality.toLowerCase());

/// Puts the files of each film together into one that the selector and the player can use
/// (RN groupDownloadedFiles). [sizes] has the bytes of each file on disk by destination;
/// whole files that are not in it (deleted, or on a drive that is not plugged in) are
/// left out.
List<DownloadedFilm> groupDownloads(Iterable<DownloadEntry> entries, Map<String, int> sizes) {
  final Map<String, List<DownloadEntry>> byFilm = {};
  for (final DownloadEntry entry in entries) {
    if (!entry.isPartial && !sizes.containsKey(entry.destination)) continue;
    byFilm.putIfAbsent(entry.film.id, () => []).add(entry);
  }

  return [
    for (final List<DownloadEntry> files in byFilm.values)
      _groupFilm(files, sizes),
  ];
}

DownloadedFilm _groupFilm(List<DownloadEntry> files, Map<String, int> sizes) {
  final Film film = files.first.film;
  final Map<String, List<DownloadEntry>> byVoice = {};
  for (final DownloadEntry file in files) {
    if (!file.isPartial) byVoice.putIfAbsent(file.voiceId ?? '', () => []).add(file);
  }

  final List<FilmVoice> voices = [
    for (final MapEntry(:key, value: whole) in byVoice.entries)
      if (_voiceOf(whole, key) case final FilmVoice voice)
        film.hasSeasons
            ? voice.copyWith(seasons: _seasonsOf(whole))
            : voice.copyWith(video: _videoOf(whole)),
  ];

  return DownloadedFilm(
    film: Film(
      id: film.id,
      link: film.link,
      type: film.type,
      title: film.title,
      poster: film.poster,
      originalTitle: film.originalTitle,
      releaseDate: film.releaseDate,
      countries: film.countries,
      genres: film.genres,
      voices: voices,
      hasVoices: voices.length > 1,
      hasSeasons: film.hasSeasons,
    ),
    entries: files,
    bytes: files.fold(0, (sum, f) => f.isPartial ? sum : sum + (sizes[f.destination] ?? 0)),
  );
}

FilmVoice? _voiceOf(List<DownloadEntry> files, String voiceId) {
  for (final DownloadEntry file in files) {
    for (final FilmVoice voice in file.film.voices) {
      if (voice.id == voiceId) return voice;
    }
  }
  return null;
}

FilmVideo _videoOf(List<DownloadEntry> files) {
  final List<DownloadEntry> sorted = [...files]
    ..sort((a, b) => _qualityRank(a.quality).compareTo(_qualityRank(b.quality)));
  return FilmVideo(
    streams: [for (final f in sorted) FilmStream(url: f.destination, quality: f.quality)],
    // The same subtitles come with every quality; the last file that has them wins.
    subtitles: sorted.lastWhere((f) => f.subtitles.isNotEmpty, orElse: () => sorted.last).subtitles,
  );
}

int _byNumber(String a, String b) =>
    (double.tryParse(a) ?? 0).compareTo(double.tryParse(b) ?? 0);

List<Season> _seasonsOf(List<DownloadEntry> files) {
  final Map<String, Map<String, List<DownloadEntry>>> seasons = {};
  for (final DownloadEntry file in files) {
    seasons
        .putIfAbsent(file.seasonId ?? '', () => {})
        .putIfAbsent(file.episodeId ?? '', () => [])
        .add(file);
  }
  return [
    for (final String seasonId in seasons.keys.toList()..sort(_byNumber))
      Season(
        name: t('Season {{season}}', {'season': seasonId}),
        seasonId: seasonId,
        episodes: [
          for (final String episodeId in seasons[seasonId]!.keys.toList()..sort(_byNumber))
            Episode(
              name: t('Episode {{episode}}', {'episode': episodeId}),
              episodeId: episodeId,
              video: _videoOf(seasons[seasonId]![episodeId]!),
            ),
        ],
      ),
  ];
}

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const List<String> units = ['B', 'KB', 'MB', 'GB'];
  double value = bytes.toDouble();
  int unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(1)} ${units[unit]}';
}

/// A film's title as part of a file name (RN normalizeName). Cut, since a file name may
/// only have 255 bytes and a Cyrillic letter takes two of them.
String normalizeName(String name) {
  final String clean = name
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '')
      .trim()
      .replaceAll(RegExp(r'\s+'), '-');
  return String.fromCharCodes(clean.runes.take(60));
}

/// The extension of the file [url] points at, or [fallback] when the last part of its
/// path has none (RN getUrlExtension).
String urlExtension(String url, String fallback) {
  final String name = url.split(RegExp('[?#]')).first.split('/').last;
  return RegExp(r'\.([a-zA-Z0-9]{1,5})$').firstMatch(name)?.group(1) ?? fallback;
}

// ------------------------------------------------------------------------------ JSON

Iterable<Map<String, Object?>> _maps(Object? json) =>
    json is List ? json.whereType<Map<Object?, Object?>>().map((m) => m.cast<String, Object?>()) : const [];

List<CollectionItem> _collection(Object? json) => [
      for (final Map<String, Object?> item in _maps(json))
        CollectionItem(name: item['name'] as String? ?? '', link: item['link'] as String? ?? ''),
    ];

Film _filmFromJson(Map<String, Object?> json) => Film(
      id: '${json['id'] ?? ''}',
      link: json['link'] as String? ?? '',
      type: FilmType.fromStored(json['type']),
      poster: json['poster'] as String? ?? '',
      title: json['title'] as String? ?? '',
      originalTitle: json['originalTitle'] as String?,
      releaseDate: json['releaseDate'] as String?,
      countries: _collection(json['countries']),
      genres: _collection(json['genres']),
      voices: [for (final Map<String, Object?> v in _maps(json['voices'])) _voiceFromJson(v)],
      hasVoices: json['hasVoices'] == true,
      hasSeasons: json['hasSeasons'] == true,
    );

Map<String, Object?> _filmToJson(Film film) => {
      'id': film.id,
      'link': film.link,
      'type': film.type.storedName,
      'poster': film.poster,
      'title': film.title,
      'originalTitle': ?film.originalTitle,
      'releaseDate': ?film.releaseDate,
      'countries': [for (final c in film.countries) {'name': c.name, 'link': c.link}],
      'genres': [for (final g in film.genres) {'name': g.name, 'link': g.link}],
      'voices': [for (final v in film.voices) _voiceToJson(v)],
      'hasVoices': film.hasVoices,
      'hasSeasons': film.hasSeasons,
    };

/// Without its seasons and streams: those come from the files.
FilmVoice _voiceFromJson(Map<String, Object?> json) => FilmVoice(
      id: '${json['id'] ?? ''}',
      identifier: '${json['identifier'] ?? json['id'] ?? ''}',
      title: json['title'] as String? ?? '',
      img: json['img'] as String?,
      premiumIcon: json['premiumIcon'] as String?,
      isCamrip: '${json['isCamrip'] ?? ''}',
      isDirector: '${json['isDirector'] ?? ''}',
      isAds: '${json['isAds'] ?? ''}',
      isPremium: json['isPremium'] == true,
      isActive: json['isActive'] == true,
    );

Map<String, Object?> _voiceToJson(FilmVoice voice) => {
      'id': voice.id,
      'identifier': voice.identifier,
      'title': voice.title,
      'img': ?voice.img,
      'premiumIcon': ?voice.premiumIcon,
      'isCamrip': voice.isCamrip,
      'isDirector': voice.isDirector,
      'isAds': voice.isAds,
      'isPremium': voice.isPremium,
      'isActive': voice.isActive,
    };

Subtitle _subtitleFromJson(Map<String, Object?> json) => Subtitle(
      name: json['name'] as String? ?? '',
      languageCode: json['languageCode'] as String? ?? '',
      url: json['url'] as String? ?? '',
      isDefault: json['isDefault'] == true,
    );
