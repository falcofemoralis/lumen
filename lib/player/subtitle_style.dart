import 'package:flutter/widgets.dart' show IconData;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/config.dart';
import '../core/i18n.dart';
import '../widgets/tv_picker.dart';

/// One setting of the subtitles' look, offered by both Settings and the player (RN
/// PLAYER_SUBTITLES_STYLE_SETTINGS).
class SubtitleStyleSetting {
  const SubtitleStyleSetting(this.key, this.label, this.icon, this.options, {this.subtitle});

  /// The config key.
  final String key;
  final String label;
  final IconData icon;
  final List<TvPickerOption<Object>> options;
  final String? subtitle;

  /// The index of the option the config holds, -1 for a value that is not offered.
  int selectedIn(DeviceConfig config) {
    final Object? value = config[key];
    // 1 and 1.0 are equal here, and older configs hold either.
    return options.indexWhere((o) => o.value == value);
  }
}

String _percent(double value) => '${(value * 100).round()}%';

/// Built on use, so the labels follow the language. Colors are `#AARRGGBB`.
List<SubtitleStyleSetting> subtitleStyleSettings() => [
      ..._lookSettings(
        'playerSubtitles',
        size: t('Subtitles size'),
        color: t('Subtitles color'),
        background: t('Subtitles background'),
        outline: t('Subtitles outline'),
      ),
      SubtitleStyleSetting(
        'playerSubtitlesBottomOffset',
        t('Subtitles position'),
        LucideIcons.alignVerticalJustifyEnd,
        [
          for (final double o in const [0.0, 0.04, 0.08, 0.12, 0.16, 0.2, 0.25, 0.3])
            TvPickerOption(_percent(o), o),
        ],
      ),
    ];

/// The same for the second subtitle, which is placed relative to the main one. The labels are
/// short: something beside them says what they are of.
List<SubtitleStyleSetting> secondSubtitleStyleSettings() => [
      SubtitleStyleSetting(
        'playerSecondSubtitlesArrangement',
        t('Position'),
        LucideIcons.alignVerticalJustifyEnd,
        [
          TvPickerOption(t('Above the main ones'), 'above'),
          TvPickerOption(t('Below the main ones'), 'below'),
          TvPickerOption(t('At the top of the picture'), 'top'),
        ],
      ),
      SubtitleStyleSetting(
        'playerSecondSubtitlesOffset',
        t('Offset'),
        LucideIcons.unfoldVertical,
        [
          for (final double o in const [0.0, 0.02, 0.04, 0.08, 0.12, 0.16, 0.2, 0.25, 0.3])
            TvPickerOption(_percent(o), o),
        ],
        subtitle: t('From the main subtitles, or from the top of the picture.'),
      ),
      ..._lookSettings(
        'playerSecondSubtitles',
        size: t('Size'),
        color: t('Color'),
        background: t('Background'),
        outline: t('Letter outline'),
      ),
    ];

/// [prefix] is what the keys of a subtitle start with.
List<SubtitleStyleSetting> _lookSettings(
  String prefix, {
  required String size,
  required String color,
  required String background,
  required String outline,
}) =>
    [
      SubtitleStyleSetting('${prefix}SizeScale', size, LucideIcons.aLargeSmall, [
        for (final double s in const [0.75, 0.85, 1.0, 1.15, 1.3, 1.5, 1.75, 2.0])
          TvPickerOption(_percent(s), s),
      ]),
      SubtitleStyleSetting('${prefix}Color', color, LucideIcons.palette, [
        TvPickerOption(t('White'), '#FFFFFF'),
        TvPickerOption(t('Yellow'), '#FFFF00'),
        TvPickerOption(t('Cyan'), '#00FFFF'),
        TvPickerOption(t('Green'), '#00FF00'),
        TvPickerOption(t('Grey'), '#BFBFBF'),
        TvPickerOption(t('Black'), '#000000'),
      ]),
      SubtitleStyleSetting(
        '${prefix}BackgroundColor',
        background,
        LucideIcons.paintBucket,
        [
          TvPickerOption(t('None'), '#00000000'),
          TvPickerOption(t('Translucent black'), '#80000000'),
          TvPickerOption(t('Black'), '#FF000000'),
          TvPickerOption(t('Translucent grey'), '#80808080'),
          TvPickerOption(t('White'), '#FFFFFFFF'),
        ],
      ),
      SubtitleStyleSetting(
        '${prefix}EdgeType',
        outline,
        LucideIcons.highlighter,
        [
          TvPickerOption(t('None'), 'none'),
          TvPickerOption(t('Outline'), 'outline'),
          TvPickerOption(t('Drop shadow'), 'dropShadow'),
          TvPickerOption(t('Raised'), 'raised'),
          TvPickerOption(t('Depressed'), 'depressed'),
        ],
        subtitle: t('What separates the letters from the picture behind them.'),
      ),
    ];

/// The style as the native player takes it; null leaves the subtitles to the system's
/// captioning settings.
Map<String, Object?>? subtitleStyleOf(DeviceConfig config) {
  if (!config.flag('playerSubtitlesCustomStyle')) return null;
  final double offset = config['playerSubtitlesBottomOffset'] == null
      ? 0.08
      : config.number('playerSubtitlesBottomOffset');
  return {..._lookOf(config, 'playerSubtitles'), 'bottomPaddingFraction': offset};
}

/// The same for the second subtitle, which never follows the system: the two have to differ.
/// Null when only one is shown.
Map<String, Object?>? secondSubtitleStyleOf(DeviceConfig config) {
  if (!config.flag('playerDualSubtitles')) return null;
  return {
    ..._lookOf(config, 'playerSecondSubtitles'),
    'arrangement': config.string('playerSecondSubtitlesArrangement') ?? 'above',
    'offset': config.number('playerSecondSubtitlesOffset'),
  };
}

Map<String, Object?> _lookOf(DeviceConfig config, String prefix) {
  final double scale = config.number('${prefix}SizeScale');
  return {
    'textSizeFraction': 0.0533 * (scale > 0 ? scale : 1),
    'foregroundColor': config.string('${prefix}Color') ?? '#FFFFFF',
    'backgroundColor': config.string('${prefix}BackgroundColor') ?? '#FF000000',
    'edgeType': config.string('${prefix}EdgeType') ?? 'outline',
    'edgeColor': '#FF000000',
  };
}
