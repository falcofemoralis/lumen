import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../api/providers.dart';
import '../../core/backup.dart';
import '../../core/config.dart';
import '../../core/i18n.dart';
import '../../core/local_comments.dart';
import '../../core/local_library.dart';
import '../../core/messages.dart';
import '../../core/providers.dart';
import '../../downloads/downloads.dart';
import '../../player/player_storage.dart';
import '../../theme.dart';
import '../../tv/tv_focusable.dart';
import '../../widgets/tv_button.dart';
import '../../widgets/tv_dialog.dart';
import '../../widgets/tv_picker.dart';
import 'backup_files.dart';
import 'setting_tiles.dart';

/// "Export" and "Import" (RN SettingExport and SettingImport).
class BackupSettings extends ConsumerStatefulWidget {
  const BackupSettings({super.key, required this.onSettingsImported});

  /// The app's screens have to be built again from the new settings.
  final VoidCallback onSettingsImported;

  @override
  ConsumerState<BackupSettings> createState() => _BackupSettingsState();
}

class _BackupSettingsState extends ConsumerState<BackupSettings> {
  bool _busy = false;

  BackupService get _service => BackupService(
        storage: ref.read(storageProvider),
        api: ref.read(apiProvider),
        player: ref.read(playerStorageProvider),
      );

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      Messages.error(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<List<DownloadDirectory>> _directories() => ref.read(downloadDirectoriesProvider.future);

  Future<void> _export() async {
    final BackupService service = _service;
    final Set<BackupSection>? sections = await showTvDialog<Set<BackupSection>>(
      context,
      label: t('What to export'),
      side: true,
      builder: (context) => _ExportDialog(
        counts: {for (final s in BackupSection.values) s: service.count(s)},
      ),
    );
    if (sections == null || sections.isEmpty) return;
    final String name = BackupService.fileName(DateTime.now());
    final String text = service.export(
      BackupSection.values.where(sections.contains),
      appVersion: (await PackageInfo.fromPlatform()).version,
    );
    String? saved;
    try {
      saved = await createDocument(name, text);
    } on NoFilePicker {
      saved = await saveToFolder(name, text, await _directories());
    }
    if (saved == null) return;
    Messages.show(t('Saved to {{fileName}}', {'fileName': saved}), duration: const Duration(seconds: 4));
  }

  /// Null when the user backed out, or was told that there is nothing to pick from.
  Future<String?> _readFile() async {
    try {
      return await openDocument();
    } on NoFilePicker {
      final List<DownloadDirectory> directories = await _directories();
      final List<String> folders = await backupFolders(directories);
      List<File> files = await findBackups(folders);
      if (files.isEmpty && !await canReadAllFiles(anyFile: true)) {
        if (!mounted) return null;
        final bool allowed = await showTvConfirm(
          context,
          title: t('Import'),
          message: t(
            'No backups found. Android hides files that were saved before the app was reinstalled '
            'or copied by another app. To find them, allow Lumen access to all files on the next screen.',
          ),
          confirmLabel: t('Allow'),
        );
        if (allowed && await canReadAllFiles(ask: true, anyFile: true)) {
          files = await findBackups(folders);
        }
      }
      // File managers show the Downloads folder, but not always the app's own.
      final String? shared = await canReadAllFiles(anyFile: true)
          ? directories.where((d) => d.primary).firstOrNull?.path
          : null;
      if (!mounted) return null;
      if (files.isEmpty) {
        await showTvDialog<void>(
          context,
          label: t('Import'),
          builder: (context) => _Notice(
            t('No backups found. Put the file into this folder: {{folder}}', {
              'folder': shared ?? folders.lastOrNull ?? '',
            }),
          ),
        );
        return null;
      }
      final File? file = await showTvPicker<File>(
        context,
        title: t('Choose a backup'),
        options: [for (final File f in files) TvPickerOption(f.uri.pathSegments.last, f)],
      );
      return file?.readAsString();
    }
  }

  Future<void> _import() async {
    final String? text = await _readFile();
    if (text == null || !mounted) return;
    final Backup? backup = Backup.parse(text);
    if (backup == null) {
      Messages.show(t('The file is not a backup of this app.'), duration: const Duration(seconds: 4));
      return;
    }
    if (backup.sections.isEmpty) {
      Messages.show(t('The backup has nothing to import.'), duration: const Duration(seconds: 4));
      return;
    }
    final bool confirmed = await showTvConfirm(
      context,
      title: t('Import backup'),
      message: t('This replaces what is on the device: {{sections}}.', {
        'sections': backup.sections.map((s) => s.title).join(', '),
      }),
      confirmLabel: t('Import'),
    );
    if (!confirmed || !mounted) return;
    await _service.apply(backup);
    if (!mounted) return;
    ref.invalidate(configProvider);
    ref.invalidate(localBookmarksProvider);
    ref.invalidate(localHistoryProvider);
    ref.invalidate(localCommentsProvider);
    Messages.show(t('Backup imported'));
    if (backup.sections.any((s) => s.isSettings)) widget.onSettingsImported();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SettingTile(
          title: t('Export'),
          subtitle: t('Save settings and data to a file.'),
          icon: LucideIcons.hardDriveUpload,
          onSelect: () => _run(_export),
        ),
        SettingTile(
          title: t('Import'),
          subtitle: t('Restore settings and data from a file.'),
          icon: LucideIcons.hardDriveDownload,
          onSelect: () => _run(_import),
        ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            Text(text, style: const TextStyle(fontSize: 15)),
            TvButton(label: t('OK'), autofocus: true, onPressed: () => Navigator.of(context).pop()),
          ],
        ),
      );
}

/// Everything is ticked to begin with: a backup is mostly taken whole.
class _ExportDialog extends StatefulWidget {
  const _ExportDialog({required this.counts});

  final Map<BackupSection, int?> counts;

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  final Set<BackupSection> _selected = {...BackupSection.values};

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              t('What to export'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final BackupSection section in BackupSection.values)
                  _CheckRow(
                    label: switch (widget.counts[section]) {
                      final int count => '${section.title} ($count)',
                      null => section.title,
                    },
                    checked: _selected.contains(section),
                    autofocus: section.index == 0,
                    onSelect: () => setState(() {
                      if (!_selected.remove(section)) _selected.add(section);
                    }),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              t('The account is never part of a backup.'),
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            spacing: 12,
            children: [
              TvButton(label: t('Cancel'), onPressed: () => Navigator.of(context).pop()),
              TvButton(
                label: t('Export'),
                onPressed: () {
                  if (_selected.isNotEmpty) Navigator.of(context).pop(_selected);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.label,
    required this.checked,
    required this.autofocus,
    required this.onSelect,
  });

  final String label;
  final bool checked;
  final bool autofocus;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) => TvFocusable(
        autofocus: autofocus,
        onSelect: onSelect,
        ripple: const BorderRadius.all(Radius.circular(8)),
        builder: (context, focused) {
          final Color color = focused ? AppColors.textFocused : AppColors.text;
          return Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: focused ? AppColors.focused : const Color(0x00000000),
              borderRadius: const BorderRadius.all(Radius.circular(8)),
            ),
            child: Row(
              spacing: 12,
              children: [
                Icon(checked ? LucideIcons.squareCheck : LucideIcons.square, size: 20, color: color),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: color),
                  ),
                ),
              ],
            ),
          );
        },
      );
}
