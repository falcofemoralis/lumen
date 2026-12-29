import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show DisplayFeature, DisplayFeatureType;

import 'package:flutter/gestures.dart' show kDoubleTapSlop, kDoubleTapTimeout;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/config.dart';
import '../core/i18n.dart';
import '../theme.dart';
import '../widgets/press_ripple.dart';
import '../widgets/storyboard_view.dart';
import 'native_player.dart';
import 'player_utils.dart';
import 'storyboard.dart';

const Duration _fade = Duration(milliseconds: 150);

/// How long the seconds of a double tap stay (RN DOUBLE_TAP_ANIMATION).
const Duration _rewindShown = Duration(seconds: 2);

/// How long a level stays after the finger lifts (RN SLIDE_INDICATOR_TIMEOUT).
const Duration _levelShown = Duration(milliseconds: 600);

/// The part of the screen's height that crosses a whole level, at the step of 1.
const double _slideRange = 0.75;

/// A level is set on the device in this many steps, not on every pixel.
const int _slideSteps = 50;

/// A slide that also went this far sideways is not one.
const double _slideSideways = 20;

/// Where Android's own swipes for the status and navigation bars begin.
const double _systemEdge = 24;

/// How far from its edge of the screen a bar of controls reaches, with a bit to spare.
const double _barReach = 130;

/// RN `modal`.
const Color _dim = Color(0x99000000);
const TextStyle _text = TextStyle(fontSize: 14, color: AppColors.textOnContrast);
const TextStyle _boldText =
    TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textOnContrast);

/// A button of the player's rows.
class PhonePlayerAction {
  const PhonePlayerAction(this.icon, this.onTap);

  final IconData icon;
  final VoidCallback onTap;
}

/// What a phone shows over the video, and what it does when touched (RN Player.component):
///
/// * a tap shows or hides the controls, at once;
/// * a double tap on a side winds the film there;
/// * holding plays faster while held;
/// * sliding up and down changes the volume and the brightness (both are settings).
///
/// The lock leaves only the button that takes it off.
class PhonePlayerControls extends ConsumerStatefulWidget {
  const PhonePlayerControls({
    super.key,
    required this.player,
    required this.scrub,
    required this.visible,
    required this.locked,
    required this.isLoading,
    required this.title,
    required this.lines,
    required this.quality,
    required this.speed,
    required this.storyboard,
    required this.hasEpisodes,
    required this.topActions,
    required this.bottomActions,
    required this.onToggle,
    required this.onInteraction,
    required this.onBack,
    required this.onLock,
    required this.onPlayPause,
    required this.onRewind,
    required this.onEpisode,
  });

  final NativePlayer player;

  /// Milliseconds the bar is dragged to, null while it is not.
  final ValueNotifier<int?> scrub;
  final bool visible;
  final bool locked;
  final bool Function(PlayerStatus status) isLoading;

  final String title;

  /// Under the title: the episode, its name, the year and so on.
  final List<Widget> lines;
  final String quality;
  final double speed;
  final Storyboard? storyboard;
  final bool hasEpisodes;
  final List<PhonePlayerAction> topActions;
  final List<PhonePlayerAction> bottomActions;

  /// Shows the controls, or hides them.
  final ValueChanged<bool> onToggle;

  /// Something was touched: the controls stay for a while longer.
  final VoidCallback onInteraction;
  final VoidCallback onBack;
  final VoidCallback onLock;
  final VoidCallback onPlayPause;

  /// -1 back, 1 forward.
  final ValueChanged<int> onRewind;
  final ValueChanged<int> onEpisode;

  @override
  ConsumerState<PhonePlayerControls> createState() => _PhonePlayerControlsState();
}

class _PhonePlayerControlsState extends ConsumerState<PhonePlayerControls> {
  DeviceConfig get _config => ref.read(configProvider);

  // ---------------------------------------------------------------- taps

  /// Where the finger last came down.
  Offset _downAt = Offset.zero;

  /// Runs while another tap would make a double one. A tap acts at once instead of waiting
  /// for it to pass (GestureDetector.onDoubleTap would make it wait), so the controls may
  /// show for a moment before the film is wound.
  Timer? _secondTapTimer;
  Offset _firstTapAt = Offset.zero;
  bool _isSecondTap = false;

  bool get _awaitsSecondTap => _secondTapTimer?.isActive ?? false;

