import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme.dart';
import 'account_pattern_touch.dart';

/// A colored ring around an avatar and icons of the cinema scattered around it, on a faint glow
/// in the dark theme: orange, or purple with premium. All of it reaches out of the widget, which
/// stays as large as the avatar.
///
/// The icons fly out from behind the avatar when first shown, and the ring makes a turn each time
/// the page is opened. After that they go on moving only with [endless]: a weak TV box is not to
/// draw frames for nothing. In a [PatternTouchArea] the icons make way for a finger.
class AccountPattern extends StatefulWidget {
  const AccountPattern({
    super.key,
    required this.size,
    required this.reach,
    required this.isPremium,
    required this.endless,
    required this.child,
  });

  final double size;

  /// How far the icons may go to either side of the avatar's middle.
  final double reach;
  final bool isPremium;
  final bool endless;
  final Widget child;

  @override
  State<AccountPattern> createState() => _AccountPatternState();
}

class _AccountPatternState extends State<AccountPattern> with TickerProviderStateMixin {
  /// The movement is slow enough to look smooth at this rate, whatever the screen's is. What it
  /// costs is the frames, hardly what is drawn in them.
  static const Duration _step = Duration(milliseconds: 50);

  late final AnimationController _opening =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
  late final AppLifecycleListener _lifecycle;

  /// Seconds of the endless movement so far.
  final ValueNotifier<double> _time = ValueNotifier(0);
  Timer? _timer;
  ValueListenable<TickerModeData>? _shown;
  bool _wasShown = false;
  bool _still = false;
  bool _inFront = true;

  /// The icons come in only once, later openings just turn the ring.
  bool _cameIn = false;

  _IconSheet? _sheet;
  late List<_Icon> _icons;
  late IconSprings _springs;

  /// Runs only while the springs move, at the full rate of the screen: they are fast.
  late final Ticker _springTicker;
  Duration _springTime = Duration.zero;
  ValueListenable<PointerEvent?>? _touches;

  /// The finger the icons make way for.
  int? _pointer;

  @override
  void initState() {
    super.initState();
    _springTicker = createTicker(_onSpringTick);
    _arrange();
    _opening.addStatusListener((status) {
      if (status == AnimationStatus.completed) _cameIn = true;
    });
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _inFront = false;
        _update();
      },
      onShow: () {
        _inFront = true;
        _update();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    final double pixelRatio = MediaQuery.devicePixelRatioOf(context);
    if (_sheet?.pixelRatio != pixelRatio) {
      _sheet?.dispose();
      _sheet = _IconSheet(pixelRatio);
    }
    final ValueListenable<TickerModeData> shown = TickerMode.getValuesNotifier(context);
    if (shown != _shown) {
      _shown?.removeListener(_update);
      _shown = shown..addListener(_update);
    }
    final ValueListenable<PointerEvent?>? touches = PatternTouchArea.maybeOf(context);
    if (touches != _touches) {
      _touches?.removeListener(_onTouch);
      _touches = touches?..addListener(_onTouch);
    }
    _update();
  }

