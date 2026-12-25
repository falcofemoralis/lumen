import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../downloads/downloads.dart';

const MethodChannel _channel = MethodChannel('lumen/documents');

/// There is no system file picker: Android TV comes without one.
class NoFilePicker implements Exception {
  const NoFilePicker();
}

Future<String?> _pick(String method, [Object? arguments]) async {
  try {
    return await _channel.invokeMethod<String>(method, arguments);
  } on PlatformException catch (error) {
    if (error.code == 'unavailable') throw const NoFilePicker();
    throw Exception(error.message ?? error.code);
  }
}

/// The user picks where to save; the name it was saved under, null when they backed out.
Future<String?> createDocument(String name, String text) => _pick('create', {'name': name, 'text': text});

/// The text of a file the user picks, null when they backed out.
Future<String?> openDocument() => _pick('open');

/// Without a picker backups go to the Downloads folder: the path of the file saved.
Future<String> saveToFolder(String name, String text, List<DownloadDirectory> directories) async {
  final List<String> folders = [
    for (final d in directories) if (d.primary) d.path,
    // The app's own one needs no permission.
    ...await _ownFolders(),
  ];
  for (final String folder in folders) {
    if (!await prepareFolder(folder)) continue;
    final File file = File('$folder/$name');
    await file.writeAsString(text, flush: true);
    return file.path;
  }
  throw const FileSystemException('No folder to write to');
}

/// The folders [findBackups] looks in. Android 11 and newer hide the files other apps (and
/// other installs of this one) put into Downloads, so the app's own folder is the one to
/// copy a backup from another device to.
Future<List<String>> backupFolders(List<DownloadDirectory> directories) async =>
    {for (final d in directories) d.path, ...await _ownFolders()}.toList();

Future<List<String>> _ownFolders() async =>
    [for (final Directory d in await getExternalStorageDirectories() ?? const <Directory>[]) d.path];

/// The backups in [folders], the newest first.
Future<List<File>> findBackups(List<String> folders) async {
  final Map<File, DateTime> found = {};
  for (final String folder in folders) {
    // Only needed (and only asks) on Android 10 and older.
    if (!await prepareFolder(folder)) continue;
    try {
      await for (final FileSystemEntity entity in Directory(folder).list()) {
        final String name = entity.uri.pathSegments.lastOrNull ?? '';
        if (entity is File && name.startsWith('lumen-backup') && name.endsWith('.json')) {
          found[entity] = await entity.lastModified();
        }
      }
    } on FileSystemException catch (_) {
      // Unplugged, or not for this app to read.
    }
  }
  return found.keys.toList()..sort((a, b) => found[b]!.compareTo(found[a]!));
}
