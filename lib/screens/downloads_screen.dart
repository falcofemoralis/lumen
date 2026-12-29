import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app/routes.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/messages.dart';
import '../downloads/download_models.dart';
import '../downloads/downloads.dart';
import '../player/video_selector.dart';
import '../theme.dart';
import '../tv/tv_back_to_top.dart';
import '../tv/tv_focus_region.dart';
import '../tv/tv_focusable.dart';
import '../widgets/find_downloads.dart';
import '../widgets/login_form.dart';
import '../widgets/phone_poster_row.dart';
import '../widgets/tv_button.dart';
import '../widgets/tv_dialog.dart';
import '../widgets/tv_picker.dart';
import '../widgets/zoom_row.dart';
import 'player_screen.dart';

const int _rowsOnScreen = 3;
const double _zoom = 1.1;
const double _gap = 8;

/// The transfer of [entry]; one the native list does not have counts as paused.
DownloadTask _taskOf(DownloadEntry entry, Map<String, DownloadTask> tasks, Map<String, int> sizes) =>
    tasks[entry.id] ??
    DownloadTask(
      id: entry.id,
      destination: entry.destination,
      status: DownloadStatus.paused,
      downloaded: sizes[entry.destination] ?? 0,
    );

/// The films on this device (RN DownloadsScreen). Works without a connection.
class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key});

  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> {
  final Map<String, FocusNode> _nodes = {};

  bool _visible = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A tab of the drawer in the local mode: kept alive, and looked over anew each time
    // it is shown (files may have been deleted meanwhile).
    final bool visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_visible) {
      Future.microtask(() {
        if (mounted) ref.read(downloadsProvider.notifier).refresh();
      });
    }
    _visible = visible;
  }

  /// Opened from the account page it takes the focus; as a tab it does not take it from
  /// the drawer.
  bool _takesFocus(BuildContext context) =>
      Navigator.of(context).canPop() || FocusManager.instance.primaryFocus is FocusScopeNode?;

  @override
  void dispose() {
    for (final FocusNode node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  FocusNode _nodeFor(String filmId) =>
      _nodes.putIfAbsent(filmId, () => FocusNode(debugLabel: 'download:$filmId'));

  Future<void> _play(DownloadedFilm item) async {
    if (!item.isPlayable) {
      Messages.show(t('Film is still downloading'));
      return;
    }
    final PlaySelection? selection =
        await showVideoSelector(context, ref, film: item.film, offline: true);
    if (selection == null || !mounted) return;
    await Navigator.of(context, rootNavigator: true).push(tvRoute<void>(PlayerScreen(
      film: item.film,
      video: selection.video,
      voice: selection.voice,
      quality: selection.quality,
      isOffline: true,
    ), safeArea: false));
  }

  Future<void> _openActions(DownloadedFilm item) async {
    final String? action = await showTvPicker<String>(
      context,
      title: item.film.title,
      options: [
        // On a phone they are listed below the film.
        if (ref.read(isTvProvider)) TvPickerOption(t('See active tasks'), 'tasks'),
        TvPickerOption(t('Open folder'), 'open'),
        TvPickerOption(t('Delete'), 'delete'),
      ],
    );
    if (!mounted) return;
    switch (action) {
      case 'tasks':
        await _showTasksDialog(context, item.film.id);
      case 'open':
        if (!await openDownloadsFolder()) {
          // Most TVs have no app for it; at least say where the files are.
          Messages.show(
            '${t('File location')}: ${item.entries.last.folder}',
            duration: const Duration(seconds: 4),
          );
        }
      case 'delete':
        final bool confirmed = await showTvConfirm(
          context,
          title: item.film.title,
          message: t('Are you sure you want to delete this download?'),
          confirmLabel: t('Delete'),
        );
        if (confirmed && mounted) _delete(item);
    }
  }

  void _delete(DownloadedFilm item) {
    final List<DownloadedFilm> films = ref.read(downloadedFilmsProvider);
    final int index = films.indexWhere((f) => f.film.id == item.film.id);
    if (index < 0) return;
    // The row as it is now: more may have been added since the menu was opened.
    ref.read(downloadsProvider.notifier).delete(films[index].entries);
    // Focus moves on to the row that takes its place (or the one above at the end).
    if (films.length > 1 && ref.read(isTvProvider)) {
      final int next = index + 1 < films.length ? index + 1 : index - 1;
      final FocusNode node = _nodeFor(films[next].film.id);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) node.requestFocus();
      });
    }
  }

  Widget _buildPhone() {
    final List<DownloadedFilm> films = ref.watch(downloadedFilmsProvider);
    if (!ref.watch(downloadsProvider.select((s) => s.loaded))) {
      return const PhonePosterRowsSkeleton();
    }
    return PhoneRefresh(
      onRefresh: () => ref.read(downloadsProvider.notifier).refresh(),
      child: films.isEmpty
          ? CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 16,
                      children: [
                        InfoBlock(
                          title: t('No downloads'),
                          subtitle: t('You have not downloaded any films yet'),
                        ),
                        TvButton(
                          label: t('Find downloads'),
                          icon: LucideIcons.folderSearch,
                          onPressed: () => findLostDownloads(context, ref),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            )
          : ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top, bottom: 24),
              itemCount: films.length,
              separatorBuilder: (_, _) => const PhoneRowDivider(),
              itemBuilder: (context, index) {
                final DownloadedFilm item = films[index];
                final String original = item.film.originalTitle ?? '';
                return Column(
                  key: ValueKey(item.film.id),
                  children: [
                    PhonePosterRow(
                      poster: item.film.poster,
                      onTap: () => _play(item),
                      actions: [
                        PhoneRowButton(
                          icon: LucideIcons.ellipsisVertical,
                          label: MaterialLocalizations.of(context).showMenuTooltip,
                          onTap: () => _openActions(item),
                        ),
                      ],
                      children: [
                        Text(
                          item.film.title,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                        ),
                        if (original.isNotEmpty) Text(original, style: const TextStyle(fontSize: 14)),
                        if (item.bytes > 0)
                          Text(
                            formatBytes(item.bytes),
                            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
                          ),
                      ],
                    ),
                    if (item.unfinished.isNotEmpty) _PhoneTasks(item: item),
                  ],
                );
              },
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(isTvProvider)) return PhonePage(child: _buildPhone());
    final List<DownloadedFilm> films = ref.watch(downloadedFilmsProvider);
    if (!ref.watch(downloadsProvider.select((s) => s.loaded))) {
      return Center(child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.text));
    }
    if (films.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            InfoBlock(
              title: t('No downloads'),
              subtitle: t('You have not downloaded any films yet'),
            ),
            TvButton(
              label: t('Refresh downloads'),
              icon: LucideIcons.refreshCw,
              autofocus: _takesFocus(context),
              onPressed: () => ref.read(downloadsProvider.notifier).refresh(),
            ),
            TvButton(
              label: t('Find downloads'),
              icon: LucideIcons.folderSearch,
              onPressed: () => findLostDownloads(context, ref),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // A focused row grows around its centre: the padding keeps that inside the view.
        const double bleed = (_zoom - 1) / 2;
        final double padV = math.max(24, constraints.maxHeight / _rowsOnScreen * bleed);
        final double padH = math.max(24, constraints.maxWidth * bleed);
        final double rowHeight = (constraints.maxHeight - padV * 2) / _rowsOnScreen - _gap;
        return TvBackToTop(
          child: ListView.separated(
            padding: EdgeInsets.fromLTRB(padH, padV, padH, math.max(padV, rowHeight * bleed + 24)),
            scrollCacheExtent: ScrollCacheExtent.pixels(rowHeight * 2),
            itemCount: films.length,
            separatorBuilder: (_, _) => const SizedBox(height: _gap),
            itemBuilder: (context, index) {
              final DownloadedFilm item = films[index];
              return SizedBox(
                key: ValueKey(item.film.id),
                height: rowHeight,
                child: ZoomRow(
                  zoom: _zoom,
                  children: [
                    Expanded(
                      child: TvFocusable(
                        focusNode: _nodeFor(item.film.id),
                        autofocus: index == 0 && _takesFocus(context),
                        onSelect: () => _play(item),
                        builder: (context, focused) => _FilmRow(item: item, focused: focused),
                      ),
                    ),
                    RoundIconButton(icon: LucideIcons.ellipsisVertical, onPressed: () => _openActions(item)),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// The files of [item] still being downloaded, below the film on a phone.
class _PhoneTasks extends StatelessWidget {
  const _PhoneTasks({required this.item});

  final DownloadedFilm item;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(28, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            for (final DownloadEntry entry in item.unfinished)
              _TaskRow(key: ValueKey(entry.id), entry: entry, autofocus: false),
          ],
        ),
      );
}

class _FilmRow extends StatelessWidget {
  const _FilmRow({required this.item, required this.focused});

  final DownloadedFilm item;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final String? original = item.film.originalTitle;
    return PosterRowView(
      poster: item.film.poster,
      focused: focused,
      children: [
        Text(
          item.film.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        if (original?.isNotEmpty ?? false)
          Text(original!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
        if (item.bytes > 0)
          Text(
            formatBytes(item.bytes),
            style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
        if (item.unfinished.isNotEmpty) _FilmProgress(entries: item.unfinished),
      ],
    );
  }
}

/// How far what is still missing of a film got, all its files together.
class _FilmProgress extends ConsumerWidget {
  const _FilmProgress({required this.entries});

  final List<DownloadEntry> entries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Map<String, int> sizes = ref.watch(downloadsProvider.select((s) => s.sizes));
    final Map<String, DownloadTask> all = ref.watch(downloadTasksProvider);
    final List<DownloadTask> tasks = [for (final e in entries) _taskOf(e, all, sizes)];
    final bool running = tasks.any((task) => task.isActive);
    // Files whose size is not known yet (still queued) count as average ones: empty.
    final double fraction = tasks.fold<double>(0, (sum, task) => sum + task.fraction) / tasks.length;
    final String status = running
        ? t('Downloading')
        : tasks.any((task) => task.status == DownloadStatus.failed)
            ? t('Failed to download the file')
            : t('Paused');
    return Row(
      spacing: 12,
      children: [
        Text(
          [
            status,
            '${(fraction * 100).floor()}%',
            if (tasks.length > 1) '(${tasks.length})',
          ].join(' '),
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240),
            child: _Bar(fraction: fraction),
          ),
        ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.fraction});

  final double fraction;

  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
        value: fraction,
        minHeight: 4,
        borderRadius: const BorderRadius.all(Radius.circular(2)),
        color: AppColors.secondary,
        backgroundColor: const Color(0xFF8B8B8B),
      );
}

Future<void> _showTasksDialog(BuildContext context, String filmId) => showTvDialog<void>(
      context,
      label: t('Downloading'),
      maxWidth: 640,
      builder: (context) => _TasksDialog(filmId: filmId),
    );

/// The unfinished files of a film, each with its progress and controls.
class _TasksDialog extends ConsumerStatefulWidget {
  const _TasksDialog({required this.filmId});

  final String filmId;

  @override
  ConsumerState<_TasksDialog> createState() => _TasksDialogState();
}

class _TasksDialogState extends ConsumerState<_TasksDialog> {
  final GlobalKey<TvFocusRegionState> _region = GlobalKey(debugLabel: 'download-tasks');

  @override
  Widget build(BuildContext context) {
    ref.listen(downloadedFilmsProvider, (_, _) {
      // The focused row may be the one that just finished or was deleted.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final TvFocusRegionState? region = _region.currentState;
        if (region != null && FocusManager.instance.primaryFocus is FocusScopeNode?) region.requestEntry();
      });
    });
    final List<DownloadEntry> entries = ref
            .watch(downloadedFilmsProvider)
            .where((f) => f.film.id == widget.filmId)
            .firstOrNull
            ?.unfinished ??
        const [];
    if (entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            InfoBlock(title: t('No active tasks'), subtitle: t('You have no active tasks')),
            TvButton(
              label: t('OK'),
              autofocus: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      );
    }
    return TvFocusRegion(
      key: _region,
      debugLabel: 'download-tasks',
      child: ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.all(20),
        itemCount: entries.length,
        separatorBuilder: (_, _) => const SizedBox(height: 16),
        itemBuilder: (context, index) => _TaskRow(
          key: ValueKey(entries[index].id),
          entry: entries[index],
          autofocus: index == 0,
        ),
      ),
    );
  }
}

class _TaskRow extends ConsumerWidget {
  const _TaskRow({super.key, required this.entry, required this.autofocus});

  final DownloadEntry entry;
  final bool autofocus;

  Future<void> _showLink(BuildContext context) => showTvDialog<void>(
        context,
        label: t('Download link'),
        maxWidth: 560,
        builder: (context) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Text(t('Download link'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              Text(
                entry.url,
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
              TvButton(
                label: t('Copy link'),
                icon: LucideIcons.copy,
                autofocus: true,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: entry.url));
                  Messages.show(t('Link copied'));
                },
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final DownloadsNotifier downloads = ref.read(downloadsProvider.notifier);
    final int? size = ref.watch(downloadsProvider.select((s) => s.sizes[entry.destination]));
    final DownloadTask task = ref.watch(downloadTasksProvider.select((tasks) => tasks[entry.id])) ??
        _taskOf(entry, const {}, {entry.destination: ?size});
    final bool failed = task.status == DownloadStatus.failed;
    final String progress = [
      formatBytes(task.downloaded),
      if (task.total > 0) ...[
        ' / ${formatBytes(task.total)}',
        '   ${(task.fraction * 100).floor()}%',
      ],
    ].join();
    final String? status = switch (task.status) {
      DownloadStatus.queued => t('Queued'),
      DownloadStatus.paused => t('Paused'),
      DownloadStatus.failed => downloadErrorMessage(task.error),
      _ => null,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(entry.label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  Text(progress, style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                  if (status != null)
                    Text(
                      status,
                      style: TextStyle(
                        fontSize: 13,
                        color: failed ? const Color(0xFFFF6B6B) : AppColors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
            // One button in the same place, so focus stays on it as the state changes.
            _IconAction(
              icon: failed
                  ? LucideIcons.rotateCcw
                  : task.isActive
                      ? LucideIcons.pause
                      : LucideIcons.play,
              autofocus: autofocus,
              onPressed: () => task.isActive ? downloads.pause(entry) : downloads.resume(entry),
            ),
            _IconAction(icon: LucideIcons.link, onPressed: () => _showLink(context)),
            _IconAction(icon: LucideIcons.trash2, onPressed: () => downloads.delete([entry])),
          ],
        ),
        _Bar(fraction: task.fraction),
      ],
    );
  }
}

class _IconAction extends StatelessWidget {
  const _IconAction({required this.icon, required this.onPressed, this.autofocus = false});

  final IconData icon;
  final VoidCallback onPressed;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => TvFocusable(
        autofocus: autofocus,
        onSelect: onPressed,
        ripple: const BorderRadius.all(Radius.circular(20)),
        builder: (context, focused) => Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: focused ? AppColors.focused : const Color(0x00000000),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 20, color: focused ? AppColors.textFocused : AppColors.text),
        ),
      );
}
