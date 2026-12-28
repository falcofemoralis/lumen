import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../api/providers.dart';
import '../../core/config.dart';
import '../../core/i18n.dart';
import '../../core/local_comments.dart';
import '../../core/messages.dart';
import '../../core/session.dart';
import '../../theme.dart';

/// Loading, writing and liking a film's comments, for the TV and the phone list alike.
mixin CommentsLogic<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  Film get film;

  final List<Comment> comments = [];
  int page = 0;
  int _totalPages = 1;
  bool loading = false;
  Object? error;

  /// Comments whose spoilers were revealed.
  final Set<String> revealed = {};

  /// Likes changed here: count and whether this account likes it.
  final Map<String, (int, bool)> _likes = {};

  bool get hasMore => page < _totalPages;

  (int, bool) likesOf(Comment comment) =>
      _likes[comment.id] ?? (comment.likes, comment.isDisabled);

  static bool _posting(DeviceConfig config) =>
      config.flag(config.isTV ? 'commentPostingTV' : 'commentPostingMobile');

  /// Signed in, with writing comments switched on in the settings.
  bool get canPost => ref.read(sessionProvider) && _posting(ref.read(configProvider));

  /// The same, for build.
  bool watchCanPost() =>
      ref.watch(sessionProvider) & ref.watch(configProvider.select(_posting));

  /// A page of comments has arrived.
  void onCommentsLoaded() {}

  Future<void> loadMore({bool reset = false}) async {
    if (loading || (!reset && !hasMore)) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final int next = reset ? 1 : page + 1;
      final Paginated<Comment> result = await ref.read(apiProvider).getComments(film.id, next);
      if (!mounted) return;
      setState(() {
        if (reset) {
          comments.clear();
          _likes.clear();
        }
        comments.addAll(result.items);
        page = next;
        _totalPages = result.totalPages;
      });
      onCommentsLoaded();
    } catch (failure) {
      if (mounted) setState(() => error = failure);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  /// RN handlePostComment: the site gives the new comment no id or date, so the first
  /// page is read again. True once posted, so the form can clear itself.
  Future<bool> post(String text, {Comment? replyTo}) async {
    final String message = text.trim();
    if (message.isEmpty) return false;
    try {
      final String notice =
          await ref.read(apiProvider).postComment(film.id, message, replyToId: replyTo?.id);
      ref
          .read(localCommentsProvider.notifier)
          .add(film, message, replyToUsername: replyTo?.username);
      Messages.show(notice.isNotEmpty ? notice : t('Comment posted'));
      loadMore(reset: true);
      return true;
    } catch (failure) {
      Messages.error(failure);
      return false;
    }
  }

  Future<void> like(Comment comment) async {
    if (!ref.read(sessionProvider)) return;
    Messages.show(t('Liked'));
    try {
      final LikeResult result = await ref.read(apiProvider).postLike(comment.id);
      if (!mounted) return;
      final (int likes, _) = likesOf(comment);
      setState(() => _likes[comment.id] = (likes + (result.isPlus ? 1 : -1), result.isPlus));
    } catch (failure) {
      Messages.error(failure);
    }
  }
}

/// Covers a hidden spoiler; stands out on a comment both focused and not.
const Color _spoilerMask = Color(0xFF858585);

TextStyle get commentTextStyle => TextStyle(fontSize: 16, height: 1.3, color: AppColors.text);
TextStyle get commentSmallStyle => TextStyle(fontSize: 13, color: AppColors.textSecondary);

/// A piece of a comment's text with one look; line breaks are '\n' in regular runs.
class CommentRun {
  const CommentRun(this.type, this.text);

  final CommentTextType type;
  final String text;
}

List<CommentRun> commentRuns(Comment comment) => [
      for (final CommentText t in comment.text)
        if (t.type == CommentTextType.lineBreak)
          const CommentRun(CommentTextType.regular, '\n')
        else if (t.text.isNotEmpty)
          CommentRun(t.type, t.text),
    ];

/// [mask]: the color hidden spoilers are covered with.
TextSpan commentSpan(List<CommentRun> runs, {required bool revealed, Color mask = _spoilerMask}) {
  return TextSpan(
    style: commentTextStyle,
    children: [
      for (final CommentRun run in runs)
        TextSpan(
          text: run.text,
          style: switch (run.type) {
            CommentTextType.bold => const TextStyle(fontWeight: FontWeight.w700),
            CommentTextType.inclined => const TextStyle(fontStyle: FontStyle.italic),
            CommentTextType.underline => const TextStyle(decoration: TextDecoration.underline),
            CommentTextType.crossed => const TextStyle(decoration: TextDecoration.lineThrough),
            CommentTextType.spoiler when !revealed => TextStyle(
                color: mask,
                backgroundColor: mask,
              ),
            _ => null,
          },
        ),
    ],
  );
}

/// The longest comment the site takes (RN COMMENT_MAX_LENGTH).
const int kCommentMaxLength = 5000;

/// The BBCode the site reads back out of a comment's body (RN COMMENT_TAGS).
const List<(String, IconData)> kCommentTags = [
  ('b', LucideIcons.bold),
  ('i', LucideIcons.italic),
  ('u', LucideIcons.underline),
  ('s', LucideIcons.strikethrough),
  ('spoiler', LucideIcons.eyeOff),
];

/// Wraps the selection in the tag; with nothing selected an empty pair goes in at the
/// caret, to type into. Null when the comment would get too long.
TextEditingValue? applyCommentTag(TextEditingValue value, String tag) {
  final String open = '[$tag]';
  final String close = '[/$tag]';
  final String text = value.text;
  final TextSelection selection = value.selection;
  final int start = selection.isValid ? selection.start : text.length;
  final int end = selection.isValid ? selection.end : text.length;
  if (text.length + open.length + close.length > kCommentMaxLength) return null;
  return TextEditingValue(
    text: '${text.substring(0, start)}$open${text.substring(start, end)}$close'
        '${text.substring(end)}',
    selection: TextSelection.collapsed(
      offset: start == end ? start + open.length : end + open.length + close.length,
    ),
  );
}
