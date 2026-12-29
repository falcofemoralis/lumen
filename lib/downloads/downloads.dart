import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/messages.dart';
import '../core/providers.dart';
import '../core/storage.dart';
import '../net/site_images.dart';
import 'download_models.dart';
import 'found_downloads.dart';

const List<int> kMaxParallelDownloads = [1, 2, 3, 4, 6, 8];

/// A storage's folder for downloads.
class DownloadDirectory {
  const DownloadDirectory({required this.path, required this.primary, required this.removable});

  final String path;
  final bool primary;
  final bool removable;

  String get label => primary
      ? t('Internal storage')
      : removable
          ? t('SD Card')
          : t('External storage');
}

/// The native downloader (android/.../downloads).
abstract final class _Native {
  static const MethodChannel channel = MethodChannel('lumen/downloads');
  static const EventChannel events = EventChannel('lumen/downloads/events');

  static Future<List<DownloadDirectory>> directories() async => [
        for (final Object? item in await channel.invokeListMethod<Object?>('directories') ?? const [])
          if (item is Map)
            DownloadDirectory(
              path: item['path'] as String,
              primary: item['primary'] == true,
              removable: item['removable'] == true,
            ),
      ];

  /// Whether files can be written to [path]; may ask the user for the permission.
  static Future<bool> prepare(String path) async =>
      await channel.invokeMethod<bool>('prepare', {'path': path}) ?? false;

  /// Whether files put there by somebody else can be read. [ask] the user for it otherwise.
  static Future<bool> access({bool ask = false, bool anyFile = false}) async =>
      await channel.invokeMethod<bool>('access', {'ask': ask, 'anyFile': anyFile}) ?? false;

  static Future<void> enqueue({
    required String id,
    required String url,
    required String destination,
    required String title,
    required String userAgent,
    bool auxiliary = false,
  }) =>
      channel.invokeMethod<void>('enqueue', {
        'id': id,
        'url': url,
        'destination': destination,
        'title': title,
        'userAgent': userAgent,
        'auxiliary': auxiliary,
      });

  static Future<bool> remove(
    List<String> ids, {
    List<String> files = const [],
    List<String> folders = const [],
  }) async =>
      await channel.invokeMethod<bool>('remove', {'ids': ids, 'files': files, 'folders': folders}) ??
      false;
}

final FutureProvider<List<DownloadDirectory>> downloadDirectoriesProvider =
    FutureProvider.autoDispose<List<DownloadDirectory>>((ref) => _Native.directories());

/// Whether files can be written to [folder]; may ask the user for the permission.
Future<bool> prepareFolder(String folder) => _Native.prepare(folder);

/// Whether files the app does not know to be its own can be read, which are the ones from
/// before it was reinstalled. [ask]: sends the user to the permission. [anyFile]: videos are
/// not enough.
Future<bool> canReadAllFiles({bool ask = false, bool anyFile = false}) =>
    _Native.access(ask: ask, anyFile: anyFile);

/// "Open folder": the system's downloads app, false when there is none (most TVs).
Future<bool> openDownloadsFolder() async =>
    await _Native.channel.invokeMethod<bool>('openFolder') ?? false;

class DownloadsState {
  const DownloadsState({this.entries = const {}, this.sizes = const {}, this.loaded = false});

  /// By destination.
  final Map<String, DownloadEntry> entries;

  /// The bytes on disk by destination, of the files that are there.
  final Map<String, int> sizes;

  /// The disk has been looked at.
  final bool loaded;

  DownloadsState copyWith({Map<String, DownloadEntry>? entries, Map<String, int>? sizes, bool? loaded}) =>
      DownloadsState(
        entries: entries ?? this.entries,
        sizes: sizes ?? this.sizes,
        loaded: loaded ?? this.loaded,
      );
}

/// The transfers by id, updated every second while something downloads. Apart from
/// [downloadsProvider], so that only what shows progress is rebuilt for it.
class DownloadTasksNotifier extends Notifier<Map<String, DownloadTask>> {
  @override
  Map<String, DownloadTask> build() => const {};

  void update(Map<String, DownloadTask> tasks) => state = tasks;
}

final NotifierProvider<DownloadTasksNotifier, Map<String, DownloadTask>> downloadTasksProvider =
    NotifierProvider<DownloadTasksNotifier, Map<String, DownloadTask>>(DownloadTasksNotifier.new);

final Provider<List<DownloadedFilm>> downloadedFilmsProvider = Provider<List<DownloadedFilm>>((ref) {
  final DownloadsState state = ref.watch(downloadsProvider);
  return groupDownloads(state.entries.values, state.sizes);
});

