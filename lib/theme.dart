import 'package:material_ui/material_ui.dart';

import 'api/models.dart';

/// The colors of one theme of the RN app (src/theme/colorsDark.ts, colors.ts).
class AppPalette {
  const AppPalette._({
    required this.isDark,
    required this.background,
    required this.backgroundLight,
    required this.backgroundLighter,
    required this.surfaceHigh,
    required this.focused,
    required this.text,
    required this.textSecondary,
    required this.textFocused,
    required this.primary,
    required this.secondary,
    required this.tertiary,
    required this.textOnTertiary,
    required this.thumbnail,
    required this.border,
    required this.darkBorder,
    required this.button,
    required this.drawer,
  });

  static const AppPalette dark = AppPalette._(
    isDark: true,
    background: Color(0xFF000000),
    backgroundLight: Color(0xFF252525),
    backgroundLighter: Color(0xFF5B5B5B),
    surfaceHigh: Color(0xFF383838),
    focused: Color(0xFFE3E3E3),
    text: Color(0xFFE3E3E3),
    textSecondary: Color(0xFFC4C7C5),
    textFocused: Color(0xFF303030),
    primary: Color(0xFF004A77),
    secondary: Color(0xFFE50000),
    tertiary: Color(0xFF001E30),
    textOnTertiary: Color(0xFFC2E7FF),
    thumbnail: Color(0xFF252525),
    border: Color(0xFF4E4E4E),
    darkBorder: Color(0xFF383838),
    button: Color(0xFF383838),
    drawer: Color(0xFF101010),
  );

  static const AppPalette light = AppPalette._(
    isDark: false,
    background: Color(0xFFFFFFFF),
    backgroundLight: Color(0xFFDADADA),
    backgroundLighter: Color(0xFFBABABA),
    surfaceHigh: Color(0xFFC7C7C7),
    focused: Color(0xFF1C1C1C),
    text: Color(0xFF1C1C1C),
    textSecondary: Color(0xFF3B3838),
    textFocused: Color(0xFFCCCCCC),
    primary: Color(0xFF4A9DD9),
    secondary: Color(0xFFE50000),
    tertiary: Color(0xFFB4DBFF),
    textOnTertiary: Color(0xFF3D1800),
    thumbnail: Color(0xFFDADADA),
    border: Color(0xFFB1B1B1),
    darkBorder: Color(0xFFC7C7C7),
    button: Color(0xFFC7C7C7),
    drawer: Color(0xFFF0F0F0),
  );

  final bool isDark;
  final Color background;
  final Color backgroundLight;
  final Color backgroundLighter;
  final Color surfaceHigh;
  final Color focused;
  final Color text;
  final Color textSecondary;
  final Color textFocused;
  final Color primary;
  final Color secondary;
  final Color tertiary;
  final Color textOnTertiary;
  final Color thumbnail;
  final Color border;
  final Color darkBorder;
  final Color button;
  final Color drawer;
}

/// The colors in use. Not looked up through the context: [applyPalette] switches them and
/// has everything rebuilt.
///
/// Sizes in the TV widgets are the RN style values as they are: the RN app scales TV
/// styles by `screenWidth / 960` in pixels, which is 1 logical pixel on a 960dp-wide
/// (every 720p/1080p) Android TV.
abstract final class AppColors {
  static AppPalette palette = AppPalette.dark;

  static bool get isDark => palette.isDark;
  static Color get background => palette.background;
  static Color get backgroundLight => palette.backgroundLight;
  static Color get backgroundLighter => palette.backgroundLighter;
  static Color get surface => backgroundLight;
  static Color get surfaceHigh => palette.surfaceHigh;
  static Color get focused => palette.focused;
  static Color get text => palette.text;
  static Color get textSecondary => palette.textSecondary;
  static Color get textFocused => palette.textFocused;
  static Color get primary => palette.primary;
  static Color get secondary => palette.secondary;
  static Color get accent => secondary;

  /// Selected (not focused) tabs and drawer items.
  static Color get tertiary => palette.tertiary;
  static Color get textOnTertiary => palette.textOnTertiary;
  static Color get thumbnail => palette.thumbnail;
  static Color get border => palette.border;
  static Color get darkBorder => palette.darkBorder;
  static Color get button => palette.button;
  static Color get chip => backgroundLighter;
  static Color get star => secondary;

  /// Spreads under a finger (RN pressableHighlight).
  static Color get pressed => isDark ? const Color(0x80BFBFBF) : const Color(0x80949494);

  /// The open drawer, over the page.
  static Color get drawer => palette.drawer;

  /// On something that is dark in both themes: a label over a poster, a colored badge.
  static const Color textOnContrast = Color(0xFFE3E3E3);

  /// FilmCard.config.ts FILM_TYPE_COLORS.
  static Color filmType(FilmType type) => switch (type) {
        FilmType.film => const Color(0xFF00A0B0),
        FilmType.series => const Color(0xFFDF565A),
        FilmType.cartoon => const Color(0xFF216D2B),
        FilmType.anime => const Color(0xFF696969),
        FilmType.tvShow => const Color(0xFF909215),
      };
}

/// Whether the app is dark: `themeScheme` as the RN app stores it. Never picked, a TV is
/// dark - boxes tend to report a light system theme that nobody chose.
bool isDarkTheme(String? scheme, {required bool isTV, required Brightness system}) =>
    switch (scheme) {
      'dark' => true,
      'light' => false,
      'system' => system == Brightness.dark,
      _ => isTV || system == Brightness.dark,
    };

/// Switches the colors. Every widget reads them as it builds, so all are built again, with
/// their state (open pages, focus) kept.
void applyPalette(AppPalette palette) {
  if (identical(AppColors.palette, palette)) return;
  AppColors.palette = palette;
  void rebuild(Element element) {
    element.markNeedsBuild();
    element.visitChildren(rebuild);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(rebuild);
}

ThemeData buildAppTheme() {
  return ThemeData(
    brightness: AppColors.isDark ? Brightness.dark : Brightness.light,
    scaffoldBackgroundColor: AppColors.background,
    colorScheme: (AppColors.isDark ? const ColorScheme.dark() : const ColorScheme.light()).copyWith(
      primary: AppColors.primary,
      secondary: AppColors.secondary,
      surface: AppColors.background,
      onSurface: AppColors.text,
    ),
    // No ink ripples on TV: focus visuals are drawn by the widgets themselves.
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    focusColor: Colors.transparent,
  );
}
