import 'package:flutter/services.dart';

import '../theme.dart';

/// The status and navigation bars: hidden on a TV (a box with plain Android has them, and
/// they would stay over the films), see-through over the app on a phone.
Future<void> showSystemBars({required bool isTV}) => SystemChrome.setEnabledSystemUIMode(
      isTV ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );

/// Bar icons that can be seen on the theme's background.
SystemUiOverlayStyle systemBarsStyle() {
  final Brightness icons = AppColors.isDark ? Brightness.light : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: const Color(0x00000000),
    statusBarIconBrightness: icons,
    systemNavigationBarColor: const Color(0x00000000),
    systemNavigationBarIconBrightness: icons,
    systemNavigationBarContrastEnforced: false,
  );
}

/// The player on a phone: landscape, with nothing over the video.
Future<void> enterPhonePlayer() async {
  await SystemChrome.setPreferredOrientations(
    const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
  );
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
}

Future<void> leavePhonePlayer() async {
  await SystemChrome.setPreferredOrientations(const []);
  await showSystemBars(isTV: false);
}