final NotifierProvider<DownloadsNotifier, DownloadsState> downloadsProvider =
    NotifierProvider<DownloadsNotifier, DownloadsState>(DownloadsNotifier.new);

/// What is downloaded and being downloaded. The files are fetched natively, also while
/// this app is closed; here is what they are, and what happens when one ends.
class DownloadsNotifier extends Notifier<DownloadsState> {
  /// The RN app's key in the `downloads` storage.
  static const String _entriesKey = 'taskIds';

  StoreBox get _box => ref.read(storageProvider).downloads;

  /// Ended tasks the native list was told to drop.
  final Set<String> _dropped = {};

  @override
  DownloadsState build() {
    ref.listen(configProvider.select((c) => c.integer('downloadsMaxParallel')), (_, value) {
      _setMaxParallel(value);
    });
    _setMaxParallel(ref.read(configProvider).integer('downloadsMaxParallel'));

    final StreamSubscription<Object?> events = _Native.events.receiveBroadcastStream().listen(
      _onTasks,
      onError: (Object error) => debugPrint('Downloads: $error'),
    );
    ref.onDispose(events.cancel);

    final Map<String, DownloadEntry> entries = {};
    _box.loadMap(_entriesKey)?.forEach((destination, json) {
      final DownloadEntry? entry = DownloadEntry.fromJson(json);
      if (entry != null) entries[destination] = entry;
    });
    Future.microtask(refresh);
    return DownloadsState(entries: entries);
  }

  void _setMaxParallel(int value) => unawaited(
        _Native.channel
            .invokeMethod<void>('setMaxParallel', {'value': value < 1 ? 1 : value})
            .catchError((Object error) => debugPrint('Downloads: $error')),
      );

  void _saveEntries(Map<String, DownloadEntry> entries) {
    final Map<String, DownloadEntry> previous = state.entries;
    state = state.copyWith(entries: entries);
    _box.save(_entriesKey, {for (final e in entries.entries) e.key: e.value.toJson()});
    _writeFolderLists({
      for (final String key in {...previous.keys, ...entries.keys})
        if (!identical(previous[key], entries[key])) (entries[key] ?? previous[key]!).folder,
    });
  }

  Future<void> _folderLists = Future.value();

  /// So that the downloads can be found again without this app's list ([find]).
  void _writeFolderLists(Set<String> folders) => _folderLists = _folderLists.then((_) async {
        for (final String folder in folders) {
          if (!ref.mounted) return;
          final List<DownloadEntry> entries =
              [for (final e in state.entries.values) if (e.folder == folder) e];
          if (folder.isNotEmpty && entries.isNotEmpty) await writeFolderList(folder, entries);
        }
      });

  /// Puts what is in the folders of the downloads but not on the list on it: how many files.
  Future<int> find() async {
    await refresh();
    final String? own = ref.read(configProvider).string('downloadsPath');
    final List<DownloadEntry> found = await findDownloads(
      [for (final d in await _Native.directories()) d.path, ?own],
      {...state.entries.keys},
    );
    if (!ref.mounted) return 0;
    if (found.isNotEmpty) {
      _saveEntries({...state.entries, for (final e in found) e.destination: e});
      await refresh();
    }
    unawaited(_describeFound());
    return found.length;
  }

  /// A file's name says little of its film; the site has the rest.
  Future<void> _describeFound() async {
    final Map<String, Film> unknown = {
      for (final e in state.entries.values)
        if (e.film.link.isEmpty) e.film.id: e.film,
    };
    final api = ref.read(apiProvider);
    for (final Film film in unknown.values) {
      try {
        final FilmList results = await api.search(film.title, 1);
        final FilmCard? card = results.films.where((f) => f.id == film.id).firstOrNull;
        if (card == null) continue;
        final Film page = await api.getFilm(card.link);
        if (!ref.mounted) return;
        _saveEntries({
          for (final MapEntry(:key, value: entry) in state.entries.entries)
            key: entry.film.id == film.id && entry.film.link.isEmpty
                ? describeFound(entry, page)
                : entry,
        });
      } catch (error) {
        // They play without it, and the next search tries again.
        debugPrint('Downloads: $error');
      }
    }
  }

