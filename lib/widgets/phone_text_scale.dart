import 'package:flutter/widgets.dart';

/// How much larger than drawn for a 350 dp wide phone things are on this one: half of how
/// much wider it is (RN `moderateScale`). Within the bounds the phone layout has room for.
double phoneScaleOf(BuildContext context) =>
    (1 + (MediaQuery.sizeOf(context).shortestSide / 350 - 1) / 2).clamp(0.9, 1.3);

/// Makes the text below as large as in the RN app on a phone, on top of the text size set in
/// the system. Not [enabled] on a TV, which has `TvScale`.
class PhoneTextScale extends StatelessWidget {
  const PhoneTextScale({super.key, required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final TextScaler system = MediaQuery.textScalerOf(context);
    // The same widgets either way, so the pages keep their state when it changes.
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: enabled ? PhoneTextScaler(phoneScaleOf(context), system) : system,
      ),
      child: child,
    );
  }
}

/// [factor], to whole sizes as RN did it, and then the [system]'s own scaling.
@immutable
class PhoneTextScaler extends TextScaler {
  const PhoneTextScaler(this.factor, this.system);

  final double factor;
  final TextScaler system;

  @override
  double scale(double fontSize) => system.scale((fontSize * factor).roundToDouble());

  @override
  @Deprecated('Part of the TextScaler interface')
  double get textScaleFactor => scale(14) / 14;

  @override
  bool operator ==(Object other) =>
      other is PhoneTextScaler && other.factor == factor && other.system == system;

  @override
  int get hashCode => Object.hash(factor, system);
}
