import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/api/models.dart';
import 'package:lumen/core/local_library.dart';

FilmCard card(String id) => FilmCard(
      id: id,
      link: 'https://rezka-ua.net/series/$id.html',
      type: FilmType.tvShow,
      poster: 'p$id',
      title: 'Film $id',
      subtitle: '2026',
    );

LocalCategory category(String id) => LocalCategory(id: id, title: 'Cat $id', createdAt: 1);

void main() {
  test('bookmarks: newest first, cards kept while some category has them', () {
    LocalBookmarks b = const LocalBookmarks().withCategory(category('a')).withCategory(category('b'));
    b = b.withBookmark(card('1'), 'a', bookmarked: true);
    b = b.withBookmark(card('2'), 'a', bookmarked: true);
    b = b.withBookmark(card('1'), 'b', bookmarked: true);
    expect(b.filmsOf('a').map((f) => f.id), ['2', '1']);
    expect(b.forFilm('2').map((c) => (c.title, c.isBookmarked)), [('Cat a (2)', true), ('Cat b (1)', false)]);

    b = b.withBookmark(card('1'), 'a', bookmarked: false);
    expect(b.films.keys, {'1', '2'});
    b = b.withoutCategory('b');
    expect(b.films.keys, {'2'});
    expect(b.withBookmark(card('3'), 'nope', bookmarked: true), same(b));

    expect(b.checkTitle('  '), CategoryTitleError.empty);
    expect(b.checkTitle(' Cat a '), CategoryTitleError.exists);
    expect(b.checkTitle('New'), isNull);

    final LocalBookmarks read = LocalBookmarks.fromJson(b.toJson());
    expect(read.toJson(), b.toJson());
    expect(read.films['2']!.type, FilmType.tvShow);
    expect(LocalBookmarks.fromJson('junk').categories, isEmpty);
  });

  test('film links match across mirrors', () {
    expect(normalizeFilmLink('https://a.net/series/1-x.html'), '/series/1-x.html');
    expect(normalizeFilmLink('/series/1-x.html/'), '/series/1-x.html');
    expect(normalizeFilmLink('series/1-x.html'), '/series/1-x.html');
  });

  test('updates: only films in the library, in the voice they are watched in', () {
    NotificationItem item(String id, String info) =>
        NotificationItem(name: id, link: '/series/$id.html', info: info);
    final List<NotificationGroup> updates = [
      NotificationGroup(date: 'today', items: [
        item('1', '(1 сезон) - 2 серия HDrezka Studio'),
        item('1', '(1 сезон) - 2 серия (Дубляж)'),
        item('2', '(1 сезон) - 3 серия LostFilm'),
        item('2', '(1 сезон) - 3 серия (Дубляж)'),
        item('2', '(1 сезон) - 4 серия (Дубляж)'),
        item('3', '(1 сезон) - 1 серия'),
      ]),
      NotificationGroup(date: 'yesterday', items: [item('3', '(1 сезон) - 1 серия')]),
    ];
    final LocalBookmarks bookmarks = const LocalBookmarks()
        .withCategory(category('a'))
        .withBookmark(card('2'), 'a', bookmarked: true);
    const LocalHistoryItem watched = LocalHistoryItem(
      id: '1',
      link: 'https://other.net/series/1.html',
      poster: '',
      title: '',
      voiceTitle: 'Дубляж',
      updatedAt: 0,
    );

    final List<NotificationGroup> result = filterLocalUpdates(updates, bookmarks, [watched]);
    expect(result.map((g) => g.date), ['today']);
    expect(result.single.items.map((i) => i.info), [
      '(1 сезон) - 2 серия (Дубляж)',
      '(1 сезон) - 3 серия LostFilm',
      '(1 сезон) - 4 серия (Дубляж)',
    ]);
    expect(filterLocalUpdates(updates, const LocalBookmarks(), const []), isEmpty);
    // Marked watched: no more news of it.
    expect(
      filterLocalUpdates(updates, const LocalBookmarks(), [watched.withWatched(true)]),
      isEmpty,
    );
  });
}