  /// Looks at the files on disk again (one may have been deleted, or its drive removed).
  Future<void> refresh() async {
    final Map<String, int> sizes = {};
    for (final String destination in [...state.entries.keys]) {
      final FileStat stat = await FileStat.stat(destination);
      if (stat.type == FileSystemEntityType.file) sizes[destination] = stat.size;
    }
    if (!ref.mounted) return;
    state = state.copyWith(sizes: sizes, loaded: true);
    // Those of the RN app, and of the versions before the lists.
    _writeFolderLists({
      for (final String folder in {for (final d in sizes.keys) state.entries[d]?.folder ?? ''})
        if (folder.isNotEmpty && !File('$folder/$kFolderListName').existsSync()) folder,
    });
  }

  void _onTasks(Object? event) {
    if (event is! List) return;
    final Map<String, DownloadTask> previous = ref.read(downloadTasksProvider);
    final Map<String, DownloadTask> tasks = {};
    final List<DownloadTask> ended = [];
    final Set<String> listed = {};
    for (final Object? item in event) {
      if (item is! Map) continue;
      final DownloadTask task = DownloadTask.fromMap(item);
      listed.add(task.id);
      if (_dropped.contains(task.id)) continue;
      final bool failed = task.status == DownloadStatus.failed;
      if (task.status == DownloadStatus.done || (failed && task.auxiliary)) {
        ended.add(task);
        continue;
      }
      tasks[task.id] = task;
      if (failed && (previous[task.id]?.isActive ?? false)) {
        Messages.show(downloadErrorMessage(task.error), duration: const Duration(seconds: 4));
      }
    }
    _dropped.removeWhere((id) => !listed.contains(id));
    if (!mapEquals(previous, tasks)) ref.read(downloadTasksProvider.notifier).update(tasks);
    if (ended.isNotEmpty) _onEnded(ended);
  }

  void _onEnded(List<DownloadTask> ended) {
    final Map<String, DownloadEntry> entries = {...state.entries};
    final Map<String, int> sizes = {...state.sizes};
    bool changed = false;
    for (final DownloadTask task in ended) {
      _dropped.add(task.id);
      if (task.status == DownloadStatus.failed) {
        // Neither is listed on the downloads page, so this is the only sign of it.
        final String key = task.id.startsWith('poster-')
            ? 'Poster download failed: {{error}}'
            : 'Subtitles download failed: {{error}}';
        Messages.show(t(key, {'error': downloadErrorMessage(task.error)}));
        continue;
      }
      final DownloadEntry? entry = entries[task.destination];
      if (entry == null) continue;
      entries[task.destination] = entry.copyWith(isPartial: false);
      sizes[task.destination] = task.total;
      changed = true;
    }
    if (changed) {
      state = state.copyWith(sizes: sizes);
      _saveEntries(entries);
    }
    unawaited(_Native.remove(
      [for (final task in ended) task.id],
      files: [for (final task in ended) if (task.status == DownloadStatus.failed) task.destination],
    ));
  }

  String get _userAgent => ref.read(apiProvider).config.userAgent;

