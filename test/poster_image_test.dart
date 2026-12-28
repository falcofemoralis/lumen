import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:file/local.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/theme.dart';
import 'package:lumen/widgets/poster_image.dart';
import 'package:material_ui/material_ui.dart';

/// Has every picture on the disk: a white one.
class _Cache extends Fake implements BaseCacheManager {
  _Cache(this.file);

  final File file;

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) async* {
    yield FileInfo(
      const LocalFileSystem().file(file.path),
      FileSource.Cache,
      DateTime(2100),
      url,
    );
  }
}

void main() {
  testWidgets('a poster comes in over the grey, the page never shows through', (tester) async {
    final Directory directory = Directory.systemTemp.createTempSync('poster');
    addTearDown(() => directory.deleteSync(recursive: true));
    await tester.runAsync(() async {
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xFFFFFFFF), BlendMode.src);
      final ui.Image image = await recorder.endRecording().toImage(8, 8);
      final ByteData data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      File('${directory.path}/a.png').writeAsBytesSync(data.buffer.asUint8List());
    });
    CachedNetworkImageProvider.defaultCacheManager = _Cache(File('${directory.path}/a.png'));

    final GlobalKey key = GlobalKey();
    await tester.pumpWidget(MaterialApp(
      home: ColoredBox(
        color: const Color(0xFF000000),
        child: Center(
          child: RepaintBoundary(
            key: key,
            child: const PosterImage(url: 'https://poster/a.png', width: 40, height: 60),
          ),
        ),
      ),
    ));

    /// How light the middle of the poster is; the page behind counts as black.
    Future<int> lightness() async => (await tester.runAsync(() async {
          final RenderRepaintBoundary boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final ui.Image image = await boundary.toImage();
          final Uint8List bytes = (await image.toByteData())!.buffer.asUint8List();
          return bytes[(30 * 40 + 20) * 4];
        }))!;

    final int grey = (AppColors.thumbnail.r * 255).round();
    final List<int> seen = [await lightness()];
    for (int i = 0; i < 100 && seen.last < 255; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 10));
      seen.add(await lightness());
    }
    expect(seen.first, grey);
    expect(seen.last, 255);
    expect(seen.where((l) => l > grey && l < 255), isNotEmpty, reason: 'it fades in');
    for (int i = 1; i < seen.length; i++) {
      expect(seen[i], greaterThanOrEqualTo(seen[i - 1]), reason: '$seen');
    }
  });
}
