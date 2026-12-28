import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/models.dart';
import '../../core/i18n.dart';
import '../../core/messages.dart';
import '../../theme.dart';
import '../phone_sheet.dart';
import '../poster_image.dart';
import '../press_ripple.dart';
import '../tv_button.dart';
import 'comments_logic.dart';

/// Opens a film's comments on a phone (RN Comments in a bottom sheet).
Future<void> showPhoneComments(BuildContext context, {required Film film}) {
  final GlobalKey<_PhoneCommentsState> list = GlobalKey();
  final ValueNotifier<Comment?> replyTo = ValueNotifier(null);
  return showPhoneSheet<void>(
    context,
    title: t('Comments'),
    builder: (context, controller) =>
        PhoneComments(key: list, film: film, controller: controller, replyTo: replyTo),
    footer: _Composer(replyTo: replyTo, list: list),
  ).whenComplete(() {
    // After the closing animation, which still shows it.
    Future<void>.delayed(const Duration(seconds: 1), replyTo.dispose);
  });
}

/// The same beside the picture of the player: the right half of the screen.
Future<void> showPhoneCommentsPanel(BuildContext context, {required Film film}) {
  final GlobalKey<_PhoneCommentsState> list = GlobalKey();
  final ValueNotifier<Comment?> replyTo = ValueNotifier(null);
  final ScrollController controller = ScrollController();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: t('Comments'),
    barrierColor: const Color(0x00000000),
    transitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (context, animation, secondaryAnimation) => Align(
      alignment: Alignment.centerRight,
      child: FractionallySizedBox(
        widthFactor: 0.5,
        heightFactor: 1,
        child: Material(
          color: AppColors.backgroundLight,
          borderRadius: const BorderRadius.horizontal(left: Radius.circular(16)),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            left: false,
            bottom: false,
            child: Padding(
              padding: EdgeInsets.only(top: 16, bottom: MediaQuery.viewInsetsOf(context).bottom),
              child: MediaQuery.removePadding(
                context: context,
                removeLeft: true,
                removeRight: true,
                child: Column(
                  children: [
                    Expanded(
                      child: PhoneComments(
                        key: list,
                        film: film,
                        controller: controller,
                        replyTo: replyTo,
                      ),
                    ),
                    _Composer(replyTo: replyTo, list: list),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (context, animation, secondaryAnimation, child) => SlideTransition(
      position: Tween(begin: const Offset(0.5, 0), end: Offset.zero)
          .animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
      child: FadeTransition(opacity: animation, child: child),
    ),
  ).whenComplete(() {
    Future<void>.delayed(const Duration(seconds: 1), () {
      replyTo.dispose();
      controller.dispose();
    });
  });
}

/// The comments, newest first, page by page. A tap shows a comment's spoilers.
class PhoneComments extends ConsumerStatefulWidget {
  const PhoneComments({
    super.key,
    required this.film,
    required this.controller,
    required this.replyTo,
  });

  final Film film;
  final ScrollController controller;
  final ValueNotifier<Comment?> replyTo;

  @override
  ConsumerState<PhoneComments> createState() => _PhoneCommentsState();
}

class _PhoneCommentsState extends ConsumerState<PhoneComments> with CommentsLogic {
  @override
  Film get film => widget.film;

  @override
  void initState() {
    super.initState();
    loadMore();
  }

  Future<bool> _send(String text, Comment? replyTo) async {
    final bool posted = await post(text, replyTo: replyTo);
    if (posted && mounted && widget.controller.hasClients) widget.controller.jumpTo(0);
    return posted;
  }

  @override
  Widget build(BuildContext context) {
    final bool canPost = watchCanPost();
    final bool more = hasMore && comments.isNotEmpty;
    return CustomScrollView(
      controller: widget.controller,
      // Even while there is nothing to scroll: it is what drags the sheet.
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (comments.isEmpty)
          SliverFillRemaining(hasScrollBody: false, child: Center(child: _placeholder()))
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              16 + (canPost ? 0 : MediaQuery.paddingOf(context).bottom),
            ),
            sliver: SliverList.builder(
              itemCount: comments.length + (more ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == comments.length) {
                  if (error == null) {
                    // It being built means the end is near.
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && error == null) loadMore();
                    });
                  }
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Center(child: error == null ? const _Spinner() : _retry()),
                  );
                }
                final Comment comment = comments[index];
                return _PhoneComment(
                  key: ValueKey(comment.id),
                  comment: comment,
                  likes: likesOf(comment),
                  revealed: revealed.contains(comment.id),
                  onReveal: () => setState(() {
                    if (!revealed.remove(comment.id)) revealed.add(comment.id);
                  }),
                  onReply: canPost ? () => widget.replyTo.value = comment : null,
                  onLike: canPost ? () => like(comment) : null,
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _placeholder() {
    if (error != null) return _retry();
    if (loading || page == 0) return const _Spinner();
    return Text(t('No comments yet'), style: const TextStyle(fontSize: 16));
  }

  Widget _retry() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Text(
              describeError(error!),
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary),
            ),
            TvButton(label: t('Retry'), icon: LucideIcons.refreshCw, onPressed: loadMore),
          ],
        ),
      );
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: 28,
        child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.text),
      );
}

class _PhoneComment extends StatelessWidget {
  const _PhoneComment({
    super.key,
    required this.comment,
    required this.likes,
    required this.revealed,
    required this.onReveal,
    required this.onReply,
    required this.onLike,
  });