  @override
  void didUpdateWidget(AccountPattern oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.size != oldWidget.size || widget.reach != oldWidget.reach) {
      _letGo();
      _springs.dispose();
      _arrange();
    }
    _update();
  }

  void _arrange() {
    _icons = _Icon.around(widget.size, widget.reach);
    _springs = IconSprings([for (final _Icon icon in _icons) icon.at]);
  }

  void _onTouch() {
    final PointerEvent event = _touches!.value!;
    if (event is PointerDownEvent) {
      if (_pointer != null || !_cameIn || _still) return;
      final Offset at = _fromMiddle(event.position);
      // Not for the buttons below, nor for scrolling them.
      if (at.dy > widget.size * 1.5) return;
      _pointer = event.pointer;
      _springs.press(at);
    } else if (event.pointer != _pointer) {
      return;
    } else if (event is PointerMoveEvent) {
      _springs.finger = _fromMiddle(event.position);
    } else {
      _pointer = null;
      _springs.finger = null;
    }
    if (!_springTicker.isActive) {
      _springTime = Duration.zero;
      unawaited(_springTicker.start());
    }
  }

  Offset _fromMiddle(Offset position) {
    final RenderBox box = context.findRenderObject()! as RenderBox;
    return box.globalToLocal(position) - box.size.center(Offset.zero);
  }

  void _onSpringTick(Duration elapsed) {
    final double seconds = (elapsed - _springTime).inMicroseconds / Duration.microsecondsPerSecond;
    _springTime = elapsed;
    // A frame that came late is not to throw them about.
    if (!_springs.advance(min(seconds, 0.05))) _springTicker.stop();
  }

  void _letGo() {
    _pointer = null;
    _springTicker.stop();
    _springs.reset();
  }

  void _update() {
    final bool isShown = _shown?.value.enabled ?? true;
    if (_still) {
      _opening.value = 1;
    } else if (isShown && !_wasShown) {
      unawaited(_opening.forward(from: 0));
    }
    if (!isShown && _wasShown) _letGo();
    _wasShown = isShown;

    if (widget.endless && isShown && _inFront && !_still) {
      _timer ??= Timer.periodic(_step, (_) => _time.value += _step.inMilliseconds / 1000);
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _shown?.removeListener(_update);
    _touches?.removeListener(_onTouch);
    _springTicker.dispose();
    _springs.dispose();
    _lifecycle.dispose();
    _opening.dispose();
    _sheet?.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: widget.size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // On a layer of its own, so that nothing else is painted along with it.
          RepaintBoundary(
            child: CustomPaint(
              painter: _PatternPainter(
                colors: widget.isPremium ? _PatternColors.premium : _PatternColors.standard,
                // On white it would look like a stain.
                hasGlow: AppColors.palette.isDark,
                sheet: _sheet!,
                icons: _icons,
                springs: _springs,
                reach: widget.reach,
                opening: _opening,
                time: _time,
                cameIn: () => _cameIn,
              ),
            ),
          ),
          RepaintBoundary(child: widget.child),
        ],
      ),
    );
  }
}

class _PatternColors {
  const _PatternColors({required this.ring, required this.icons, required this.glow});

  static const _PatternColors standard = _PatternColors(
    ring: [Color(0xFFFFC247), Color(0xFFFF7A1A), Color(0xFFD9401C), Color(0xFFFF8F2E)],
    icons: (Color(0xFFE8451F), Color(0xFFFF9A1F)),
    glow: [Color(0x29FF6A1A), Color(0x26FF7616), Color(0x24E0401F)],
  );
  static const _PatternColors premium = _PatternColors(
    ring: [Color(0xFFE6B8FA), Color(0xFFA768DB), Color(0xFF5B359A), Color(0xFFB478E0)],
    icons: (Color(0xFF7A4BD0), Color(0xFFC06BE0)),
    glow: [Color(0x388A4BD8), Color(0x24B266E0), Color(0x305A46D0)],
  );

  /// Evenly around the ring.
  final List<Color> ring;

  /// Of the icons on the left and on the right, those between are in between.
  final (Color, Color) icons;
  final List<Color> glow;
}

/// The icons in white, side by side in one picture: they are drawn from it all at once, and it
/// can be moved by less than a pixel without a tremble, unlike text.
class _IconSheet {
  _IconSheet(this.pixelRatio) {
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder);
    for (final (int i, IconData icon) in icons.indexed) {
      final TextPainter painter = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            fontSize: iconSize,
            height: 1,
            color: const Color(0xFFFFFFFF),
          ),
        ),
      )..layout();
      painter
        ..paint(canvas, sourceOf(i).center - Offset(painter.width / 2, painter.height / 2))
        ..dispose();
    }
    final ui.Picture picture = recorder.endRecording();
    image = picture.toImageSync((icons.length * _cell).ceil(), _cell.ceil());
    picture.dispose();
  }

  static const List<IconData> icons = [
    LucideIcons.clapperboard,
    LucideIcons.popcorn,
    LucideIcons.star,
    LucideIcons.film,
    LucideIcons.ticket,
    LucideIcons.heart,
    LucideIcons.drama,
    LucideIcons.play,
    LucideIcons.tv,
    LucideIcons.video,
    LucideIcons.sparkles,
    LucideIcons.projector,
  ];

  /// The largest an icon is drawn.
  static const double _largest = 28;

  final double pixelRatio;
  late final ui.Image image;

  /// In pixels of the picture.
  double get iconSize => (_largest * pixelRatio).roundToDouble();
  double get _cell => iconSize + 4;

  Rect sourceOf(int icon) => Rect.fromLTWH(icon * _cell, 0, _cell, _cell);

  void dispose() => image.dispose();
}

