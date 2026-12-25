import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../api/models.dart';
import '../core/i18n.dart';
import 'download_models.dart';

/// Next to a film's files, says what they are: the app's own list goes away with the app.
const String kFolderListName = 'lumen.json';

const Set<String> _videoExtensions = {'mp4', 'mkv', 'webm', 'm4v', 'ts'};
const Set<String> _subtitleExtensions = {'vtt', 'srt', 'ass', 'ssa', 'ttml'};
const Map<String, String> _languages = {
  'ru': 'Русский',
  'ua': 'Українська',
  'uk': 'Українська',
  'en': 'English',
};

String newDownloadId() {
  final Random random = Random();
  return [
    DateTime.now().microsecondsSinceEpoch.toRadixString(36),
    random.nextInt(1 << 32).toRadixString(36),
  ].join();
}

String _nameOf(String path) => path.split('/').last;

String _entityName(FileSystemEntity item) => item.uri.pathSegments.lastWhere((s) => s.isNotEmpty);

/// Keeps the list of [folder] in it. It may not be writable: after a reinstall the files
/// belong to nobody.
Future<void> writeFolderList(String folder, List<DownloadEntry> entries) async {
  try {
    await Directory(folder).create(recursive: true);
    await File('$folder/$kFolderListName').writeAsString(
      jsonEncode({'version': 1, 'files': [for (final e in entries) e.toJson()]}),
    );
  } on FileSystemException catch (error) {
    debugPrint('Downloads: $error');
  }
}

/// The downloads in the folders of [roots] that are not among the [known] files: put there by
/// this app before it was reinstalled, or by its predecessor.
Future<List<DownloadEntry>> findDownloads(Iterable<String> roots, Set<String> known) async {
  final List<DownloadEntry> found = [];
  for (final String root in roots.toSet()) {
    try {
      await for (final FileSystemEntity item in Directory(root).list(followLinks: false)) {
        if (item is Directory) found.addAll(await _findIn('$root/${_entityName(item)}', known));
      }
    } on FileSystemException catch (error) {
      debugPrint('Downloads: $error');
    }
  }
  return found;
}

/// "Title-123" -> its two parts.
final RegExp _folderName = RegExp(r'^(.+)-(\d+)$');

Future<List<DownloadEntry>> _findIn(String folder, Set<String> known) async {
  final Match? name = _folderName.firstMatch(_nameOf(folder));
  if (name == null) return const [];
  final List<String> files;
  try {
    files = [
      await for (final FileSystemEntity item in Directory(folder).list(followLinks: false))
        if (item is File) _entityName(item),
    ]..sort();
  } on FileSystemException {
    return const [];
  }

  final Map<String, DownloadEntry> listed = await _readFolderList(folder);
  final String? poster = files.where((f) => f.startsWith('poster.')).firstOrNull;
  final List<DownloadEntry> found = [];
  for (final String file in files) {
    final String path = '$folder/$file';
    if (known.contains(path) || !_videoExtensions.contains(_extensionOf(file))) continue;
    final bool? whole = await isWholeVideo(File(path));
    if (listed[file] case final DownloadEntry entry) {
      found.add(entry.copyWith(isPartial: whole == null ? entry.isPartial : !whole));
      continue;
    }
    // Without its link there is no way to go on with it.
    if (whole == false) continue;
    final DownloadEntry? entry = entryFromName(
      folder: folder,
      file: file,
      files: files,
      title: name[1]!.replaceAll('-', ' '),
      filmId: name[2]!,
      poster: poster == null ? '' : '$folder/$poster',
    );
    if (entry != null) found.add(entry);
  }
  return found;
}

/// By file name. The paths in it are put right: the folder may be on another drive by now.
Future<Map<String, DownloadEntry>> _readFolderList(String folder) async {
  try {
    final Object? json = jsonDecode(await File('$folder/$kFolderListName').readAsString());
    final Object? files = json is Map ? json['files'] : null;
    return {
      if (files is List)
        for (final Object? item in files)
          if (DownloadEntry.fromJson(item) case final DownloadEntry entry)
            _nameOf(entry.destination): entry.movedTo(folder),
    };
  } on FileSystemException {
    return const {};
  } catch (error) {
    debugPrint('Downloads: $error');
    return const {};
  }
}

