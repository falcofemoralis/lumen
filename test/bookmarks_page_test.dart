import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/api/models.dart';
import 'package:lumen/api/rezka/parsers.dart';

/// The site's bookmarks page: a category is (id, title, number of films), [open] the one shown.
String page(List<(String, String, int)> categories, {String? open, List<String> films = const []}) => '''
<html><head><title>Закладки</title></head><body><div class="b-favorites_content__cats_list">
${[
      for (final (id, title, count) in categories)
        '<div class="b-favorites_content__cats_list_item clearfix" data-cat_id="$id">'
            '<a class="b-favorites_content__cats_list_link${id == open ? ' active' : ''}" href="/favorites/$id/">'
            '<span class="name">$title</span> <span class="num-holder">(<b class="fb-1">$count</b>)</span></a></div>',
    ].join()}
</div><div class="b-content__inline_items">
${[
      for (final film in films)
        '<div class="b-content__inline_item" data-id="$film" data-url="/series/$film.html">'
            '<div class="b-content__inline_item-cover"><a href="/series/$film.html"><img src="/$film.jpg"></a></div>'
            '<div class="b-content__inline_item-link"><a href="/series/$film.html">Film $film</a><div>2026</div></div></div>',
    ].join()}
</div></body></html>''';

List<String>? ids(FilmList? list) => list?.films.map((film) => film.id).toList();

void main() {
  test('the films of the bookmarks page are those of the open category', () {
    final List<Bookmark> bookmarks = parseBookmarksPage(
      page([('1', 'Фильмы', 1), ('2', 'Сериалы', 2)], open: '1', films: ['10']),
    );
    expect(bookmarks.map((b) => b.title), ['Фильмы', 'Сериалы']);
    expect(ids(bookmarks[0].filmList), ['10']);
    expect(bookmarks[1].filmList, isNull);
  });

  test('an empty category does not get the films of the one opened in its place', () {
    final String html =
        page([('1', 'Фильмы', 0), ('2', 'Сериалы', 2)], open: '2', films: ['20', '21']);
    final List<Bookmark> bookmarks = parseBookmarksPage(html);
    expect(ids(bookmarks[0].filmList), isEmpty);
    expect(ids(bookmarks[1].filmList), ['20', '21']);
    // Nor when it is asked for by itself.
    expect(ids(parseBookmarkedFilmsPage(html, '1')), isEmpty);
    expect(ids(parseBookmarkedFilmsPage(html, '2')), ['20', '21']);
  });

  test('the number of films is enough when no category is marked as open', () {
    final String html = page([('1', 'Фильмы', 0), ('2', 'Сериалы', 1)], films: ['20']);
    final List<Bookmark> bookmarks = parseBookmarksPage(html);
    expect(ids(bookmarks[0].filmList), isEmpty);
    // Fetched by itself instead of guessing.
    expect(bookmarks[1].filmList, isNull);
    expect(ids(parseBookmarkedFilmsPage(html, '1')), isEmpty);
    expect(ids(parseBookmarkedFilmsPage(html, '2')), ['20']);
  });
}
