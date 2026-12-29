import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/config.dart';
import '../core/i18n.dart';
import '../player/subtitle_style.dart';
import '../theme.dart';
import '../tv/tv_focus_region.dart';
import '../tv/tv_focusable.dart';

/// The look of the subtitles, changed while the film plays (RN
/// PlayerSubtitlesStyleSelector). The values are the ones in Settings.
///
/// Left and Right step through a row's values in place, rather than a list opening over
/// the picture: the subtitles being styled stay in view, below the panel.
///
/// With both [hasMain] and [hasSecond], the first row picks which of the two is styled.
Future<void> showSubtitleStylePanel(
  BuildContext context, {
  required VoidCallback onChanged,
  bool hasMain = true,
  bool hasSecond = false,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: t('Subtitles style'),
    // Nothing dims the picture.
    barrierColor: const Color(0x00000000),
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (context, animation, secondaryAnimation) =>
        _StylePanel(onChanged: onChanged, hasMain: hasMain, hasSecond: hasSecond),
    transitionBuilder: (context, animation, secondaryAnimation, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}

class _StylePanel extends ConsumerStatefulWidget {
  const _StylePanel({required this.onChanged, required this.hasMain, required this.hasSecond});

  final VoidCallback onChanged;
  final bool hasMain;
  final bool hasSecond;

  @override
  ConsumerState<_StylePanel> createState() => _StylePanelState();
}

class _StylePanelState extends ConsumerState<_StylePanel> {
  late bool _second = !widget.hasMain;

  @override
  Widget build(BuildContext context) {
    final bool both = widget.hasMain && widget.hasSecond;
    final DeviceConfig config = ref.watch(configProvider);

    void step(SubtitleStyleSetting setting, int direction) {
      final int count = setting.options.length;
      final int current = setting.selectedIn(ref.read(configProvider));
      final int next = current < 0 ? 0 : (current + direction) % count;
      ref.read(configProvider.notifier).set(setting.key, setting.options[next].value);
      widget.onChanged();
    }

    return Align(
      alignment: Alignment.topRight,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: SizedBox(
          width: 490,
          child: Material(
            color: AppColors.backgroundLight.withAlpha(0xF2),
            borderRadius: const BorderRadius.all(Radius.circular(16)),
            child: TvFocusRegion(
              debugLabel: 'subtitle-style',
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      child: Text(
                        widget.hasMain ? t('Subtitles style') : t('Second subtitles'),
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                      ),
                    ),
                    // Not all of them fit a phone held sideways.
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (both)
                              _StyleRow(
                                label: t('Subtitles'),
                                value: _second ? t('Second subtitles') : t('Main subtitles'),
                                autofocus: true,
                                onStep: (_) => setState(() => _second = !_second),
                              ),
                            for (final (int i, SubtitleStyleSetting setting) in (_second
                                    ? secondSubtitleStyleSettings()
                                    : subtitleStyleSettings())
                                .indexed)
                              _StyleRow(
                                label: setting.label,
                                value: switch (setting.selectedIn(config)) {
                                  -1 => '${config[setting.key] ?? '-'}',
                                  final int selected => setting.options[selected].label,
                                },
                                autofocus: i == 0 && !both,
                                onStep: (direction) => step(setting, direction),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StyleRow extends StatelessWidget {
  const _StyleRow({
    required this.label,
    required this.value,
    required this.autofocus,
    required this.onStep,
  });

  final String label;
  final String value;
  final bool autofocus;
  final ValueChanged<int> onStep;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final int direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      _ => 0,
    };
    if (direction == 0) return KeyEventResult.ignored;
    onStep(direction);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: TvFocusable(
        autofocus: autofocus,
        onSelect: () => onStep(1),
        builder: (context, focused) {
          final Color color = focused ? AppColors.textFocused : AppColors.text;
          return Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: focused ? AppColors.focused : const Color(0x00000000),
              borderRadius: const BorderRadius.all(Radius.circular(12)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, color: color),
                  ),
                ),
                // A finger steps back here; a tap anywhere else is OK, which steps on.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onStep(-1),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Icon(LucideIcons.chevronLeft, size: 20, color: color),
                    ),
                  ),
                ),
                SizedBox(
                  width: 196,
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: color),
                  ),
                ),
                Icon(LucideIcons.chevronRight, size: 20, color: color),
              ],
            ),
          );
        },
      ),
    );
  }
}
