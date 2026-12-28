import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/player/storyboard.dart';

void main() {
  const String url = 'https://site.net/ajax/tiles/1/list.vtt?x=1';

  test('reads tiles, relative and absolute images, loose timings', () {
    final Storyboard s = Storyboard.parse(
      'WEBVTT\r\n\r\n1\r\n00:00:00.000 --> 00:00:10.000\r\nhttps://cdn.net/a.jpg#xywh=0,0,160,90\r\n\r\n'
      '00:10 --> 00:20\na.jpg#xywh=160,0,160,90\n01:00:00 --> 01:00:10\n//cdn.net/b.jpg\n',
      url,
    );
    expect(s.frames.length, 3);
    expect(s[0]!.image, 'https://cdn.net/a.jpg');
    expect(s[1]!.image, 'https://site.net/ajax/tiles/1/a.jpg');
    expect(s[1]!.tile, const Rect.fromLTWH(160, 0, 160, 90));
    expect((s[1]!.start, s[1]!.end), (10000, 20000));
    expect(s[2]!.image, 'https://cdn.net/b.jpg');
    expect(s[2]!.tile, isNull);
    expect(s[2]!.start, 3600000);
  });

  test('finds the frame at a position', () {
    final Storyboard s = Storyboard.parse(
      'WEBVTT\n\n00:00.000 --> 00:10.000\na.jpg\n\n00:10.000 --> 00:20.000\nb.jpg\n\n00:30.000 --> 00:40.000\nc.jpg\n',
      url,
    );
    expect(s.indexAt(0), 0);
    expect(s.indexAt(9999), 0);
    expect(s.indexAt(10000), 1);
    expect(s.indexAt(25000), 1); // a gap keeps the frame before it
    expect(s.indexAt(99000), 2);
    expect(const Storyboard([]).indexAt(5), -1);
    expect(s[-1], isNull);
    expect(s[3], isNull);
  });
}