  /// The way of the last double tap; its seconds add up while they are shown.
  int _rewindDirection = 0;
  int _rewindSeconds = 0;
  bool _rewindVisible = false;
  Timer? _rewindTimer;

  void _onPointerDown(PointerDownEvent event) {
    _downAt = event.position;
    _isSecondTap =
        _awaitsSecondTap && (_downAt - _firstTapAt).distance <= kDoubleTapSlop;
  }

  void _onTap() {
    _secondTapTimer?.cancel();
    if (_isSecondTap) {
      _isSecondTap = false;
      _onDoubleTap();
      return;
    }
    _firstTapAt = _downAt;
    // Rebuilt after it: until then the controls it showed cannot be touched.
    setState(() => _secondTapTimer = Timer(kDoubleTapTimeout, () => setState(() {})));
    // While winding, a tap is the first of the next two.
    if (!_rewindVisible) widget.onToggle(!widget.visible);
  }

  void _onDoubleTap() {
    if (widget.locked) return;
    final int direction = _downAt.dx < MediaQuery.sizeOf(context).width / 2 ? -1 : 1;
    final int seconds = _config.integer(
      direction < 0 ? 'playerBackwardRewindSeconds' : 'playerRewindSeconds',
    );
    widget.onRewind(direction);
    widget.onToggle(false);
    setState(() {
      _rewindSeconds =
          _rewindVisible && _rewindDirection == direction ? _rewindSeconds + seconds : seconds;
      _rewindDirection = direction;
      _rewindVisible = true;
    });
    _rewindTimer?.cancel();
    _rewindTimer = Timer(_rewindShown, () => setState(() => _rewindVisible = false));
  }

  // ---------------------------------------------------------------- hold

  bool _fast = false;

  void _startFast() {
    if (widget.visible || widget.locked || !widget.player.status.value.isPlaying) return;
    HapticFeedback.vibrate();
    widget.player.setSpeed(_config.number('playerLongPressSpeed'));
    setState(() => _fast = true);
  }

  void _stopFast() {
    if (!_fast) return;
    widget.player.setSpeed(widget.speed);
    setState(() => _fast = false);
  }

  // ---------------------------------------------------------------- slides

  final ValueNotifier<double> _level = ValueNotifier(0);
  bool _isVolume = true;
  bool _levelOnLeft = true;
  bool _levelVisible = false;
  Timer? _levelTimer;

  bool _sliding = false;

  /// How far the finger went, and the level it set out from: null until the device tells.
  double _slideTravel = 0;
  double? _slideFrom;
  int _slideStep = -1;

  /// The brightness belongs to the app's window, not to this screen.
  bool _brightnessChanged = false;

  @override
  void initState() {
    super.initState();
    final double? saved = (_config['playerSavedBrightness'] as num?)?.toDouble();
    if (_config.flag('playerBrightnessGesture') &&
        _config.flag('playerSaveBrightness') &&
        saved != null) {
      _setBrightness(saved);
    }
  }

  @override
  void dispose() {
    _secondTapTimer?.cancel();
    _rewindTimer?.cancel();
    _levelTimer?.cancel();
    _level.dispose();
    if (_brightnessChanged) NativePlayer.setBrightness(null);
    super.dispose();
  }

  void _setBrightness(double value) {
    _brightnessChanged = true;
    NativePlayer.setBrightness(value);
  }

  void _startSlide(DragStartDetails details) {
    final Size size = MediaQuery.sizeOf(context);
    final Offset moved = details.globalPosition - _downAt;
    if (moved.dx.abs() > _slideSideways && moved.dx.abs() > moved.dy.abs()) return;
    if (_downAt.dy < _systemEdge || _downAt.dy > size.height - _systemEdge) return;

    final bool volume = _config.flag('playerVolumeGesture');
    final bool brightness = _config.flag('playerBrightnessGesture');
    final bool right = _downAt.dx >= size.width / 2;
    // One gesture alone owns the whole width.
    _isVolume =
        volume && brightness ? right != _config.flag('playerSwapGestureSides') : volume;
    _sliding = true;
    _slideTravel = 0;
    _slideStep = -1;
    _slideFrom = null;
    unawaited(_readLevel());
    _levelTimer?.cancel();
    // Shown once the level is known. On the other side: the hand would cover it.
    _levelOnLeft = right;
  }

  Future<void> _readLevel() async {
    final double level = await (_isVolume ? NativePlayer.volume() : NativePlayer.brightness());
    if (!mounted || !_sliding) return;
    _slideFrom = level;
    _applySlide();
    setState(() => _levelVisible = true);
  }

