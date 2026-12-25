import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../core/i18n.dart';
import '../theme.dart';
import '../tv/tv_focusable.dart';
import '../widgets/phone_sheet.dart';
import '../widgets/press_ripple.dart';
import '../widgets/tv_button.dart';
import '../widgets/tv_dialog.dart';

const Duration _fade = Duration(milliseconds: 120);

/// Marks a schedule entry watched or not; false when it could not be done.
typedef ScheduleToggle = Future<bool> Function(ScheduleItem item);

/// The film's series of films, newest first; the film itself is red and leads nowhere
/// (RN FilmViewFranchiseItem).
class FranchiseList extends StatelessWidget {
  const FranchiseList({super.key, required this.items, required this.onOpen});

  final List<FranchiseItem> items;
  final ValueChanged<FranchiseItem> onOpen;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final (int index, FranchiseItem item) in items.indexed)
          TvFocusable(
            onSelect: item.link.isEmpty ? null : () => onOpen(item),
            ripple: const BorderRadius.all(Radius.circular(8)),
            builder: (context, focused) {
              final Color color = focused ? AppColors.textFocused : AppColors.text;
              final Color nameColor = item.link.isEmpty ? AppColors.secondary : color;
              return AnimatedContainer(
                duration: _fade,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                decoration: BoxDecoration(
                  color: focused ? AppColors.focused : const Color(0x00000000),
                  borderRadius: const BorderRadius.all(Radius.circular(8)),
                ),
                child: DefaultTextStyle.merge(
                  style: TextStyle(fontSize: 14, color: color),
                  child: Row(
                    spacing: 12,
                    children: [
                      Text('${items.length - index}', style: TextStyle(color: nameColor)),
                      Expanded(child: Text(item.name, style: TextStyle(color: nameColor))),
                      Text(item.year),
                      Text(item.rating),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

/// How many released episodes the page itself lists; the rest are in the full schedule.
const int _releasedOnPage = 5;

/// The upcoming episodes and the last few released ones of the newest season, and a
/// button for the full schedule (RN renderSchedule).
class ScheduleSection extends StatelessWidget {
  const ScheduleSection({
    super.key,
    required this.schedule,
    required this.onToggle,
    required this.onShowAll,
    this.phone = false,
  });

  final List<Schedule> schedule;
  final bool phone;
  final ScheduleToggle onToggle;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    final List<ScheduleItem> visible = [];
    for (final ScheduleItem item in schedule.first.items) {
      if (!item.isReleased || visible.length < _releasedOnPage) visible.add(item);
    }
    return Column(
      crossAxisAlignment: phone ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
      children: [
        for (final ScheduleItem item in visible)
          ScheduleRow(item: item, onToggle: onToggle, onPage: phone),
        const SizedBox(height: 4),
        if (phone)
          PressRipple(
            onTap: onShowAll,
            color: AppColors.button,
            borderRadius: const BorderRadius.all(Radius.circular(23)),
            child: SizedBox(
              height: 46,
              child: Center(
                child: Text(
                  t('View full schedule'),
                  style: TextStyle(fontSize: 14, color: AppColors.text),
                ),
              ),
            ),
          )
        else
          TvButton(label: t('View full schedule'), onPressed: onShowAll),
      ],
    );
  }
}

/// One episode: its name and date, and either when it comes out or a check that marks it
/// watched (RN FilmViewScheduleItem).
class ScheduleRow extends StatefulWidget {
  const ScheduleRow({
    super.key,
    required this.item,
    required this.onToggle,
    this.onPage = false,
  });

  final ScheduleItem item;
  final ScheduleToggle onToggle;

  /// On a phone's film page, which is darker than a dialog and narrower than a TV.
  final bool onPage;

  @override
  State<ScheduleRow> createState() => _ScheduleRowState();
}

class _ScheduleRowState extends State<ScheduleRow> {
  bool _busy = false;

  Future<void> _toggle() async {
    if (_busy) return;
    setState(() => _busy = true);
    await widget.onToggle(widget.item);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final ScheduleItem item = widget.item;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: TvFocusable(
        onSelect: item.isReleased ? _toggle : null,
        ripple: const BorderRadius.all(Radius.circular(16)),
        builder: (context, focused) {
          final Color color = focused ? AppColors.textFocused : AppColors.text;
          return AnimatedContainer(
            duration: _fade,
            padding: EdgeInsets.all(widget.onPage ? 12 : 16),
            decoration: BoxDecoration(
              color: focused
                  ? AppColors.focused
                  : widget.onPage
                  ? AppColors.backgroundLight
                  : AppColors.button,
              borderRadius: const BorderRadius.all(Radius.circular(16)),
            ),
            child: DefaultTextStyle.merge(
              style: TextStyle(fontSize: 14, color: color),
              child: Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(item.episodeName),
                        if (item.episodeNameOriginal case final String original
                            when original.isNotEmpty)
                          Text(original),
                        Row(children: [Expanded(child: Text(item.name)), Text(item.date)]),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: widget.onPage ? 60 : 80,
                    child: Center(
                      child: !item.isReleased
                          ? Text(item.releaseDate ?? '', textAlign: TextAlign.center)
                          : _busy
                              ? SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2.5, color: color),
                                )
                              : Icon(
                                  LucideIcons.circleCheck,
                                  size: 24,
                                  color: item.isWatched ? AppColors.secondary : color,
                                ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Every season's episodes, a season unfolding on OK (RN FilmViewScheduleOverlay).
/// [schedule] is read again after every toggle.
Future<void> showScheduleDialog(
  BuildContext context, {
  required List<Schedule> Function() schedule,
  required ScheduleToggle onToggle,
}) {
  return showTvDialog<void>(
    context,
    label: t('Schedule'),
    side: true,
    maxWidth: MediaQuery.sizeOf(context).width * 0.5,
    builder: (context) => _ScheduleDialog(schedule: schedule, onToggle: onToggle),
  );
}

/// The same in a phone's bottom sheet.
Future<void> showScheduleSheet(
  BuildContext context, {
  required List<Schedule> Function() schedule,
  required ScheduleToggle onToggle,
}) {
  return showPhoneSheet<void>(
    context,
    title: t('Schedule'),
    builder: (context, controller) =>
        _ScheduleDialog(schedule: schedule, onToggle: onToggle, controller: controller),
  );
}

class _ScheduleDialog extends StatefulWidget {
  const _ScheduleDialog({required this.schedule, required this.onToggle, this.controller});

  final List<Schedule> Function() schedule;
  final ScheduleToggle onToggle;

  /// Given by a sheet, which has a height of its own.
  final ScrollController? controller;

  @override
  State<_ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<_ScheduleDialog> {
  final Set<int> _open = {};

  Future<bool> _toggle(ScheduleItem item) async {
    final bool done = await widget.onToggle(item);
    if (mounted) setState(() {});
    return done;
  }

  @override
  Widget build(BuildContext context) {
    // One flat lazy list: a long show has hundreds of episodes.
    final List<Widget Function()> rows = [
      for (final (int index, Schedule season) in widget.schedule().indexed) ...[
        () => FoldingHeader(
              title: season.name,
              open: _open.contains(index),
              autofocus: index == 0,
              onSelect: () => setState(() {
                if (!_open.remove(index)) _open.add(index);
              }),
            ),
        if (_open.contains(index))
          for (final ScheduleItem item in season.items)
            () => ScheduleRow(key: ValueKey('$index:${item.id}:${item.name}'), item: item, onToggle: _toggle),
      ],
    ];
    return ListView.builder(
      controller: widget.controller,
      shrinkWrap: widget.controller == null,
      padding: const EdgeInsets.all(16) +
          EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      itemCount: rows.length,
      itemBuilder: (context, index) => rows[index](),
    );
  }
}

List<(String, List<InfoListItem>)> _infoGroups(Film film) => [
  (t('Included in the lists'), film.includedIn),
  (t('From collections'), film.fromCollections),
].where((group) => group.$2.isNotEmpty).toList();

/// "(3 место)" on the page
String _infoPosition(InfoListItem item) =>
    (item.position ?? '').replaceAll(RegExp(r'[(),]'), '').trim();

/// The site lists and collections the film is in, all of them in view: how a phone shows them
/// (RN FilmViewInfoListOverlay).
class IncludedInCards extends StatelessWidget {
  const IncludedInCards({super.key, required this.film, required this.onOpen});

  final Film film;
  final ValueChanged<InfoListItem> onOpen;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 20,
      children: [
        for (final (String title, List<InfoListItem> items) in _infoGroups(film))
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  _Badge(text: '${items.length}', color: AppColors.backgroundLight),
                ],
              ),
              Material(
                color: AppColors.backgroundLight,
                borderRadius: const BorderRadius.all(Radius.circular(16)),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final (int index, InfoListItem item) in items.indexed) ...[
                      if (index > 0)
                        Divider(
                          height: 1,
                          thickness: 1,
                          indent: 12,
                          endIndent: 12,
                          color: AppColors.darkBorder,
                        ),
                      _buildItem(item),
                    ],
                  ],
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildItem(InfoListItem item) {
    final String position = _infoPosition(item);
    return PressRipple(
      onTap: item.link.isEmpty ? null : () => onOpen(item),
      borderRadius: BorderRadius.zero,
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Row(
          spacing: 8,
          children: [
            Expanded(
              child: Text(
                item.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, color: AppColors.text),
              ),
            ),
            if (position.isNotEmpty) _Badge(text: position, color: AppColors.surfaceHigh),
            Icon(LucideIcons.chevronRight, size: 20, color: AppColors.textSecondary),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 24),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color,
      borderRadius: const BorderRadius.all(Radius.circular(99)),
    ),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
    ),
  );
}

/// The same as two folding groups, for the remote.
class IncludedInSection extends StatefulWidget {
  const IncludedInSection({super.key, required this.film, required this.onOpen});

  final Film film;
  final ValueChanged<InfoListItem> onOpen;

  @override
  State<IncludedInSection> createState() => _IncludedInSectionState();
}

class _IncludedInSectionState extends State<IncludedInSection> {
  final Set<String> _open = {};

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (String title, List<InfoListItem> items) in _infoGroups(widget.film)) ...[
          FoldingHeader(
            title: title,
            open: _open.contains(title),
            onSelect: () => setState(() {
              if (!_open.remove(title)) _open.add(title);
            }),
          ),
          if (_open.contains(title))
            for (final InfoListItem item in items)
              _InfoListRow(item: item, onSelect: () => widget.onOpen(item)),
        ],
      ],
    );
  }
}

class _InfoListRow extends StatelessWidget {
  const _InfoListRow({required this.item, required this.onSelect});

  final InfoListItem item;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final String position = _infoPosition(item);
    return Padding(
      padding: const EdgeInsets.only(left: 16, bottom: 8),
      child: TvFocusable(
        onSelect: item.link.isEmpty ? null : onSelect,
        ripple: const BorderRadius.all(Radius.circular(12)),
        builder: (context, focused) => AnimatedContainer(
          duration: _fade,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: focused ? AppColors.focused : AppColors.button,
            borderRadius: const BorderRadius.all(Radius.circular(12)),
          ),
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: Text(
                  item.name,
                  style: TextStyle(
                    fontSize: 14,
                    color: focused ? AppColors.textFocused : AppColors.text,
                  ),
                ),
              ),
              if (position.isNotEmpty)
                Text(
                  position,
                  style: TextStyle(
                    fontSize: 12,
                    color: focused ? AppColors.textFocused : AppColors.textSecondary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A row that unfolds what is under it (RN ThemedAccordion).
class FoldingHeader extends StatelessWidget {
  const FoldingHeader({
    super.key,
    required this.title,
    required this.open,
    required this.onSelect,
    this.autofocus = false,
  });

  final String title;
  final bool open;
  final VoidCallback onSelect;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TvFocusable(
        autofocus: autofocus,
        onSelect: onSelect,
        ripple: const BorderRadius.all(Radius.circular(12)),
        builder: (context, focused) {
          final Color color = focused ? AppColors.textFocused : AppColors.text;
          return AnimatedContainer(
            duration: _fade,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: focused ? AppColors.focused : AppColors.button,
              borderRadius: const BorderRadius.all(Radius.circular(12)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: color),
                  ),
                ),
                Icon(open ? LucideIcons.chevronUp : LucideIcons.chevronDown, size: 22, color: color),
              ],
            ),
          );
        },
      ),
    );
  }
}
