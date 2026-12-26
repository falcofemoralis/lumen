import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config.dart';
import '../../core/i18n.dart';
import '../../core/links.dart';
import '../../core/messages.dart';
import '../../theme.dart';
import '../../tv/tv_focusable.dart';
import '../../widgets/tv_button.dart';
import '../../widgets/tv_dialog.dart';
import '../../widgets/tv_picker.dart';
import '../../widgets/tv_text_field.dart';

/// One row of the settings (RN SettingBase): icon, title, a subtitle (often
/// the current value) and something on the right (a toggle, a spinner).
class SettingTile extends ConsumerWidget {
  const SettingTile({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.trailing,
    this.onSelect,
    this.onFocus,
    this.focusNode,
    this.autofocus = false,
    this.enabled = true,
    this.selected = false,
    this.rounded = false,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;

  /// Built with the row's focus state, so it can follow the row's colors.
  final Widget Function(bool focused)? trailing;
  final VoidCallback? onSelect;
  final VoidCallback? onFocus;
  final FocusNode? focusNode;
  final bool autofocus;

  /// Disabled rows are dimmed and ignore OK, but stay focusable so the list reads on.
  final bool enabled;

  /// The settings group whose rows are shown next to it.
  final bool selected;

  /// Not in a list from one side of the screen to the other: the ripple has round corners.
  final bool rounded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isTV = ref.watch(isTvProvider);
    return TvFocusable(
      focusNode: focusNode,
      autofocus: autofocus,
      onFocus: onFocus,
      onSelect: enabled ? onSelect : null,
      ripple: rounded ? const BorderRadius.all(Radius.circular(16)) : BorderRadius.zero,
      builder: (context, focused) {
        final Color color = focused ? AppColors.textFocused : AppColors.text;
        return Opacity(
          opacity: enabled ? 1 : 0.5,
          child: Container(
            constraints: BoxConstraints(minHeight: isTV ? 64 : 48),
            padding: isTV
                ? const EdgeInsets.all(12)
                : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: focused
                  ? AppColors.focused
                  : selected
                      ? AppColors.surfaceHigh
                      : const Color(0x00000000),
              borderRadius: const BorderRadius.all(Radius.circular(16)),
            ),
            child: Row(
              spacing: isTV ? 16 : 12,
              children: [
                if (icon != null) Icon(icon, size: isTV ? 24 : 20, color: color),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: isTV
                            ? TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: color)
                            : TextStyle(fontSize: 14, color: color),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty)
                        Text(
                          subtitle!,
                          maxLines: isTV ? 3 : null,
                          overflow: isTV ? TextOverflow.ellipsis : null,
                          style: TextStyle(
                            fontSize: 14,
                            color: focused
                                ? AppColors.textFocused
                                : AppColors.textSecondary.withValues(alpha: 0.8),
                          ),
                        ),
                    ],
                  ),
                ),
                if (trailing != null) trailing!(focused),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The on/off pill at the end of a switch row (RN ThemedToggle).
class SettingToggle extends StatelessWidget {
  const SettingToggle({super.key, required this.value, required this.focused});

  final bool value;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final Color track = value
        ? AppColors.switchedOn
        : focused
            ? const Color(0xFFB0B0B0)
            : AppColors.backgroundLighter;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      width: 44,
      height: 24,
      padding: const EdgeInsets.all(3),
      alignment: value ? Alignment.centerRight : Alignment.centerLeft,
      decoration: BoxDecoration(
        color: track,
        borderRadius: const BorderRadius.all(Radius.circular(12)),
      ),
      child: Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          color: value ? AppColors.tertiary : AppColors.text,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// A color of the "Accent color" setting; the app's own two for the standard one.
class AccentDot extends StatelessWidget {
  const AccentDot(this.accent, {super.key});

  final AccentColor accent;

  @override
  Widget build(BuildContext context) {
    final Color? color = accent.color;
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0x66808080)),
        color: color,
        gradient: color != null
            ? null
            : LinearGradient(
                stops: const [0.5, 0.5],
                colors: [AppPalette.dark.secondary, AppPalette.light.primary],
              ),
      ),
    );
  }
}

/// The spinner a row shows while its change is being applied.
class SettingSpinner extends StatelessWidget {
  const SettingSpinner({super.key, required this.focused});

  final bool focused;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 20,
      child: CircularProgressIndicator(
        strokeWidth: 2.5,
        color: focused ? AppColors.textFocused : AppColors.text,
      ),
    );
  }
}

/// A typed-in site address as it is stored: no spaces, no trailing slash.
String trimUrl(String value) => value.trim().replaceAll(RegExp(r'/+$'), '');

/// A value typed in or picked from [presets] (RN ThemedCustomSelect / SettingInput):
/// the provider, the CDN, the user agent. Null when closed without confirming.
Future<String?> showSettingValueDialog(
  BuildContext context, {
  required String title,
  required String value,
  List<String> presets = const [],
}) {
  return showTvDialog<String>(
    context,
    label: title,
    maxWidth: 560,
    builder: (context) => _ValueDialog(title: title, value: value, presets: presets),
  );
}

