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
      SubtitleStyleSetting('playerSubtitlesSizeScale', t('Subtitles size'), LucideIcons.aLargeSmall, [
        for (final double s in const [0.75, 0.85, 1.0, 1.15, 1.3, 1.5, 1.75, 2.0])
          TvPickerOption(_percent(s), s),
      ]),
      SubtitleStyleSetting('playerSubtitlesColor', t('Subtitles color'), LucideIcons.palette, [
        TvPickerOption(t('White'), '#FFFFFF'),
        TvPickerOption(t('Yellow'), '#FFFF00'),
        TvPickerOption(t('Cyan'), '#00FFFF'),
        TvPickerOption(t('Green'), '#00FF00'),
        TvPickerOption(t('Grey'), '#BFBFBF'),
        TvPickerOption(t('Black'), '#000000'),
      ]),
      SubtitleStyleSetting(
        'playerSubtitlesBackgroundColor',
        t('Subtitles background'),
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
        'playerSubtitlesEdgeType',
        t('Subtitles outline'),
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

/// The style as the native player takes it; null leaves the subtitles to the system's
/// captioning settings.
Map<String, Object?>? subtitleStyleOf(DeviceConfig config) {
  if (!config.flag('playerSubtitlesCustomStyle')) return null;
  final double scale = config.number('playerSubtitlesSizeScale');
  final double offset = config['playerSubtitlesBottomOffset'] == null
      ? 0.08
      : config.number('playerSubtitlesBottomOffset');
  return {
    'textSizeFraction': 0.0533 * (scale > 0 ? scale : 1),
    'foregroundColor': config.string('playerSubtitlesColor') ?? '#FFFFFF',
    'backgroundColor': config.string('playerSubtitlesBackgroundColor') ?? '#FF000000',
    'edgeType': config.string('playerSubtitlesEdgeType') ?? 'outline',
    'edgeColor': '#FF000000',
    'bottomPaddingFraction': offset,
  };
}
