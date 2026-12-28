import 'package:flutter/widgets.dart';

/// The icons Lucide does not have, from assets/fonts/LumenIcons.ttf. The font is built by
/// tool/build_icon_font.py: the code points are the order of the icons there.
@staticIconProvider
abstract final class LumenIcons {
  static const String _font = 'LumenIcons';

  static const IconData starFilled = IconData(0xe000, fontFamily: _font);
  static const IconData closedCaptionFilled = IconData(0xe001, fontFamily: _font);

  /// Frame rate matching.
  static const IconData afr = IconData(0xe002, fontFamily: _font);
  static const IconData afrFilled = IconData(0xe003, fontFamily: _font);

  /// Volume normalization.
  static const IconData volumeLevelled = IconData(0xe004, fontFamily: _font);
  static const IconData volumeLevelledFilled = IconData(0xe005, fontFamily: _font);

  static const IconData github = IconData(0xe006, fontFamily: _font);
  static const IconData telegram = IconData(0xe007, fontFamily: _font);

  /// The device picker of the welcome screen.
  static const IconData tv = IconData(0xe008, fontFamily: _font);
  static const IconData phone = IconData(0xe009, fontFamily: _font);
}
