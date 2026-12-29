import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../app/routes.dart';
import '../core/config.dart';
import '../core/dates.dart';
import '../core/i18n.dart';
import '../core/local_comments.dart';
import '../theme.dart';
import '../tv/tv_back_to_top.dart';
import '../tv/tv_focus_region.dart';
import '../tv/tv_focusable.dart';
import '../widgets/login_form.dart' show InfoBlock;
import '../widgets/phone_poster_row.dart';
import '../widgets/tv_dialog.dart';
import '../widgets/zoom_row.dart';
import 'film_screen.dart';

const int _rowsOnScreen = 3;
const double _zoom = 1.1;
const double _gap = 8;
const double _fontSize = 15;
const double _lineHeight = 19;

/// The comments posted from this device (RN MyCommentsScreen), newest first. OK
/// opens the film; the bin forgets the comment here, it stays on the site.
class MyCommentsScreen extends ConsumerStatefulWidget {
  const MyCommentsScreen({super.key});

  @override
  ConsumerState<MyCommentsScreen> createState() => _MyCommentsScreenState();
}

class _MyCommentsScreenState extends ConsumerState<MyCommentsScreen> {
  /// The film part of every row, to hand focus over when a row goes away.
  final Map<String, FocusNode> _nodes = {};

  @override
  void dispose() {
    for (final FocusNode node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  FocusNode _nodeFor(LocalComment item) =>
      _nodes.putIfAbsent(item.id, () => FocusNode(debugLabel: 'comment:${item.id}'));

  void _open(LocalComment item) {
    final FilmCard card = FilmCard(
      id: item.filmId,
      link: item.link,
      type: FilmType.film,
      poster: item.poster,
      title: item.title,
      subtitle: '',
    );
    Navigator.of(context).push(tvRoute<void>(FilmScreen(card: card), safeArea: false));
  }

  Future<void> _forget(LocalComment item) async {
    final bool confirmed = await showTvConfirm(
      context,
      title: t('Are you sure?'),
      message: t('The comment stays on the site, only this device forgets it.'),
      confirmLabel: t('Forget'),
    );
    if (!confirmed || !mounted) return;
    final int index = ref.read(localCommentsProvider).indexWhere((c) => c.id == item.id);
    ref.read(localCommentsProvider.notifier).remove(item.id);
    final List<LocalComment> left = ref.read(localCommentsProvider);
    if (index < 0 || left.isEmpty || !ref.read(isTvProvider)) return;
    // Focus moves on to the row that took its place (or the one above at the end).
    final FocusNode next = _nodeFor(left[math.min(index, left.length - 1)]);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) next.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final List<LocalComment> items = ref.watch(localCommentsProvider);
    final Widget empty = Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: InfoBlock(
          title: t('No comments yet'),
          subtitle: t('Comments you post are saved here on this device'),
        ),
      ),
    );
    if (!ref.watch(isTvProvider)) {
      return PhonePage(child: items.isEmpty ? empty : _buildPhone(items));
    }
    return Scaffold(
      body: items.isEmpty
          ? empty
          : TvFocusRegion(debugLabel: 'my-comments', child: _buildList(items)),
    );
  }

  Widget _buildPhone(List<LocalComment> items) {
    final TextStyle small = TextStyle(fontSize: 14, color: AppColors.textSecondary);
    return ListView.separated(
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top, bottom: 24),
      itemCount: items.length,
      separatorBuilder: (_, _) => const PhoneRowDivider(),
      itemBuilder: (context, index) {
        final LocalComment item = items[index];
        return PhonePosterRow(
          key: ValueKey(item.id),
          poster: item.poster,
          onTap: () => _open(item),
          actions: [
            PhoneRowButton(
              icon: LucideIcons.trash2,
              label: t('Forget'),
              onTap: () => _forget(item),
            ),
          ],
          children: [
            Text(item.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            Text(formatDateTime(DateTime.fromMillisecondsSinceEpoch(item.createdAt)), style: small),
            if (item.replyToUsername case final String username)
              Text(t('Reply to {{username}}', {'username': username}), style: small),
            Text.rich(
              TextSpan(children: parseCommentTags(item.text)),
              style: const TextStyle(fontSize: 16),
            ),
          ],
        );
      },
    );
  }

  Widget _buildList(List<LocalComment> items) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // A focused row grows around its centre: the padding keeps that inside the view.
        const double bleed = (_zoom - 1) / 2;
        final double padV = math.max(24, constraints.maxHeight / _rowsOnScreen * bleed);
        final double padH = math.max(24, constraints.maxWidth * bleed);
        final double rowHeight = (constraints.maxHeight - padV * 2) / _rowsOnScreen - _gap;
        return TvBackToTop(
          child: ListView.builder(
            padding: EdgeInsets.fromLTRB(padH, padV, padH, math.max(padV, rowHeight * bleed + 24)),
            itemExtent: rowHeight + _gap,
            itemCount: items.length,
            itemBuilder: (context, index) {
              final LocalComment item = items[index];
              return Padding(
                key: ValueKey(item.id),
                padding: const EdgeInsets.only(bottom: _gap),
                child: ZoomRow(
                  zoom: _zoom,
                  children: [
                    Expanded(
                      child: TvFocusable(
                        focusNode: _nodeFor(item),
                        autofocus: index == 0,
                        onSelect: () => _open(item),
                        builder: (context, focused) => _CommentView(item: item, focused: focused),
                      ),
                    ),
                    RoundIconButton(icon: LucideIcons.trash2, onPressed: () => _forget(item)),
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

class _CommentView extends StatelessWidget {
  const _CommentView({required this.item, required this.focused});

  final LocalComment item;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    TextStyle small = TextStyle(fontSize: 14, color: AppColors.textSecondary);
    return PosterRowView(
      poster: item.poster,
      focused: focused,
      children: [
        Text(
          item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        Text(formatDateTime(DateTime.fromMillisecondsSinceEpoch(item.createdAt)), style: small),
        if (item.replyToUsername case final String username)
          Text(
            t('Reply to {{username}}', {'username': username}),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: small,
          ),
        Flexible(
          // As many whole lines as the row has room for.
          child: LayoutBuilder(
            builder: (context, constraints) => Text.rich(
              TextSpan(children: parseCommentTags(item.text)),
              maxLines: (constraints.maxHeight / _lineHeight).floor().clamp(1, 3),
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: _fontSize, height: _lineHeight / _fontSize),
            ),
          ),
        ),
      ],
    );
  }
}

final RegExp _tagPattern = RegExp(r'\[(/?)(b|i|u|s|spoiler)\]', caseSensitive: false);

/// The raw text of a posted comment with its BBCode turned into styles (RN
/// parseCommentTags). Tags nest; unpaired ones are dropped and their text kept. A
/// spoiler is shown openly: one's own comment has nothing to give away.
List<TextSpan> parseCommentTags(String raw) {
  final List<TextSpan> spans = [];
  final List<String> open = [];
  int last = 0;

  void push(String text) {
    if (text.isEmpty) return;
    spans.add(TextSpan(
      text: text,
      style: TextStyle(
        fontWeight: open.contains('b') ? FontWeight.w700 : null,
        fontStyle: open.contains('i') ? FontStyle.italic : null,
        decoration: TextDecoration.combine([
          if (open.contains('u')) TextDecoration.underline,
          if (open.contains('s')) TextDecoration.lineThrough,
        ]),
      ),
    ));
  }

  for (final RegExpMatch match in _tagPattern.allMatches(raw)) {
    push(raw.substring(last, match.start));
    last = match.end;
    final String tag = match.group(2)!.toLowerCase();
    if (match.group(1)!.isEmpty) {
      open.add(tag);
    } else {
      // innermost first, so `[b][b]x[/b]y[/b]` keeps `y` bold
      final int index = open.lastIndexOf(tag);
      if (index >= 0) open.removeAt(index);
    }
  }
  push(raw.substring(last));
  return spans;
}
