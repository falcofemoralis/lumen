import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Tells the account's pattern inside of [child] of the fingers on it: the icons are all over the
/// page, while the pattern itself is only as large as the avatar. Takes nothing away from what is
/// touched, buttons and scrolling work as they do without it.
class PatternTouchArea extends StatefulWidget {
  const PatternTouchArea({super.key, required this.child});

  final Widget child;

  static ValueListenable<PointerEvent?>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Touches>()?.last;

  @override
  State<PatternTouchArea> createState() => _PatternTouchAreaState();
}

class _PatternTouchAreaState extends State<PatternTouchArea> {
  final ValueNotifier<PointerEvent?> _last = ValueNotifier(null);

  @override
  void dispose() {
    _last.dispose();
    super.dispose();
  }

  void _on(PointerEvent event) => _last.value = event;

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _on,
        onPointerMove: _on,
        onPointerUp: _on,
        onPointerCancel: _on,
        child: _Touches(last: _last, child: widget.child),
      );
}

class _Touches extends InheritedWidget {
  const _Touches({required this.last, required super.child});

  final ValueListenable<PointerEvent?> last;

  @override
  bool updateShouldNotify(_Touches oldWidget) => last != oldWidget.last;
}

/// Holds each icon at its place by a spring: a finger pushes those around it away, and they swing
/// back once it is gone.
class IconSprings extends ChangeNotifier {
  IconSprings(this.homes)
      : _shifts = List.filled(homes.length, Offset.zero),
        _speeds = List.filled(homes.length, Offset.zero);

  /// How far around the finger the icons make way, and by how much at most.
  static const double _range = 100;
  static const double _push = 46;

  /// A press sends out a wave, which goes further, in dp per second.
  static const double _waveRange = 190;
  static const double _wave = 420;

  static const double _stiffness = 190;

  /// Less than it takes to stop at once, so that they swing a little.
  static const double _damping = 11;

  /// Where the icons are when nothing touches them.
  final List<Offset> homes;
  final List<Offset> _shifts;
  final List<Offset> _speeds;

  /// Where the finger is, if there is one.
  Offset? finger;

  /// How far the icon is from its place.
  Offset shiftOf(int icon) => _shifts[icon];

  void press(Offset at) {
    finger = at;
    for (int i = 0; i < homes.length; i++) {
      _speeds[i] += _away(i, at, _waveRange) * _wave;
    }
  }

  /// Moves everything on by [seconds]; false once it has all come to rest.
  bool advance(double seconds) {
    // In small steps, as a spring gets out of hand in large ones.
    final int steps = max(1, (seconds / 0.008).ceil());
    final double step = seconds / steps;
    bool moves = false;
    for (int i = 0; i < homes.length; i++) {
      final Offset target = finger == null ? Offset.zero : _away(i, finger!, _range) * _push;
      for (int s = 0; s < steps; s++) {
        _speeds[i] += ((target - _shifts[i]) * _stiffness - _speeds[i] * _damping) * step;
        _shifts[i] += _speeds[i] * step;
      }
      if (_speeds[i].distance > 1 || (target - _shifts[i]).distance > 0.1) {
        moves = true;
      } else {
        _speeds[i] = Offset.zero;
        _shifts[i] = target;
      }
    }
    notifyListeners();
    return moves;
  }

  /// Everything back at its place at once.
  void reset() {
    finger = null;
    _shifts.fillRange(0, _shifts.length, Offset.zero);
    _speeds.fillRange(0, _speeds.length, Offset.zero);
  }

  /// The way from [point] to the icon's place, 1 long right at the point and nothing at [range].
  Offset _away(int icon, Offset point, double range) {
    final Offset way = homes[icon] - point;
    final double distance = way.distance;
    if (distance >= range) return Offset.zero;
    // Right under the finger any way will do.
    if (distance < 1) return const Offset(0, -1);
    return way / distance * (1 - distance / range);
  }
}