  void _updateSlide(DragUpdateDetails details) {
    if (!_sliding) return;
    _slideTravel -= details.delta.dy;
    _applySlide();
  }

  void _applySlide() {
    final double? from = _slideFrom;
    if (from == null) return;
    final double step = _config.number('playerGestureStep');
    final double range =
        MediaQuery.sizeOf(context).height * _slideRange / (step > 0 ? step : 1);
    final double value = (from + _slideTravel / range).clamp(0.0, 1.0);
    _level.value = value;

    // Nothing to set before the finger moves.
    if (_slideTravel == 0) return;
    final int applied = (value * _slideSteps).round();
    if (applied == _slideStep) return;
    _slideStep = applied;
    if (_isVolume) {
      NativePlayer.setVolume(value);
    } else {
      _setBrightness(value);
    }
  }

  void _endSlide() {
    if (!_sliding) return;
    _sliding = false;
    if (!_isVolume && _slideStep >= 0 && _config.flag('playerSaveBrightness')) {
      ref.read(configProvider.notifier).set('playerSavedBrightness', _level.value);
    }
    _levelTimer?.cancel();
    _levelTimer = Timer(_levelShown, () => setState(() => _levelVisible = false));
  }

  // ---------------------------------------------------------------- layout

  @override
  Widget build(BuildContext context) {
    final bool slides = !widget.locked &&
        ref.watch(configProvider
            .select((c) => c.flag('playerVolumeGesture') || c.flag('playerBrightnessGesture')));

    return Stack(
      fit: StackFit.expand,
      children: [
        Listener(
          onPointerDown: _onPointerDown,
          // Of a hold taken away by the system.
          onPointerCancel: (_) => _stopFast(),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _onTap,
            onLongPressStart: (_) => _startFast(),
            onLongPressEnd: (_) => _stopFast(),
            onVerticalDragStart: slides ? _startSlide : null,
            onVerticalDragUpdate: slides ? _updateSlide : null,
            onVerticalDragEnd: slides ? (_) => _endSlide() : null,
            onVerticalDragCancel: slides ? _endSlide : null,
          ),
        ),
        IgnorePointer(
          // A second tap is not for the button that has just appeared under it.
          ignoring: !widget.visible || _awaitsSecondTap,
          child: AnimatedOpacity(
            opacity: widget.visible ? 1 : 0,
            duration: _fade,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const IgnorePointer(child: ColoredBox(color: _dim)),
                if (!widget.locked) Center(child: _buildMiddle()),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: Padding(
                    padding: _barInsets(context, top: true) + const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: _buildTop(),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Padding(
                    padding: _barInsets(context, top: false) + const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    child: _buildBottom(),
                  ),
                ),
              ],
            ),
          ),
        ),
        IgnorePointer(child: _buildIndicators()),
      ],
    );
  }

  /// The bars go from edge to edge. A side with a camera keeps its room only when the camera
  /// is over the bar itself: held sideways, most phones have it halfway up, between the bars,
  /// and the room left for it would only push the controls off the edge.
  EdgeInsets _barInsets(BuildContext context, {required bool top}) {
    final EdgeInsets safe = MediaQuery.paddingOf(context);
    final Size size = MediaQuery.sizeOf(context);
    final Rect bar = Rect.fromLTWH(0, top ? 0 : size.height - _barReach, size.width, _barReach);
    final List<Rect> cameras = [
      for (final DisplayFeature feature in MediaQuery.displayFeaturesOf(context))
        if (feature.type == DisplayFeatureType.cutout) feature.bounds,
    ];

    double side(double inset, bool Function(Rect) isHere) {
      final Iterable<Rect> here = cameras.where(isHere);
      // Without a camera there the room is for something else, such as the system's buttons.
      return here.isEmpty || here.any(bar.overlaps) ? inset : 0;
    }

    return EdgeInsets.only(
      left: side(safe.left, (camera) => camera.center.dx < size.width / 2),
      right: side(safe.right, (camera) => camera.center.dx > size.width / 2),
      top: top ? safe.top : 0,
      bottom: top ? 0 : safe.bottom,
    );
  }

  Widget _button(PhonePlayerAction action, {double size = 42, double iconSize = 28}) =>
      SizedBox.square(
        dimension: size,
        child: PressRipple(
          borderRadius: BorderRadius.circular(size / 2),
          onTap: () {
            widget.onInteraction();
            action.onTap();
          },
          child: Icon(action.icon, size: iconSize, color: AppColors.textOnContrast),
        ),
      );

  Widget _row(List<PhonePlayerAction> actions) => Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 24,
        children: [for (final PhonePlayerAction action in actions) _button(action)],
      );

  /// Kept in place while locked, but neither seen nor touched.
  Widget _unlocked(Widget child) => IgnorePointer(
        ignoring: widget.locked,
        child: Opacity(opacity: widget.locked ? 0 : 1, child: child),
      );

  Widget _buildTop() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.locked) ...[
          _button(PhonePlayerAction(LucideIcons.arrowLeft, widget.onBack), size: 36, iconSize: 24),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: IgnorePointer(
              child: DefaultTextStyle.merge(
                style: _text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(widget.title, style: _titleStyle),
                    ...widget.lines,
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 16),
        _unlocked(_row(widget.topActions)),
        const SizedBox(width: 24),
        _button(PhonePlayerAction(
          widget.locked ? LucideIcons.lockKeyhole : LucideIcons.lockKeyholeOpen,
          widget.onLock,
        )),
      ],
    );
  }

  static const TextStyle _titleStyle = TextStyle(fontSize: 20, fontWeight: FontWeight.w700);

  Widget _buildMiddle() {
    Widget round(double size, Widget child, VoidCallback onTap) => SizedBox.square(
          dimension: size,
          child: PressRipple(
            borderRadius: BorderRadius.circular(size / 2),
            color: _dim,
            onTap: () {
              widget.onInteraction();
              onTap();
            },
            child: Center(child: child),
          ),
        );
    Widget icon(IconData icon, double size) =>
        Icon(icon, size: size, color: AppColors.textOnContrast);

    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 80,
      children: [
        if (widget.hasEpisodes)
          round(40, icon(LucideIcons.skipBack, 24), () => widget.onEpisode(-1)),
        ValueListenableBuilder<PlayerStatus>(
          valueListenable: widget.player.status,
          builder: (context, status, _) => round(
            48,
            widget.isLoading(status)
                ? const SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: AppColors.textOnContrast,
                    ),
                  )
                : icon(status.playWhenReady ? LucideIcons.pause : LucideIcons.play, 32),
            widget.onPlayPause,
          ),
        ),
        if (widget.hasEpisodes) round(40, icon(LucideIcons.skipForward, 24), () => widget.onEpisode(1)),
      ],
    );
  }

  Widget _buildBottom() {
    final DeviceConfig config = ref.watch(configProvider);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IgnorePointer(
          child: _Times(
            player: widget.player,
            scrub: widget.scrub,
            speed: widget.speed,
            showEndTime: config.flag('playerShowEndTime'),
            showBuffer: config.flag('playerShowBufferTime'),
          ),
        ),
        const SizedBox(height: 4),
        IgnorePointer(
          ignoring: widget.locked,
          child: PhoneSeekBar(
            player: widget.player,
            scrub: widget.scrub,
            storyboard: widget.storyboard,
            adjacentFrames: config.flag('playerStoryboardAdjacentFrames'),
            onReleased: widget.onInteraction,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                _EachMinute(builder: (context, now) => Text(formatClockDate(now), style: _text)),
                ValueListenableBuilder<Size?>(
                  valueListenable: widget.player.videoSize,
                  builder: (context, size, _) =>
                      Text(renderedQuality(widget.quality, size), style: _text),
                ),
              ],
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Align(
                alignment: Alignment.topRight,
                // Eight buttons do not fit a small phone.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: _unlocked(_row(widget.bottomActions)),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildIndicators() {
    return Stack(
      fit: StackFit.expand,
      children: [
        // 0.6 of the way from the middle is 20% from the edge.
        _indicator(
          visible: _rewindVisible,
          alignment: Alignment(_rewindDirection * 0.6, 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: const BoxDecoration(color: _dim, shape: BoxShape.circle),
                child: Icon(
                  _rewindDirection < 0 ? LucideIcons.rewind : LucideIcons.fastForward,
                  size: 24,
                  color: AppColors.textOnContrast,
                ),
              ),
              Text(
                t('{{seconds}} seconds', {
                  'seconds': _rewindDirection < 0 ? '-$_rewindSeconds' : '$_rewindSeconds',
                }),
                style: _boldText,
              ),
            ],
          ),
        ),
        _indicator(
          visible: _fast,
          alignment: const Alignment(0, 0.6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: const BoxDecoration(
              color: _dim,
              borderRadius: BorderRadius.all(Radius.circular(50)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                Text(formatSpeed(_config.number('playerLongPressSpeed')), style: _boldText),
                const Icon(LucideIcons.fastForward, size: 18, color: AppColors.textOnContrast),
              ],
            ),
          ),
        ),
        _indicator(
          visible: _levelVisible,
          alignment: Alignment(_levelOnLeft ? -0.6 : 0.6, 0),
          child: _LevelPill(level: _level, isVolume: _isVolume),
        ),
      ],
    );
  }

  Widget _indicator({
    required bool visible,
    required Alignment alignment,
    required Widget child,
  }) =>
      Align(
        alignment: alignment,
        child: AnimatedOpacity(opacity: visible ? 1 : 0, duration: _fade, child: child),
      );
}