String _extensionOf(String file) => file.contains('.') ? file.split('.').last.toLowerCase() : '';

/// What the name of a video says (`S1-E2-720p-Title-123-v56.mp4`, the predecessor's without a
/// voice); null when it is not one the app gives.
@visibleForTesting
DownloadEntry? entryFromName({
  required String folder,
  required String file,
  required List<String> files,
  required String title,
  required String filmId,
  required String poster,
}) {
  final String base = file.substring(0, file.lastIndexOf('.'));
  final Match? match = RegExp(
    '^(?:S(\\d+)-)?(?:E(\\d+)-)?(.+?)-${RegExp.escape(_nameOf(folder))}(?:-v(\\d+))?\$',
  ).firstMatch(base);
  if (match == null) return null;
  final [String? season, String? episode, String? quality, String? voiceId] =
      match.groups([1, 2, 3, 4]);
  final bool hasSeasons = season != null || episode != null;
  final FilmVoice voice = FilmVoice(
    id: voiceId ?? '',
    identifier: voiceId ?? '',
    title: t('Unknown voice'),
    isCamrip: '0',
    isDirector: '0',
    isAds: '0',
    isPremium: false,
    isActive: true,
  );
  return DownloadEntry(
    id: newDownloadId(),
    url: '',
    destination: '$folder/$file',
    folder: folder,
    film: Film(
      id: filmId,
      link: '',
      type: hasSeasons ? FilmType.series : FilmType.film,
      title: title,
      poster: poster,
      voices: [voice],
      hasVoices: false,
      hasSeasons: hasSeasons,
    ),
    // A space became a dash.
    quality: quality!.replaceAll('-', ' '),
    subtitles: [
      for (final String other in files)
        if (other.startsWith('$base-') && _subtitleExtensions.contains(_extensionOf(other)))
          () {
            final String code = other.substring(base.length + 1, other.lastIndexOf('.'));
            return Subtitle(
              name: _languages[code] ?? code.toUpperCase(),
              languageCode: code,
              url: '$folder/$other',
              isDefault: false,
            );
          }(),
    ],
    seasonId: season,
    episodeId: episode,
    voiceId: voiceId,
  );
}

/// [entry], known by its name only, with what the [page] of its film says.
DownloadEntry describeFound(DownloadEntry entry, Film page) {
  // Which voice it is can only be told when there is no other.
  final FilmVoice? voice = entry.voiceId == null
      ? (page.voices.length == 1 ? page.voices.single : null)
      : page.voices.where((v) => v.id == entry.voiceId).firstOrNull;
  return entry.copyWith(
    voiceId: voice?.id,
    film: describeFilm(
      page,
      voices: voice == null ? entry.film.voices : [voice],
      poster: entry.film.poster.isEmpty ? page.poster : entry.film.poster,
    ),
  );
}

/// Whether an MP4 is all there: it is a row of boxes, each starting with its size. Null for
/// another kind of file, of which that can not be told.
@visibleForTesting
Future<bool?> isWholeVideo(File file) async {
  RandomAccessFile? input;
  try {
    input = await file.open();
    final int length = await input.length();
    bool hasIndex = false;
    int offset = 0;
    while (offset + 8 <= length) {
      await input.setPosition(offset);
      final Uint8List header = await input.read(16);
      final ByteData data = ByteData.sublistView(header);
      final String type = String.fromCharCodes(header, 4, 8);
      if (offset == 0 && type != 'ftyp') return length == 0 ? false : null;
      hasIndex |= type == 'moov';
      int size = data.getUint32(0);
      // 1: the size is a long after the type. 0: up to the end of the file.
      if (size == 1) size = header.length == 16 ? data.getUint64(8) : length + 1;
      if (size == 0) return hasIndex;
      if (size < 8) return false;
      offset += size;
    }
    return hasIndex && offset <= length;
  } on FileSystemException {
    return null;
  } finally {
    await input?.close();
  }
}
