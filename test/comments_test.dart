import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/api/models.dart';
import 'package:lumen/api/rezka/parsers.dart';

void main() {
  test('what marks a spoiler in the page is not part of the comment', () {
    final Comment comment = parseComments('''
<ol><li class="comments-tree-item" data-id="1" data-indent="0">
<div class="text"><div><!--dle_spoiler--><div class="title_spoiler"><a>spoiler</a></div>
<div class="text_spoiler"><!--spoiler_text-->hidden<!--spoiler_text_end--></div><!--/dle_spoiler--><br>shown</div></div>
</li></ol>''', '').items.single;
    expect(comment.text.map((t) => t.text).join().trim(), 'hiddenshown');
    expect(
      [for (final t in comment.text) if (t.type == CommentTextType.spoiler) t.text],
      ['hidden'],
    );
  });
}
