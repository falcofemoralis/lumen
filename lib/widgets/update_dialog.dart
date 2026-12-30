import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/i18n.dart';
import '../core/messages.dart';
import '../integrations/app_update.dart';
import '../theme.dart';
import '../tv/tv_focus_region.dart';
import 'tv_button.dart';
import 'tv_dialog.dart';

/// Offers a newer version of the app (RN AppUpdater).
Future<void> showUpdateDialog(BuildContext context, AppUpdate update, {required String current}) =>
    showTvDialog<void>(
      context,
      label: t('Update Available'),
      builder: (context) => _UpdateDialog(update: update, current: current),
    );

class _UpdateDialog extends ConsumerStatefulWidget {
  const _UpdateDialog({required this.update, required this.current});

  final AppUpdate update;
  final String current;

  @override
  ConsumerState<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends ConsumerState<_UpdateDialog> {
  static const double _scrollStep = 80;

  final ScrollController _scroll = ScrollController();

  /// Closing the dialog stops the download.
  final CancelToken _cancel = CancelToken();
  bool _busy = false;
  int? _percent;

  @override
  void dispose() {
    _cancel.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _install() async {
    if (_busy) return;
    setState(() => _busy = true);
    final AppUpdater updater = ref.read(appUpdaterProvider);
    try {
      if (!await updater.allowInstall()) {
        Messages.show(
          t('Allow installing apps from Lumen, then press Update again'),
          duration: const Duration(seconds: 4),
        );
        return;
      }
      if (!mounted) return;
      await updater.install(
        widget.update,
        cancelToken: _cancel,
        onProgress: (percent) {
          if (mounted && percent != _percent) setState(() => _percent = percent);
        },
      );
    } catch (error) {
      debugPrint('Update failed: $error');
      if (mounted) Messages.show(t('Failed to download the update'), duration: const Duration(seconds: 4));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _percent = null;
        });
      }
    }
  }

  /// Nothing in the text takes focus, so Up and Down scroll it from the buttons.
  bool _scrollBy(TraversalDirection direction) {
    if (direction != TraversalDirection.up && direction != TraversalDirection.down) return false;
    if (!_scroll.hasClients) return false;
    final double step = direction == TraversalDirection.down ? _scrollStep : -_scrollStep;
    _scroll.animateTo(
      (_scroll.offset + step).clamp(0, _scroll.position.maxScrollExtent),
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOut,
    );
    return true;
  }

  @override
  Widget build(BuildContext context) {
    TextStyle small = TextStyle(fontSize: 14, color: AppColors.textSecondary);
    const TextStyle heading = TextStyle(fontSize: 17, fontWeight: FontWeight.w700);
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 10,
            children: [
              Image.asset('assets/images/app-icon-all.png', width: 32, height: 32),
              Text(
                'Lumen',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(t('Update Available'), style: heading),
          Text(
            t('{{versionFrom}} to {{versionTo}}', {
              'versionFrom': widget.current,
              'versionTo': widget.update.version,
            }),
            style: small,
          ),
          if (widget.update.description.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(t("What's new"), style: heading),
            const SizedBox(height: 4),
            Flexible(
              child: Scrollbar(
                controller: _scroll,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.only(right: 12),
                  child: Text(widget.update.description, style: small),
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          TvFocusRegion(
            debugLabel: 'update-actions',
            onEdge: _scrollBy,
            child: DialogButtons(
              alignment: WrapAlignment.start,
              children: [
                TvButton(
                  label: !_busy ? t('Update') : '${_percent ?? 0}%',
                  icon: _busy ? LucideIcons.download : null,
                  autofocus: true,
                  onPressed: _install,
                ),
                TvButton(label: t('Reject'), onPressed: () => Navigator.of(context).pop()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