/// One of the icons around the avatar.
class _Icon {
  const _Icon({
    required this.icon,
    required this.at,
    required this.size,
    required this.opacity,
    required this.tilt,
    required this.delay,
    required this.phase,
  });

  /// Rings of them, fainter and smaller the further they are; none where the name is.
  static List<_Icon> around(double avatar, double reach) {
    final double scale = sqrt(avatar / 64);
    final double across = min(reach - 12 * scale, avatar * 3.1);
    final double down = min(avatar * 2.4, across * 0.85);
    const rings = [
      (radius: 0.47, count: 8, size: 22.0, opacity: 0.8, turn: 0.4),
      (radius: 0.73, count: 10, size: 19.0, opacity: 0.5, turn: 0.0),
      (radius: 1.0, count: 12, size: 16.0, opacity: 0.28, turn: 0.26),
    ];
    final List<_Icon> icons = [];
    int n = 0;
    for (final (int ring, r) in rings.indexed) {
      for (int i = 0; i < r.count; i++) {
        n++;
        final double angle = 2 * pi * (i + r.turn) / r.count;
        final Offset at = Offset(cos(angle) * across, sin(angle) * down) * r.radius;
        final bool isOnName = at.dy > avatar * 0.4 && at.dx.abs() < avatar * 1.15;
        if (isOnName || at.dy > avatar * 1.35) continue;
        icons.add(_Icon(
          icon: (n * 5 + 1) % _IconSheet.icons.length,
          at: at,
          size: r.size * scale,
          opacity: r.opacity,
          tilt: sin(n * 2.3) * 0.35,
          delay: ring * 0.12 + (n * 7 % 5) * 0.03,
          phase: n * 1.7,
        ));
      }
    }
    return icons;
  }

  final int icon;
  final Offset at;
  final double size;
  final double opacity;
  final double tilt;

  /// When it sets off, as a part of the opening.
  final double delay;
  final double phase;

  RSTransform transform(_IconSheet sheet, double opening, double time, Offset shift) {
    final double way = ((opening - delay) / 0.55).clamp(0, 1);
    final double out = Curves.easeOutBack.transform(way);
    final double sway = time * 2 * pi / (5 + phase % 3) + phase;
    final Offset center = at * out + shift + Offset(cos(sway * 0.7) * 2, sin(sway) * 3);
    final double half = sheet.sourceOf(0).width / 2;
    return RSTransform.fromComponents(
      rotation: tilt + sin(sway * 0.8) * 0.08 - (1 - way) * 1.5 + shift.dx * 0.015,
      scale: size / sheet.iconSize * Curves.easeOut.transform(way) * (1 + shift.distance * 0.008),
      anchorX: half,
      anchorY: half,
      translateX: center.dx,
      translateY: center.dy,
    );
  }
}

/// A spot of the glow, in sizes of the avatar: where it is from the middle, how far it drifts
/// around that place and how large it is.
class _Spot {
  const _Spot(this.center, this.drift, this.radius, this.seconds, this.phase);

  final Offset center;
  final Offset drift;
  final double radius;

  /// How long its way takes sideways; up and down it is longer, so that it does not repeat.
  final double seconds;
  final double phase;

  Offset at(double time) {
    final double angle = time * 2 * pi / seconds + phase;
    return center + Offset(drift.dx * sin(angle), drift.dy * cos(angle * 0.73));
  }
}

