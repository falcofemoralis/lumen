import 'package:flutter/widgets.dart';

/// Android TV always reports a screen 960 dp wide, whatever its resolution, and the TV
/// layout is drawn for that.
const double kTvDesignWidth = 960;

/// Lays the app out 960 dp wide on a landscape screen. TV boxes running plain Android report a
/// phone's density, often 1920 dp across, which would halve everything on screen
/// (RN scaled each size by `width / 960`).
///
/// On a phone ([enabled] false) everything keeps its size.
class TvScale extends StatelessWidget {
  const TvScale({super.key, required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final MediaQueryData media = MediaQuery.of(context);
    final Size size = media.size;
    final double scale = enabled && size.width > size.height ? size.width / kTvDesignWidth : 1;

    // The same widgets at any scale, so the pages keep their state when it changes.
    return MediaQuery(
      data: media.copyWith(
        size: size / scale,
        devicePixelRatio: media.devicePixelRatio * scale,
        padding: media.padding / scale,
        viewPadding: media.viewPadding / scale,
        viewInsets: media.viewInsets / scale,
        systemGestureInsets: media.systemGestureInsets / scale,
      ),
      child: FittedBox(
        fit: BoxFit.fill,
        child: SizedBox.fromSize(size: size / scale, child: child),
      ),
    );
  }
}