class _ValueDialog extends StatefulWidget {
  const _ValueDialog({required this.title, required this.value, required this.presets});

  final String title;
  final String value;
  final List<String> presets;

  @override
  State<_ValueDialog> createState() => _ValueDialogState();
}

class _ValueDialogState extends State<_ValueDialog> {
  late final TextEditingController _text = TextEditingController(text: widget.value);
  final FocusNode _confirmNode = FocusNode(debugLabel: 'setting-value:confirm');

  @override
  void dispose() {
    _text.dispose();
    _confirmNode.dispose();
    super.dispose();
  }

  Future<void> _pickPreset() async {
    final String? picked = await showTvPicker<String>(
      context,
      title: t('Select from presets'),
      options: [for (final String p in widget.presets) TvPickerOption(p, p)],
      selected: _text.text,
    );
    if (picked == null || !mounted) return;
    setState(() => _text.text = picked);
    _confirmNode.requestFocus();
  }

  void _confirm() {
    final String value = _text.text.trim();
    if (value.isEmpty) {
      Messages.error(t('Please select or type a value'));
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          TvTextField(
            controller: _text,
            placeholder: t('Type or select value'),
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _confirmNode.requestFocus(),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            spacing: 12,
            children: [
              if (widget.presets.isNotEmpty)
                TvButton(
                  label: t('Select from presets'),
                  icon: LucideIcons.list,
                  onPressed: _pickPreset,
                ),
              TvButton(
                label: t('Confirm'),
                focusNode: _confirmNode,
                autofocus: true,
                onPressed: _confirm,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Several values ticked from a long list, with a search box (RN SettingMultiSelect).
/// Every tick is applied at once through [onChanged]; Back closes it.
Future<void> showSettingMultiSelect(
  BuildContext context, {
  required String title,
  required List<String> options,
  required Set<String> selected,
  required ValueChanged<Set<String>> onChanged,
}) {
  return showTvDialog<void>(
    context,
    label: title,
    maxWidth: 400,
    side: true,
    builder: (context) => _MultiSelectDialog(
      title: title,
      options: options,
      selected: selected,
      onChanged: onChanged,
    ),
  );
}

class _MultiSelectDialog extends StatefulWidget {
  const _MultiSelectDialog({
    required this.title,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final String title;
  final List<String> options;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;

  @override
  State<_MultiSelectDialog> createState() => _MultiSelectDialogState();
}

class _MultiSelectDialogState extends State<_MultiSelectDialog> {
  final TextEditingController _query = TextEditingController();
  late final Set<String> _selected = {...widget.selected};

  /// The ticked ones first, in the order of the list; kept while the dialog is open so
  /// rows do not jump around under the cursor.
  late final List<String> _ordered = [
    ...widget.options.where(_selected.contains),
    ...widget.options.where((o) => !_selected.contains(o)),
  ];

  List<String> _visible = const [];

  @override
  void initState() {
    super.initState();
    _visible = _ordered;
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _filter(String query) {
    final String q = query.trim().toLowerCase();
    setState(() {
      _visible = q.isEmpty ? _ordered : _ordered.where((o) => o.toLowerCase().contains(q)).toList();
    });
  }

  void _toggle(String option) {
    setState(() {
      if (!_selected.remove(option)) _selected.add(option);
    });
    widget.onChanged({..._selected});
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              widget.title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          TvTextField(
            controller: _query,
            placeholder: t('Search'),
            onChanged: _filter,
          ),
          Flexible(
            child: TvShortList(
              rowHeight: 44,
              child: ListView.builder(
              shrinkWrap: true,
              itemCount: _visible.length,
              itemBuilder: (context, index) {
                final String option = _visible[index];
                final bool checked = _selected.contains(option);
                return TvFocusable(
                  autofocus: index == 0,
                  onSelect: () => _toggle(option),
                  ripple: const BorderRadius.all(Radius.circular(8)),
                  builder: (context, focused) {
                    final Color color = focused ? AppColors.textFocused : AppColors.text;
                    return Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: focused ? AppColors.focused : const Color(0x00000000),
                        borderRadius: const BorderRadius.all(Radius.circular(8)),
                      ),
                      child: Row(
                        spacing: 12,
                        children: [
                          Icon(
                            checked ? LucideIcons.squareCheck : LucideIcons.square,
                            size: 22,
                            color: color,
                          ),
                          Expanded(
                            child: Text(
                              option,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 15, color: color),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A link shown as a QR code to scan with a phone (RN SettingLink on TV), with a button
/// to open it on the TV itself when there is a browser ([openLabel], e.g. "Go to GitHub").
Future<void> showSettingQr(
  BuildContext context, {
  required String title,
  required String link,
  required String image,
  required String openLabel,
}) {
  return showTvDialog<void>(
    context,
    label: title,
    builder: (context) => Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            child: Image.asset(image, width: 220, height: 220, fit: BoxFit.contain),
          ),
          Text(link, style: TextStyle(fontSize: 14, color: AppColors.textSecondary)),
          TvButton(
            label: openLabel,
            icon: LucideIcons.externalLink,
            autofocus: true,
            onPressed: () => openLinkInBrowser(link),
          ),
        ],
      ),
    ),
  );
}
