import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../core/i18n.dart';
import '../../core/messages.dart';
import '../../theme.dart';
import '../../tv/tv_focus_region.dart';
import '../../tv/tv_focusable.dart';
import '../poster_image.dart';
import '../tv_button.dart';
import '../tv_dialog.dart';
import 'comment_form.dart';
import 'comments_logic.dart';

const double _indentWidth = 16;
const double _avatarSize = 32;
const double _gap = 8;
const double _bubblePadding = 8;

/// Opens a film's comments (RN CommentsOverlay on TV): centered over the film page, or
/// as a panel on the right of the player ([side]), next to the narrowed picture.
Future<void> showCommentsDialog(BuildContext context, {required Film film, bool side = false}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: t('Comments'),
    barrierColor: side ? const Color(0x00000000) : const Color(0x99000000),
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (context, animation, secondaryAnimation) {
      final Size size = MediaQuery.sizeOf(context);
      return Align(
        alignment: side ? Alignment.centerRight : Alignment.center,
        child: SizedBox(
          width: size.width * (side ? 0.4 : 0.5),
          height: size.height,
          child: Material(
            color: AppColors.backgroundLight,
            borderRadius: side
                ? const BorderRadius.horizontal(left: Radius.circular(16))
                : const BorderRadius.all(Radius.circular(16)),
            child: TvFocusRegion(
              debugLabel: 'comments',
              child: CommentsPanel(film: film),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}

/// A film's comments, newest first, page by page (RN Comments on TV).
///
/// * OK on a comment reveals its spoilers.
/// * Holding OK opens Reply / Like (or likes it outright when posting is off).
/// * With posting on (signed in, and the "add comments" setting), a form on top.
///
/// A comment taller than the list is split into parts that are focused one by one,
/// as in the RN app: otherwise its end could never be scrolled into view.
class CommentsPanel extends ConsumerStatefulWidget {
  const CommentsPanel({super.key, required this.film});

  final Film film;

  @override
  ConsumerState<CommentsPanel> createState() => _CommentsPanelState();
}

class _CommentsPanelState extends ConsumerState<CommentsPanel> with CommentsLogic {
  @override
  Film get film => widget.film;

  final FocusNode _formNode = FocusNode(debugLabel: 'comments:form');

  /// Measured parts per comment, for one list width.
  final Map<String, List<List<CommentRun>>> _parts = {};
  double _partsWidth = 0;
  double _partsHeight = 0;

  @override
  void initState() {
    super.initState();
    loadMore();
  }

  @override
  void dispose() {
    _formNode.dispose();
    super.dispose();
  }

  @override
  void onCommentsLoaded() {
    if (comments.isEmpty && canPost) _formNode.requestFocus();
  }

  Future<void> _openActions(Comment comment) async {
    if (!canPost) {
      like(comment);
      return;
    }
    final bool liked = likesOf(comment).$2;
    final String? action = await showTvDialog<String>(
      context,
      label: comment.username,
      maxWidth: 360,
      builder: (context) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Text(
              comment.username,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 16, color: AppColors.textSecondary),
            ),
            TvButton(
              label: t('Reply'),
              icon: LucideIcons.reply,
              autofocus: true,
              onPressed: () => Navigator.of(context).pop('reply'),
            ),
            TvButton(
              label: liked ? t('Liked') : t('Like'),
              icon: LucideIcons.thumbsUp,
              onPressed: () => Navigator.of(context).pop('like'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'like') like(comment);
    if (action == 'reply') {
      await showTvDialog<void>(
        context,
        label: t('Reply'),
        maxWidth: 640,
        builder: (context) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(
                t('Reply to {{username}}', {'username': comment.username}),
                style: TextStyle(fontSize: 16, color: AppColors.textSecondary),
              ),
              CommentForm(
                placeholder: t('Write a reply'),
                autofocus: true,
                onSend: (text) async {
                  final bool posted = await post(text, replyTo: comment);
                  if (posted && context.mounted) Navigator.of(context).pop();
                  return posted;
                },
              ),
            ],
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool canPost = watchCanPost();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Above the list: the first thing the D-pad reaches on the way up.
          if (canPost)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: CommentForm(
                placeholder: t('Write a comment'),
                fieldNode: _formNode,
                onSend: post,
              ),
            ),
          Expanded(child: _buildList()),
        ],
      ),
    );
  }

  Widget _buildList() {
    if (comments.isEmpty) {
      if (error != null) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              Text(
                describeError(error!),
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary),
              ),
              TvButton(
                label: t('Retry'),
                icon: LucideIcons.refreshCw,
                autofocus: true,
                onPressed: () => loadMore(reset: true),
              ),
            ],
          ),
        );
      }
      if (loading || page == 0) {
        return Center(
          child: SizedBox.square(
            dimension: 32,
            child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.text),
          ),
        );
      }
      return Center(
        child: Text(t('No comments yet'), style: const TextStyle(fontSize: 16)),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth != _partsWidth || constraints.maxHeight != _partsHeight) {
          _parts.clear();
          _partsWidth = constraints.maxWidth;
          _partsHeight = constraints.maxHeight;
        }
        // Room a part's text may take: the list less the bubble's name and date lines.
        final double maxTextHeight = constraints.maxHeight - 96;
        final List<_Part> parts = [
          for (final Comment comment in comments)
            ..._partsOf(comment, constraints.maxWidth, maxTextHeight),
        ];
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: 24),
          itemCount: parts.length + (hasMore ? 1 : 0),
          itemBuilder: (context, index) {
            if (index == parts.length) {
              return Padding(
                padding: EdgeInsets.all(16),
                child: Center(
                  child: SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.text),
                  ),
                ),
              );
            }
            final _Part part = parts[index];
            final Comment comment = part.comment;
            final (int likes, bool liked) =
                likesOf(comment);
            return _CommentPart(
              key: ValueKey('${comment.id}:${part.index}'),
              part: part,
              likes: likes,
              liked: liked,
              revealed: revealed.contains(comment.id),
              autofocus: index == 0,
              onFocus: () {
                // The next page three comments before the end.
                if (index >= parts.length - 3) loadMore();
              },
              onSelect: () => setState(() => revealed.add(comment.id)),
              onLongSelect: () => _openActions(comment),
            );
          },
        );
      },
    );
  }

  List<_Part> _partsOf(Comment comment, double listWidth, double maxTextHeight) {
    final double textWidth =
        listWidth - comment.indent * _indentWidth - _avatarSize - _gap - _bubblePadding * 2;
    final List<List<CommentRun>> runs = _parts[comment.id] ??=
        _split(commentRuns(comment), textWidth, maxTextHeight);
    return [
      for (int i = 0; i < runs.length; i++)
        _Part(comment: comment, runs: runs[i], index: i, count: runs.length),
    ];
  }
}

