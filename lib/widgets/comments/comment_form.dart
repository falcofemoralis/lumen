import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n.dart';
import '../tv_button.dart';
import '../tv_text_field.dart';
import 'comments_logic.dart';

/// Writes a comment or a reply (RN CommentForm on TV): the text with a Send button, and
/// a row of formatting tags under it.
class CommentForm extends StatefulWidget {
  const CommentForm({
    super.key,
    required this.placeholder,
    required this.onSend,
    this.fieldNode,
    this.autofocus = false,
  });

  final String placeholder;

  /// Posts the text; true once posted, which clears the form. The text stays otherwise,
  /// for another try.
  final Future<bool> Function(String text) onSend;

  final FocusNode? fieldNode;
  final bool autofocus;

  @override
  State<CommentForm> createState() => _CommentFormState();
}

class _CommentFormState extends State<CommentForm> {
  final TextEditingController _controller = TextEditingController();
  final GlobalKey<TvTextFieldState> _fieldKey = GlobalKey();
  bool _sending = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending || _controller.text.trim().isEmpty) return;
    setState(() => _sending = true);
    final bool posted = await widget.onSend(_controller.text);
    if (!mounted) return;
    setState(() => _sending = false);
    if (posted) _controller.clear();
  }

  /// A remote can hardly select, so mostly an empty pair goes in at the caret, and typing
  /// carries on inside it.
  void _applyTag(String tag) {
    if (_sending) return;
    final TextEditingValue? value = applyCommentTag(_controller.value, tag);
    if (value == null) return;
    _controller.text = value.text;
    _fieldKey.currentState?.startEditing(caret: value.selection.baseOffset);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: TvTextField(
                key: _fieldKey,
                controller: _controller,
                placeholder: widget.placeholder,
                focusNode: widget.fieldNode,
                autofocus: widget.autofocus,
                height: 44,
                maxLength: kCommentMaxLength,
                textInputAction: TextInputAction.done,
              ),
            ),
            TvButton(
              label: t('Send'),
              icon: _sending ? LucideIcons.loaderCircle : LucideIcons.sendHorizontal,
              onPressed: _send,
            ),
          ],
        ),
        Row(
          spacing: 8,
          children: [
            for (final (String tag, IconData icon) in kCommentTags)
              TvButton(label: '', icon: icon, onPressed: () => _applyTag(tag)),
          ],
        ),
      ],
    );
  }
}