/// The volume or the brightness being set (RN PlayerSlideIndicator).
class _LevelPill extends StatelessWidget {
  const _LevelPill({required this.level, required this.isVolume});

  final ValueNotifier<double> level;
  final bool isVolume;

  static IconData _icon(bool isVolume, int percent) {
    if (!isVolume) return percent < 50 ? LucideIcons.sunDim : LucideIcons.sun;
    if (percent == 0) return LucideIcons.volumeX;
    return percent < 50 ? LucideIcons.volume1 : LucideIcons.volume2;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 64,
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: const BoxDecoration(
        color: _dim,
        borderRadius: BorderRadius.all(Radius.circular(24)),
      ),
      child: ValueListenableBuilder<double>(
        valueListenable: level,
        builder: (context, value, _) {
          final int percent = (value * 100).round();
          return Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              Icon(_icon(isVolume, percent), size: 20, color: AppColors.textOnContrast),
              ClipRRect(
                borderRadius: const BorderRadius.all(Radius.circular(4)),
                child: Container(
                  width: 4,
                  height: 80,
                  color: const Color(0x55FFFFFF),
                  alignment: Alignment.bottomCenter,
                  child: Container(height: 80 * value, color: AppColors.secondary),
                ),
              ),
              Text('$percent%', maxLines: 1, style: _boldText),
            ],
          );
        },
      ),
    );
  }
}

