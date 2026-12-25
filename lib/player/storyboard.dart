import 'package:flutter/painting.dart';

/// One preview frame: a [tile] of the sprite sheet at [image], for a span of the video.
class StoryboardFrame {
  const StoryboardFrame({
    required this.start,
    required this.end,
    required this.image,
    required this.tile,
  });

  /// Milliseconds.
  final int start;
  final int end;

  final String image;

  /// In the sheet's pixels; null when the image is a single frame.
  final Rect? tile;
}

/// The preview frames of a video (RN util/VttParser + PlayerStoryboard): a WebVTT file
/// whose cues name a tile of a sprite sheet each (`sheet.jpg#xywh=0,0,160,90`).
class Storyboard {
  const Storyboard(this.frames);

  /// Reads [vtt], loaded from [url]. Lenient, as the files are: timings may lack their
  /// fraction or hours, and cues need no blank line between them.
  factory Storyboard.parse(String vtt, String url) {
    final Uri base = Uri.parse(url);
    final List<StoryboardFrame> frames = [];
    (int, int)? span;
    for (final String raw in vtt.split('\n')) {
      final String line = raw.trim();
      final RegExpMatch? timing = _timing.firstMatch(line);
      if (timing != null) {
        span = (_time(timing.group(1)!), _time(timing.group(2)!));
        continue;
      }
      if (span == null || line.isEmpty) continue;
      final (int start, int end) = span;
      span = null;
      final int hash = line.indexOf('#');
      final RegExpMatch? tile = hash < 0 ? null : _xywh.firstMatch(line.substring(hash));
      double part(int group) => double.parse(tile!.group(group)!);
      frames.add(StoryboardFrame(
        start: start,
        end: end,
        image: base.resolve(hash < 0 ? line : line.substring(0, hash)).toString(),
        tile: tile == null ? null : Rect.fromLTWH(part(1), part(2), part(3), part(4)),
      ));
    }
    return Storyboard(frames);
  }

  static final RegExp _timing = RegExp(r'^([\d:.,]+)\s+-->\s+([\d:.,]+)');
  static final RegExp _xywh = RegExp(r'xywh=(\d+),(\d+),(\d+),(\d+)');

  /// `[hh:]mm:ss[.fff]` in milliseconds.
  static int _time(String value) {
    double seconds = 0;
    for (final String part in value.replaceAll(',', '.').split(':')) {
      seconds = seconds * 60 + (double.tryParse(part) ?? 0);
    }
    return (seconds * 1000).round();
  }

  /// In the order of the video.
  final List<StoryboardFrame> frames;

  /// The index of the frame shown at [position] (milliseconds): the last one started by
  /// then, so a gap between cues keeps the frame before it. -1 when there are none.
  int indexAt(int position) {
    if (frames.isEmpty) return -1;
    int low = 0;
    int high = frames.length - 1;
    while (low < high) {
      final int middle = (low + high + 1) >> 1;
      if (frames[middle].start <= position) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return low;
  }

  StoryboardFrame? operator [](int index) =>
      index < 0 || index >= frames.length ? null : frames[index];
}