/// Splits [runs] into parts whose text is at most [maxHeight] tall at [width], cutting
/// at line starts.
List<List<CommentRun>> _split(List<CommentRun> runs, double width, double maxHeight) {
  if (width <= 0 || maxHeight <= 0) return [runs];
  final TextPainter painter = TextPainter(
    text: commentSpan(runs, revealed: true),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: width);
  try {
    if (painter.height <= maxHeight) return [runs];
    final List<int> cuts = [];
    double top = 0;
    double partTop = 0;
    for (final LineMetrics line in painter.computeLineMetrics()) {
      if (top + line.height - partTop > maxHeight && top > partTop) {
        cuts.add(painter.getPositionForOffset(Offset(0, top + line.height / 2)).offset);
        partTop = top;
      }
      top += line.height;
    }
    final List<List<CommentRun>> parts = [];
    int start = 0;
    for (final int end in [...cuts, 1 << 30]) {
      final List<CommentRun> part = _slice(runs, start, end);
      if (part.any((r) => r.text.trim().isNotEmpty)) parts.add(part);
      start = end;
    }
    return parts.isEmpty ? [runs] : parts;
  } finally {
    painter.dispose();
  }
}

/// The runs between character offsets [start] and [end] of their joined text, without
/// the line breaks a cut leaves at the edges.
List<CommentRun> _slice(List<CommentRun> runs, int start, int end) {
  final List<CommentRun> result = [];
  int offset = 0;
  for (final CommentRun run in runs) {
    final int from = (start - offset).clamp(0, run.text.length);
    final int to = (end - offset).clamp(0, run.text.length);
    if (to > from) result.add(CommentRun(run.type, run.text.substring(from, to)));
    offset += run.text.length;
  }
  while (result.isNotEmpty && result.first.text.trim().isEmpty) {
    result.removeAt(0);
  }
  while (result.isNotEmpty && result.last.text.trim().isEmpty) {
    result.removeLast();
  }
  return result;
}

class _Part {
  const _Part({required this.comment, required this.runs, required this.index, required this.count});

  final Comment comment;
  final List<CommentRun> runs;
  final int index;
  final int count;

  bool get isFirst => index == 0;
  bool get isLast => index == count - 1;
}

class _CommentPart extends StatelessWidget {
  const _CommentPart({
    super.key,
    required this.part,
    required this.likes,
    required this.liked,
    required this.revealed,
    required this.autofocus,
    required this.onFocus,
    required this.onSelect,
    required this.onLongSelect,
  });

  final _Part part;
  final int likes;
  final bool liked;
  final bool revealed;
  final bool autofocus;
  final VoidCallback onFocus;
  final VoidCallback onSelect;
  final VoidCallback onLongSelect;

  @override
  Widget build(BuildContext context) {
    final Comment comment = part.comment;
    return TvFocusable(
      autofocus: autofocus,
      onFocus: onFocus,
      onSelect: onSelect,
      onLongSelect: onLongSelect,
      builder: (context, focused) => Padding(
        padding: EdgeInsets.only(left: comment.indent * _indentWidth, bottom: _gap),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: _gap,
          children: [
            SizedBox.square(
              dimension: _avatarSize,
              child: part.isFirst && comment.avatar.isNotEmpty
                  ? PosterImage(url: comment.avatar, width: _avatarSize, height: _avatarSize, circle: true)
                  : null,
            ),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(_bubblePadding),
                decoration: BoxDecoration(
                  color: focused ? AppColors.backgroundLighter : AppColors.button,
                  borderRadius: const BorderRadius.all(Radius.circular(12)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    if (part.isFirst) Text(comment.username, style: commentSmallStyle),
                    Text.rich(commentSpan(part.runs, revealed: revealed)),
                    if (part.isLast)
                      Row(
                        children: [
                          Expanded(child: Text(comment.date, style: commentSmallStyle)),
                          if (likes > 0) ...[
                            Text(
                              '$likes',
                              style: commentSmallStyle.copyWith(
                                color: liked ? AppColors.secondary : null,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              LucideIcons.thumbsUp,
                              size: 16,
                              color: liked ? AppColors.secondary : AppColors.textSecondary,
                            ),
                          ],
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