class _PatternPainter extends CustomPainter {
  _PatternPainter({
    required this.colors,
    required this.hasGlow,
    required this.sheet,
    required this.icons,
    required this.springs,
    required this.reach,
    required this.opening,
    required this.time,
    required this.cameIn,
  })  : _ring = Paint()
          ..style = PaintingStyle.stroke
          ..shader = ui.Gradient.sweep(
            Offset.zero,
            [...colors.ring, colors.ring.first],
            [for (int i = 0; i <= colors.ring.length; i++) i / colors.ring.length],
          ),
        _glow = [
          if (hasGlow)
            for (final Color color in colors.glow) Paint()..shader = _spotShader(color),
        ],
        _sources = [for (final _Icon icon in icons) sheet.sourceOf(icon.icon)],
        _iconColors = [
          for (final _Icon icon in icons)
            Color.lerp(colors.icons.$1, colors.icons.$2, (icon.at.dx / reach + 1) / 2)!
                .withValues(alpha: icon.opacity),
        ],
        super(repaint: Listenable.merge([opening, time, springs]));

  static const List<_Spot> _spots = [
    _Spot(Offset(0, 0.05), Offset(0.3, 0.15), 2.3, 13, 0),
    _Spot(Offset(0.5, -0.1), Offset(0.6, 0.25), 1.9, 17, 2),
    _Spot(Offset(-0.45, 0.15), Offset(0.5, 0.25), 1.75, 21, 3.6),
  ];
  static const double _turnSeconds = 8;
  static final Paint _iconPaint = Paint()..filterQuality = FilterQuality.medium;

  final _PatternColors colors;
  final bool hasGlow;
  final _IconSheet sheet;
  final List<_Icon> icons;
  final IconSprings springs;
  final double reach;
  final Animation<double> opening;
  final ValueListenable<double> time;
  final bool Function() cameIn;

  // Made once: only moved about from frame to frame.
  final Paint _ring;
  final List<Paint> _glow;
  final List<Rect> _sources;
  final List<Color> _iconColors;

  /// Fades like a blur does. An even fade has a bright middle and an edge that is seen.
  static ui.Shader _spotShader(Color color) {
    const int steps = 12;
    double falloff(double x) => (exp(-4.5 * x * x) - exp(-4.5)) / (1 - exp(-4.5));
    return ui.Gradient.radial(
      Offset.zero,
      1,
      [for (int i = 0; i <= steps; i++) color.withValues(alpha: color.a * falloff(i / steps))],
      [for (int i = 0; i <= steps; i++) i / steps],
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double opened = Curves.easeOutCubic.transform(opening.value);
    final double presence = cameIn() ? 1 : opened;
    if (presence == 0) return;
    final double avatar = size.shortestSide;
    canvas.translate(size.width / 2, size.height / 2);

    for (final (int i, Paint paint) in _glow.indexed) {
      final Offset at = _spots[i].at(time.value) * avatar;
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        // It grows out of the avatar.
        ..scale(_spots[i].radius * avatar * presence)
        ..drawCircle(Offset.zero, 1, paint)
        ..restore();
    }

    final double cameOut = cameIn() ? 1 : opening.value;
    canvas.drawAtlas(
      sheet.image,
      [
        for (final (int i, _Icon icon) in icons.indexed)
          icon.transform(sheet, cameOut, time.value, springs.shiftOf(i)),
      ],
      _sources,
      _iconColors,
      BlendMode.modulate,
      null,
      _iconPaint,
    );

    final double width = max(2.5, avatar / 28);
    _ring.strokeWidth = width * presence;
    canvas
      ..rotate((time.value / _turnSeconds + opened) * 2 * pi - pi / 2)
      ..drawCircle(Offset.zero, avatar / 2 + width * 1.7, _ring);
  }

  @override
  bool shouldRepaint(_PatternPainter oldDelegate) =>
      colors != oldDelegate.colors ||
      hasGlow != oldDelegate.hasGlow ||
      sheet != oldDelegate.sheet ||
      icons != oldDelegate.icons ||
      reach != oldDelegate.reach;
}
