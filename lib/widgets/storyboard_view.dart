import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';

import '../player/storyboard.dart';

/// RN PlayerStoryboard.config.
const double _scale = 1.5;

/// On a phone, between that and the frames' own size.
const double kPhoneStoryboardScale = 1.25;
const double _sideScale = 0.75;
const double _gap = 6;
const int _sideFrames = 2;
const Size _defaultTile = Size(150, 75);

/// The preview frame at [position] and, with [adjacent], the two before and after it,
/// drawn smaller. As wide as the space allows, at most [scale] times the frames' own size.
class StoryboardView extends StatelessWidget {
  const StoryboardView({
    super.key,
    required this.storyboard,
    required this.position,
    required this.adjacent,
    this.scale = _scale,
  });

  final Storyboard storyboard;

  /// Milliseconds.
  final int position;
  final bool adjacent;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final int index = storyboard.indexAt(position);
    final StoryboardFrame? current = storyboard[index];
    if (current == null) return const SizedBox.shrink();
    final Size tile = current.tile?.size ?? _defaultTile;

    if (!adjacent) return _Frame(frame: current, size: tile * scale);

    return LayoutBuilder(
      builder: (context, constraints) {
        const double gaps = _gap * _sideFrames * 2;
        final double fitting = math.min(
          scale,
          (constraints.maxWidth - gaps) / (tile.width * (1 + _sideFrames * 2 * _sideScale)),
        );
        return Row(
          mainAxisSize: MainAxisSize.min,
          spacing: _gap,
          children: [
            // Past either end of the video there is no frame, but its place is kept, so the
            // current one stays in the middle.
            for (int offset = -_sideFrames; offset <= _sideFrames; offset++)
              _Frame(
                frame: storyboard[index + offset],
                size: tile * (offset == 0 ? fitting : fitting * _sideScale),
              ),
          ],
        );
      },
    );
  }
}

/// One tile cut out of its sheet. While another sheet loads, the last frame stays.
class _Frame extends StatefulWidget {
  const _Frame({required this.frame, required this.size});

  final StoryboardFrame? frame;
  final Size size;

  @override
  State<_Frame> createState() => _FrameState();
}

class _FrameState extends State<_Frame> {
  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener(
    _onImage,
    onError: (_, _) {},
  );

  /// What is loading or loaded, and what is drawn.
  String? _url;
  ImageInfo? _image;
  String? _imageUrl;
  Rect? _tile;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(_Frame old) {
    super.didUpdateWidget(old);
    _resolve();
  }

  void _resolve() {
    final String? url = widget.frame?.image;
    if (url == _url) {
      if (url == _imageUrl) _tile = widget.frame?.tile;
      return;
    }
    _url = url;
    _stream?.removeListener(_listener);
    _stream = null;
    if (url == null) return;
    // Calls back at once (inside this call) when the sheet is still in memory.
    _stream = CachedNetworkImageProvider(url).resolve(createLocalImageConfiguration(context))
      ..addListener(_listener);
  }

  void _onImage(ImageInfo image, bool synchronous) {
    void apply() {
      _image?.dispose();
      _image = image;
      _imageUrl = _url;
      _tile = widget.frame?.tile;
    }

    // Synchronous calls come from within a build phase, which this widget is part of.
    synchronous ? apply() : setState(apply);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.frame == null) return SizedBox.fromSize(size: widget.size);
    return ColoredBox(
      color: const Color(0xFF000000),
      child: CustomPaint(size: widget.size, painter: _TilePainter(_image, _tile)),
    );
  }
}

class _TilePainter extends CustomPainter {
  const _TilePainter(this.image, this.tile);

  final ImageInfo? image;
  final Rect? tile;

  @override
  void paint(Canvas canvas, Size size) {
    final ImageInfo? image = this.image;
    if (image == null) return;
    final Rect whole =
        Offset.zero & Size(image.image.width.toDouble(), image.image.height.toDouble());
    canvas.drawImageRect(
      image.image,
      tile ?? whole,
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(_TilePainter old) => old.image != image || old.tile != tile;
}