  /// Downloads [links] of [film] into a folder of its own, with its poster and subtitles
  /// as the settings say (RN handleDownloadSelect).
  Future<void> download(Film film, List<DownloadLink> links) async {
    final DeviceConfig config = ref.read(configProvider);
    final String? root = config.string('downloadsPath') ??
        (await _Native.directories()).where((d) => d.primary).firstOrNull?.path;
    if (root == null || !await _Native.prepare(root)) {
      Messages.show(t('No access to the downloads folder'), duration: const Duration(seconds: 4));
      return;
    }

    final String filmName = '${normalizeName(film.title)}-${film.id}';
    final String folder = '$root/$filmName';
    final String poster = '$folder/poster.${urlExtension(film.poster, 'jpg')}';

    await refresh();
    final Map<String, DownloadEntry> entries = {...state.entries};
    final List<(DownloadEntry, Map<String, String>)> added = [];
    for (final DownloadLink link in links) {
      // The site's own playlist of the same file.
      final String url = link.stream.url.replaceAll(':hls:manifest.m3u8', '');
      final String name = [
        if (link.seasonId?.isNotEmpty ?? false) 'S${link.seasonId}',
        if (link.episodeId?.isNotEmpty ?? false) 'E${link.episodeId}',
        normalizeName(link.stream.quality),
        filmName,
        // Another voice is another file.
        'v${link.voice.id}',
      ].join('-');

      final Map<String, String> subtitleUrls = {};
      final DownloadEntry entry = DownloadEntry(
        id: newDownloadId(),
        url: url,
        destination: '$folder/$name.${urlExtension(url, 'mp4')}',
        folder: folder,
        film: describeFilm(film, voices: [link.voice], poster: poster),
        quality: link.stream.quality,
        subtitles: [
          if (config.flag('downloadsSaveSubtitles'))
            for (final Subtitle subtitle in link.subtitles)
              if (subtitle.url.isEmpty || subtitle.languageCode.isEmpty)
                subtitle
              else
                () {
                  final String path = '$folder/$name-${normalizeName(subtitle.languageCode)}'
                      '.${urlExtension(subtitle.url, 'vtt')}';
                  subtitleUrls[path] = subtitle.url;
                  return Subtitle(
                    name: subtitle.name,
                    languageCode: subtitle.languageCode,
                    url: path,
                    isDefault: subtitle.isDefault,
                  );
                }(),
        ],
        seasonId: link.seasonId,
        episodeId: link.episodeId,
        voiceId: link.voice.id,
        isPartial: true,
      );

      final DownloadEntry? existing = entries.values.where(entry.isSameVideo).firstOrNull;
      if (existing == null) {
        entries[entry.destination] = entry;
        added.add((entry, subtitleUrls));
        continue;
      }
      if (!existing.isPartial && state.sizes.containsKey(existing.destination)) continue;
      // Half here: goes on with the new link, as the old one may no longer work.
      final DownloadEntry renewed = existing.copyWith(url: url, isPartial: true);
      entries[existing.destination] = renewed;
      added.add((renewed, const {}));
    }
    if (added.isEmpty) {
      Messages.show(t('Already downloaded'));
      return;
    }

    _saveEntries(entries);
    Messages.show(t('Download started'));

    try {
      if (config.flag('downloadsSavePoster') && film.poster.isNotEmpty && !await File(poster).exists()) {
        final String url = ref.read(siteImagesProvider).resolve(film.poster);
        await _enqueue(film, 'poster-${film.id}', url, poster, auxiliary: true);
      }
      for (final (DownloadEntry entry, Map<String, String> subtitles) in added) {
        int index = 0;
        for (final MapEntry(key: path, value: url) in subtitles.entries) {
          await _enqueue(film, '${entry.id}-subtitle-${index++}', url, path, auxiliary: true);
        }
        await _enqueue(film, entry.id, entry.url, entry.destination);
      }
    } on PlatformException catch (error) {
      Messages.error(error.message ?? error.code);
    }
  }

  Future<void> _enqueue(Film film, String id, String url, String destination, {bool auxiliary = false}) =>
      _Native.enqueue(
        id: id,
        url: url,
        destination: destination,
        title: film.title,
        userAgent: _userAgent,
        auxiliary: auxiliary,
      );

  Future<void> pause(DownloadEntry entry) =>
      _Native.channel.invokeMethod<void>('pause', {'id': entry.id});

  /// Goes on after a pause or a failure, from what is on disk. Also for a download the
  /// native list does not have: one left half done by the RN app.
  Future<void> resume(DownloadEntry entry) =>
      _enqueue(entry.film, entry.id, entry.url, entry.destination);

  /// Stops [removed] and deletes their files, and the film's folder with the last of them.
  Future<void> delete(List<DownloadEntry> removed) async {
    final Map<String, DownloadEntry> entries = {...state.entries};
    for (final DownloadEntry entry in removed) {
      entries.remove(entry.destination);
    }
    _saveEntries(entries);

    final Set<String> emptied = {for (final e in removed) e.folder}
      ..removeAll(entries.values.map((e) => e.folder));
    final Set<String> ids = {};
    final Set<String> files = {};
    for (final DownloadEntry entry in removed) {
      ids.add(entry.id);
      files.add(entry.destination);
      for (final (int index, Subtitle subtitle) in entry.subtitles.indexed) {
        ids.add('${entry.id}-subtitle-$index');
        if (subtitle.url.startsWith('/')) files.add(subtitle.url);
      }
      if (emptied.contains(entry.folder)) {
        ids.add('poster-${entry.film.id}');
        if (entry.film.poster.startsWith('/')) files.add(entry.film.poster);
        files.add('${entry.folder}/$kFolderListName');
      }
    }
    // Not to be put back after it was deleted.
    await _folderLists;
    final bool clean = await _Native.remove([...ids], files: [...files], folders: [...emptied]);
    if (!clean) Messages.show(t('Some files could not be deleted'));
  }
}

/// RN getDownloadErrorMessage.
String downloadErrorMessage(String? error) => switch (error) {
      // The signed link has expired or the file is gone: the film has to be opened again
      // for a fresh one.
      'link' => t('Download link is no longer valid'),
      'space' => t('Not enough free space'),
      _ => t('Failed to download the file'),
    };
