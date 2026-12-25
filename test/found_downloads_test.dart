import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/api/models.dart';
import 'package:lumen/downloads/download_models.dart';
import 'package:lumen/downloads/found_downloads.dart';

import 'fakes.dart';

List<int> _box(String type, int size) =>
    [...(ByteData(4)..setUint32(0, size)).buffer.asUint8List(), ...type.codeUnits, ...List.filled(size - 8, 0)];

final List<int> _whole = [..._box('ftyp', 24), ..._box('moov', 40), ..._box('mdat', 100)];

void main() {
  late Directory root;
  late String base;

  setUp(() {
    root = Directory.systemTemp.createTempSync('lumen');
    base = root.path.replaceAll(r'\', '/');
  });
  tearDown(() => root.deleteSync(recursive: true));

  void put(String path, List<int> bytes) => File('$base/$path')
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes);

  // Paths on Windows come back with its own separator.
  Future<List<DownloadEntry>> find([Set<String> known = const {}]) async => findDownloads([base], known);

  test('files of the old app are told by their names', () async {
    const String folder = 'Кто-это-он-31432';
    put('$folder/S1-E2-1080p Ultra-$folder.mp4', _whole);
    put('$folder/S1-E2-1080p Ultra-$folder-ru.vtt', [1]);
    put('$folder/S1-E3-720p-$folder-v56.mp4', _whole);
    put('$folder/S1-E4-720p-$folder.mp4', _whole.sublist(0, 90));
    put('$folder/poster.jpg', [1]);
    put('$folder/holiday.mp4', _whole);
    put('Photos/S1-E1-720p-x.mp4', _whole);

    final List<DownloadEntry> found = await find();
    expect(found.map((e) => e.label), ['S1 E2 1080p Ultra', 'S1 E3 720p']);
    final DownloadEntry first = found.first;
    expect(first.film.id, '31432');
    expect(first.film.title, 'Кто это он');
    expect(first.film.hasSeasons, isTrue);
    expect(first.film.poster, endsWith('$folder/poster.jpg'));
    expect(first.subtitles.single.name, 'Русский');
    expect(found.last.voiceId, '56');
    expect(found.every((e) => !e.isPartial), isTrue);

    // Both show up as one film that can be played.
    final DownloadedFilm film =
        groupDownloads(found, {for (final e in found) e.destination: 1}).single;
    expect(film.isPlayable, isTrue);
    expect(film.film.voices, hasLength(2));

    expect(await find({for (final e in found) e.destination}), isEmpty);
  });

  test('the list in the folder has everything, wherever the folder is now', () async {
    const String name = 'Film-7';
    const String old = '/storage/old/Download/$name';
    DownloadEntry entry(String file, {bool isPartial = false}) => DownloadEntry(
          id: file,
          url: 'https://cdn/$file',
          destination: '$old/$file',
          folder: old,
          film: testFilm('7', voices: [testVoice('56')], poster: '$old/poster.jpg'),
          quality: '720p',
          seasonId: '1',
          episodeId: '1',
          voiceId: '56',
          isPartial: isPartial,
        );
    put('$name/a.mp4', _whole);
    put('$name/b.mp4', _whole.sublist(0, 90));
    // It ended while the list could not be written.
    put('$name/c.mp4', _whole);
    await writeFolderList('$base/$name', [
      entry('a.mp4'),
      entry('b.mp4', isPartial: true),
      entry('c.mp4', isPartial: true),
      entry('gone.mp4'),
    ]);

    final List<DownloadEntry> found = await find();
    expect(found.map((e) => e.id), ['a.mp4', 'b.mp4', 'c.mp4']);
    expect(found.map((e) => e.isPartial), [false, true, false]);
    expect(found.first.film.title, 'Film 7');
    expect(found.first.film.voices.single.title, 'Voice 56');
    expect(found.first.film.poster, isNot(startsWith('/storage/old')));
    expect(File(found.first.destination).existsSync(), isTrue);
  });

  test('a broken list is as good as none', () async {
    put('Film-7/lumen.json', 'junk'.codeUnits);
    put('Film-7/720p-Film-7.mp4', _whole);
    final DownloadEntry entry = (await find()).single;
    expect(entry.label, '720p');
    expect(entry.film.type, FilmType.film);
    expect(entry.film.hasSeasons, isFalse);
  });

  test('the site tells the rest of a film', () {
    final Film page = testFilm('7', voices: [testVoice('56')], poster: 'https://poster');
    DownloadEntry named(String file) => entryFromName(
        folder: '/d/Film-7', file: file, files: const [], title: 'Film', filmId: '7', poster: '')!;
    final DownloadEntry only = describeFound(named('S1-E1-720p-Film-7.mp4'), page);
    expect(only.voiceId, '56');
    expect(only.film.link, page.link);
    expect(only.film.poster, 'https://poster');

    final Film two = testFilm('7', voices: [testVoice('56'), testVoice('9')]);
    expect(describeFound(named('S1-E1-720p-Film-7.mp4'), two).voiceId, isNull);
    expect(describeFound(named('S1-E1-720p-Film-7-v9.mp4'), two).film.voices.single.title, 'Voice 9');
  });

  test('a video that is not all there', () async {
    put('v', _whole);
    expect(await isWholeVideo(File('$base/v')), isTrue);
    put('v', _whole.sublist(0, 160));
    expect(await isWholeVideo(File('$base/v')), isFalse);
    put('v', _whole.sublist(0, 24));
    expect(await isWholeVideo(File('$base/v')), isFalse);
    put('v', const []);
    expect(await isWholeVideo(File('$base/v')), isFalse);
    put('v', List.filled(50, 7));
    expect(await isWholeVideo(File('$base/v')), isNull);
  });
}