/// When the film ends (a setting), and "current / duration (remaining)".
class _Times extends StatelessWidget {
  const _Times({
    required this.player,
    required this.scrub,
    required this.speed,
    required this.showEndTime,
    required this.showBuffer,
  });

  final NativePlayer player;
  final ValueNotifier<int?> scrub;
  final double speed;
  final bool showEndTime;
  final bool showBuffer;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([player.progress, scrub]),
      builder: (context, _) {
        final PlayerProgress progress = player.progress.value;
        final int position = scrub.value ?? progress.position;
        final int remaining = progress.duration - position;
        final int ahead = progress.buffered - position;
        final String buffer =
            showBuffer && scrub.value == null && ahead > 0 ? '+${formatDuration(ahead)}' : '';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            if (showEndTime)
              _EachMinute(
                builder: (context, now) {
                  final String end = progress.hasDuration
                      ? formatClock(now.add(Duration(milliseconds: (remaining / speed).round())))
                      : '-';
                  return Text('${t('Duration end in ')}$end', style: _text);
                },
              ),
            Text(
              progress.hasDuration
                  ? '${formatDuration(position)}$buffer / ${formatDuration(progress.duration)}'
                      ' (${formatDuration(remaining)})'
                  : '- / -',
              style: _text,
            ),
          ],
        );
      },
    );
  }
}

/// Built again as the clock goes on.
class _EachMinute extends StatefulWidget {
  const _EachMinute({required this.builder});

  final Widget Function(BuildContext context, DateTime now) builder;

  @override
  State<_EachMinute> createState() => _EachMinuteState();
}

class _EachMinuteState extends State<_EachMinute> {
  late final Timer _timer =
      Timer.periodic(const Duration(seconds: 10), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, DateTime.now());
}

/// The bar to wind the film with a finger (RN PlayerProgressBar): the video jumps when the
/// finger lifts, until then its time and frame are shown over the bar.
class PhoneSeekBar extends StatelessWidget {
  const PhoneSeekBar({
    super.key,
    required this.player,
    required this.scrub,
    required this.storyboard,
    required this.adjacentFrames,
    required this.onReleased,
  });