  final Comment comment;
  final (int, bool) likes;
  final bool revealed;
  final VoidCallback onReveal;

  /// Null when comments cannot be written.
  final VoidCallback? onReply;
  final VoidCallback? onLike;

  @override
  Widget build(BuildContext context) {
    final (int count, bool liked) = likes;
    final Color likeColor = liked ? AppColors.secondary : AppColors.text;
    final bool hasSpoiler = comment.text.any((t) => t.type == CommentTextType.spoiler);
    return Padding(
      // A long argument would be squeezed off a narrow screen.
      padding: EdgeInsets.only(left: 16.0 * comment.indent.clamp(0, 8), bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          SizedBox.square(
            dimension: 32,
            child: comment.avatar.isEmpty
                ? null
                : PosterImage(url: comment.avatar, width: 32, height: 32, circle: true),
          ),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.backgroundLight,
                borderRadius: const BorderRadius.all(Radius.circular(12)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(comment.username, style: commentSmallStyle),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: hasSpoiler ? onReveal : null,
                    child: Text.rich(commentSpan(
                      commentRuns(comment),
                      revealed: revealed,
                      mask: AppColors.button,
                    )),
                  ),
                  Row(
                    children: [
                      Expanded(child: Text(comment.date, style: commentSmallStyle)),
                      if (onReply != null)
                        _SmallAction(
                          icon: LucideIcons.reply,
                          text: t('Reply'),
                          color: AppColors.text,
                          onTap: onReply,
                        ),
                      if (count > 0 || onLike != null)
                        _SmallAction(
                          icon: LucideIcons.thumbsUp,
                          text: count > 0 ? '$count' : '',
                          color: likeColor,
                          onTap: onLike,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SmallAction extends StatelessWidget {
  const _SmallAction({
    required this.icon,
    required this.text,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String text;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return PressRipple(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Icon(icon, size: 16, color: color),
            if (text.isNotEmpty) Text(text, style: TextStyle(fontSize: 13, color: color)),
          ],
        ),
      ),
    );
  }
}

/// Writes a comment or a reply, below the list (RN CommentForm). Shown only to those who
/// can post.
class _Composer extends ConsumerStatefulWidget {
  const _Composer({required this.replyTo, required this.list});

  final ValueNotifier<Comment?> replyTo;
  final GlobalKey<_PhoneCommentsState> list;

  @override
  ConsumerState<_Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<_Composer> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _node = FocusNode(debugLabel: 'comment');
  bool _sending = false;
  Comment? _replyTo;

  /// Known once the list is there, one frame after this.
  bool _canPost = false;

  @override
  void initState() {
    super.initState();
    widget.replyTo.addListener(_onReplyTo);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _canPost = widget.list.currentState?.canPost ?? false);
    });
  }

  @override
  void dispose() {
    widget.replyTo.removeListener(_onReplyTo);
    _text.dispose();
    _node.dispose();
    super.dispose();
  }

  void _onReplyTo() {
    setState(() => _replyTo = widget.replyTo.value);
    if (_replyTo != null) _node.requestFocus();
  }

  Future<void> _send() async {
    if (_sending || _text.text.trim().isEmpty) return;
    setState(() => _sending = true);
    // The text stays when it could not be posted, for another try.
    final bool posted = await (widget.list.currentState?._send(_text.text, _replyTo) ??
        Future<bool>.value(false));
    if (!mounted) return;
    setState(() => _sending = false);
    if (!posted) return;
    _text.clear();
    widget.replyTo.value = null;
    _node.unfocus();
  }

  void _applyTag(String tag) {
    final TextEditingValue? value = applyCommentTag(_text.value, tag);
    if (value == null) return;
    _text.value = value;
    _node.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    if (!_canPost) return const SizedBox.shrink();
    final Comment? replyTo = _replyTo;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.backgroundLight,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            if (replyTo != null)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      t('Reply to {{username}}', {'username': replyTo.username}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: commentSmallStyle,
                    ),
                  ),
                  _SmallAction(
                    icon: LucideIcons.x,
                    text: '',
                    color: AppColors.text,
                    onTap: () => widget.replyTo.value = null,
                  ),
                ],
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceHigh,
                      borderRadius: const BorderRadius.all(Radius.circular(20)),
                    ),
                    child: TextField(
                      controller: _text,
                      focusNode: _node,
                      enabled: !_sending,
                      minLines: 1,
                      // On its side a phone has little room above the keyboard.
                      maxLines: MediaQuery.orientationOf(context) == Orientation.portrait ? 4 : 1,
                      textCapitalization: TextCapitalization.sentences,
                      inputFormatters: [LengthLimitingTextInputFormatter(kCommentMaxLength)],
                      style: TextStyle(fontSize: 16, color: AppColors.text),
                      cursorColor: AppColors.secondary,
                      decoration: InputDecoration.collapsed(
                        hintText: replyTo == null ? t('Write a comment') : t('Write a reply'),
                        hintStyle: TextStyle(fontSize: 16, color: AppColors.textSecondary),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: t('Send'),
                  onPressed: _sending ? null : _send,
                  icon: _sending
                      ? const _Spinner()
                      : Icon(LucideIcons.sendHorizontal, size: 22, color: AppColors.text),
                ),
              ],
            ),
            Row(
              children: [
                for (final (String tag, IconData icon) in kCommentTags)
                  PressRipple(
                    borderRadius: const BorderRadius.all(Radius.circular(99)),
                    onTap: _sending ? null : () => _applyTag(tag),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Icon(icon, size: 18, color: AppColors.text),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
