import 'package:material_ui/material_ui.dart';

import 'api/models.dart';

/// The "Accent color" setting: what is colored in the app has shades of it. The standard
/// one is the app's own pair, red with blue for what is selected.
enum AccentColor {
  standard('default', 'Default', null),
  blue('blue', 'Blue', Color(0xFF1E88E5)),
  teal('teal', 'Teal', Color(0xFF00897B)),
  green('green', 'Green', Color(0xFF388E3C)),
  orange('orange', 'Orange', Color(0xFFE65100)),
  red('red', 'Red', Color(0xFFE50000)),
  pink('pink', 'Pink', Color(0xFFD81B60)),
  purple('purple', 'Purple', Color(0xFFA63BBE));

  const AccentColor(this.id, this.labelKey, this.color);

  /// As it is stored.
  final String id;
  final String labelKey;
  final Color? color;

  static AccentColor of(String? id) =>
      values.firstWhere((accent) => accent.id == id, orElse: () => standard);
}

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
    this.switchedOn = const Color(0xFF7FCFFF),
    this.progress = const Color(0xFF0283D1),
    this.buffered = const Color(0xFFF97F87),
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

  /// The palette with everything colored by [accent] instead; made once, so that it can be
  /// told from another by identity.
  AppPalette withAccent(AccentColor accent) => accent == AccentColor.standard
      ? this
      : _accented.putIfAbsent((isDark, accent), () => _colored(accent.color!));

  static final Map<(bool, AccentColor), AppPalette> _accented = {};

  AppPalette _colored(Color accent) {
    Color toward(Color other, double part) => Color.lerp(accent, other, part)!;
    const Color black = Color(0xFF000000);
    const Color white = Color(0xFFFFFFFF);
    return AppPalette._(
      isDark: isDark,
      background: background,
      backgroundLight: backgroundLight,
      backgroundLighter: backgroundLighter,
      surfaceHigh: surfaceHigh,
      focused: focused,
      text: text,
      textSecondary: textSecondary,
      textFocused: textFocused,
      // Under light text in the dark theme, and dark text in the light one.
      primary: isDark ? toward(black, 0.4) : toward(white, 0.4),
      secondary: accent,
      tertiary: isDark ? toward(black, 0.72) : toward(white, 0.65),
      textOnTertiary: isDark ? toward(white, 0.75) : toward(black, 0.75),
      switchedOn: toward(white, 0.5),
      progress: accent,
      buffered: toward(white, 0.5),
      thumbnail: thumbnail,
      border: border,
      darkBorder: darkBorder,
      button: button,
      drawer: drawer,
    );
  }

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
  final Color switchedOn;
  final Color progress;
  final Color buffered;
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

  /// The track of a switch that is on.
  static Color get switchedOn => palette.switchedOn;

  /// The outline that says how much of an episode was watched.
  static Color get progress => palette.progress;

  /// What is loaded ahead on the seek bar.
  static Color get buffered => palette.buffered;

  /// Something wrong or new; red whatever the accent.
  static const Color alert = Color(0xFFE50000);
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