  final NativePlayer player;
  final ValueNotifier<int?> scrub;
  final Storyboard? storyboard;
  final bool adjacentFrames;
  final VoidCallback onReleased;

  static const double _height = 36;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final double width = constraints.maxWidth;

        void moveTo(double x) {
          final int duration = player.progress.value.duration;
          if (duration > 0) scrub.value = (duration * (x / width).clamp(0.0, 1.0)).round();
        }

        void release() {
          final int? target = scrub.value;
          if (target == null) return;
          player.seekTo(Duration(milliseconds: target));
          scrub.value = null;
          onReleased();
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) {
            moveTo(details.localPosition.dx);
            release();
          },
          onHorizontalDragStart: (details) => moveTo(details.localPosition.dx),
          onHorizontalDragUpdate: (details) => moveTo(details.localPosition.dx),
          onHorizontalDragEnd: (_) => release(),
          onHorizontalDragCancel: () => scrub.value = null,
          // So that a slide which began here does not go to the volume.
          onVerticalDragStart: (_) {},
          child: SizedBox(
            height: _height,
            width: width,
            child: ListenableBuilder(
              listenable: Listenable.merge([player.progress, scrub]),
              builder: (context, _) {
                final PlayerProgress progress = player.progress.value;
                final int? scrubbing = scrub.value;
                final double fraction = scrubbing != null && progress.hasDuration
                    ? (scrubbing / progress.duration).clamp(0.0, 1.0)
                    : progress.fraction;
                return Stack(
                  clipBehavior: Clip.none,
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(
                      painter: _SeekBarPainter(
                        fraction: fraction,
                        buffered: progress.bufferedFraction,
                        color: AppColors.secondary,
                      ),
                    ),
                    if (scrubbing != null) ...[
                      if (storyboard case final Storyboard storyboard)
                        _overThumb(
                          fraction,
                          bottom: _height + 22,
                          child: StoryboardView(
                            storyboard: storyboard,
                            position: scrubbing,
                            adjacent: adjacentFrames,
                            scale: kPhoneStoryboardScale,
                          ),
                        ),
                      _overThumb(fraction, bottom: _height - 4, child: _time(scrubbing)),
                    ],
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  /// Each on its own: near the ends the wide frame stops at the edge, the time goes on.
  Widget _overThumb(double fraction, {required double bottom, required Widget child}) =>
      Positioned(
        left: 0,
        right: 0,
        bottom: bottom,
        child: CustomSingleChildLayout(delegate: _OverThumb(fraction), child: child),
      );

  Widget _time(int position) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: AppColors.secondary,
          borderRadius: const BorderRadius.all(Radius.circular(5)),
        ),
        child: Text(formatDuration(position), style: _text.copyWith(fontSize: 12)),
      );
}

/// Centers the child over the thumb, as far as the bar's ends let it.
class _OverThumb extends SingleChildLayoutDelegate {
  const _OverThumb(this.fraction);

  final double fraction;

  // The child hangs above this line; its own size is not known here.
  @override
  Size getSize(BoxConstraints constraints) => Size(constraints.maxWidth, 0);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: constraints.maxWidth);

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
        (size.width * fraction - childSize.width / 2)
            .clamp(0.0, math.max(0.0, size.width - childSize.width)),
        -childSize.height,
      );

  @override
  bool shouldRelayout(_OverThumb old) => old.fraction != fraction;
}

class _SeekBarPainter extends CustomPainter {
  const _SeekBarPainter({required this.fraction, required this.buffered, required this.color});

  final double fraction;
  final double buffered;
  final Color color;

  static const double _track = 5;
  static const double _thumb = 7.5;

  @override
  void paint(Canvas canvas, Size size) {
    final double y = size.height / 2;
    final Paint paint = Paint();
    void bar(double to, Color color) => canvas.drawRRect(
          RRect.fromLTRBR(
            0,
            y - _track / 2,
            size.width * to,
            y + _track / 2,
            const Radius.circular(_track / 2),
          ),
          paint..color = color,
        );

    bar(1, const Color(0xAA555555));
    if (buffered > fraction) bar(buffered, const Color(0xAA888888));
    bar(fraction, color);
    canvas.drawCircle(Offset(size.width * fraction, y), _thumb, paint..color = color);
  }

  @override
  bool shouldRepaint(_SeekBarPainter old) =>
      old.fraction != fraction || old.buffered != buffered || old.color != color;
}
