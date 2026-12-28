import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import 'dates.dart';
import 'i18n.dart';
import 'providers.dart';
import 'storage.dart';

/// The library of the local mode (config `isLocalLibrary`): bookmarks, watch history and
/// schedule marks kept on this device instead of the account. Port of the RN
/// Util/LocalLibrary, stored the same way in the `localLibrary` storage.
const int kMaxLocalHistoryItems = 200;

const String _bookmarksKey = 'localBookmarks';
const String _historyKey = 'localHistory';
const String _scheduleMarksKey = 'localScheduleMarks';

// ------------------------------------------------------------------------- bookmarks

class LocalCategory {
  const LocalCategory({
    required this.id,
    required this.title,
    required this.createdAt,
    this.filmIds = const [],
  });

  final String id;
  final String title;

  /// Newest first.
  final List<String> filmIds;
  final int createdAt;

  LocalCategory withFilms(List<String> filmIds) =>
      LocalCategory(id: id, title: title, createdAt: createdAt, filmIds: filmIds);

  Map<String, Object?> toJson() =>
      {'id': id, 'title': title, 'filmIds': filmIds, 'createdAt': createdAt};
}

enum CategoryTitleError { empty, exists }

/// The categories, and the cards of the films in them (one per film, however many
/// categories it is in). Immutable: every change makes a new one.
class LocalBookmarks {
  const LocalBookmarks({this.categories = const [], this.films = const {}});

  factory LocalBookmarks.fromJson(Object? json) {
    if (json is! Map || json['categories'] is! List || json['films'] is! Map) {
      return const LocalBookmarks();
    }
    return LocalBookmarks(
      categories: [
        for (final Object? c in json['categories'] as List)
          if (c is Map && c['id'] != null)
            LocalCategory(
              id: '${c['id']}',
              title: '${c['title'] ?? ''}',
              filmIds: [
                if (c['filmIds'] case final List<Object?> ids)
                  for (final Object? id in ids) '$id',
              ],
              createdAt: (c['createdAt'] as num?)?.toInt() ?? 0,
            ),
      ],
      films: {
        for (final MapEntry<Object?, Object?> e in (json['films'] as Map).entries)
          if (e.value case final Map<Object?, Object?> film)
            '${e.key}': FilmCard.fromJson(film.cast<String, Object?>()),
      },
    );
  }

  final List<LocalCategory> categories;
  final Map<String, FilmCard> films;

  Map<String, Object?> toJson() => {
        'categories': [for (final c in categories) c.toJson()],
        'films': {for (final e in films.entries) e.key: e.value.toJson()},
      };

  CategoryTitleError? checkTitle(String title) {
    final String trimmed = title.trim();
    if (trimmed.isEmpty) return CategoryTitleError.empty;
    if (categories.any((c) => c.title == trimmed)) return CategoryTitleError.exists;
    return null;
  }

  LocalBookmarks withCategory(LocalCategory category) =>
      LocalBookmarks(categories: [...categories, category], films: films);

  LocalBookmarks withoutCategory(String id) =>
      LocalBookmarks(categories: [for (final c in categories) if (c.id != id) c], films: films)
          ._withoutUnusedFilms();

  /// Nothing changes when there is no such category.
  LocalBookmarks withBookmark(FilmCard card, String categoryId, {required bool bookmarked}) {
    if (!categories.any((c) => c.id == categoryId)) return this;
    return LocalBookmarks(
      categories: [
        for (final LocalCategory c in categories)
          c.id != categoryId
              ? c
              : c.withFilms([
                  if (bookmarked) card.id,
                  for (final id in c.filmIds) if (id != card.id) id,
                ]),
      ],
      films: {...films, if (bookmarked) card.id: card},
    )._withoutUnusedFilms();
  }

  LocalBookmarks _withoutUnusedFilms() {
    final Set<String> used = {for (final c in categories) ...c.filmIds};
    return LocalBookmarks(
      categories: categories,
      films: {for (final e in films.entries) if (used.contains(e.key)) e.key: e.value},
    );
  }

  List<FilmCard> filmsOf(String categoryId) => [
        for (final LocalCategory c in categories)
          if (c.id == categoryId)
            for (final String id in c.filmIds) ?films[id],
      ];

  /// The categories as a film page has them from the site, their size in the label.
  List<Bookmark> forFilm(String filmId) => [
        for (final LocalCategory c in categories)
          Bookmark(
            id: c.id,
            title: '${c.title} (${c.filmIds.length})',
            isBookmarked: c.filmIds.contains(filmId),
          ),
      ];
}

class LocalBookmarksNotifier extends Notifier<LocalBookmarks> {
  StoreBox get _box => ref.read(storageProvider).localLibrary;

  @override
  LocalBookmarks build() => LocalBookmarks.fromJson(_box.load(_bookmarksKey));

  void _set(LocalBookmarks bookmarks) {
    state = bookmarks;
    _box.save(_bookmarksKey, bookmarks.toJson());
  }

  LocalCategory _newCategory(String title) {
    final int now = DateTime.now().millisecondsSinceEpoch;
    return LocalCategory(
      id: '${now.toRadixString(36)}${Random().nextInt(1 << 32).toRadixString(36)}',
      title: title.trim(),
      createdAt: now,
    );
  }

  /// A first category to start with. Only ever once: a user who deleted all of them
  /// does not get it back.
  void ensureDefaultCategory() {
    if (_box.loadString(_bookmarksKey) != null) return;
    _set(state.withCategory(_newCategory(t('Favorites'))));
  }

  /// Null when it was created, else what is wrong with the title.
  CategoryTitleError? createCategory(String title) {
    final CategoryTitleError? error = state.checkTitle(title);
    if (error == null) _set(state.withCategory(_newCategory(title)));
    return error;
  }

  void deleteCategory(String id) => _set(state.withoutCategory(id));

  void toggle(Film film, String categoryId, {required bool bookmarked}) => _set(
        state.withBookmark(
          FilmCard(
            id: film.id,
            link: film.link,
            type: film.type,
            poster: film.poster,
            title: film.title,
            subtitle: film.releaseDate ?? '',
          ),
          categoryId,
          bookmarked: bookmarked,
        ),
      );
}

final NotifierProvider<LocalBookmarksNotifier, LocalBookmarks> localBookmarksProvider =
    NotifierProvider<LocalBookmarksNotifier, LocalBookmarks>(LocalBookmarksNotifier.new);

// --------------------------------------------------------------------------- history

class LocalHistoryItem {
  const LocalHistoryItem({
    required this.id,
    required this.link,
    required this.poster,
    required this.title,
    required this.updatedAt,
    this.voiceTitle,
    this.seasonId,
    this.episodeId,
    this.isWatched = false,
  });

  factory LocalHistoryItem.fromJson(Map<String, Object?> json) => LocalHistoryItem(
        id: '${json['id'] ?? ''}',
        link: json['link'] as String? ?? '',
        poster: json['poster'] as String? ?? '',
        title: json['title'] as String? ?? '',
        voiceTitle: json['voiceTitle'] as String?,
        seasonId: json['seasonId'] as String?,
        episodeId: json['episodeId'] as String?,
        updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
        isWatched: json['isWatched'] == true,
      );

  /// The film's id: a film is in the history once.
  final String id;
  final String link;
  final String poster;
  final String title;
  final String? voiceTitle;
  final String? seasonId;
  final String? episodeId;

  /// Milliseconds since the epoch.
  final int updatedAt;
  final bool isWatched;

  LocalHistoryItem withWatched(bool isWatched) => LocalHistoryItem(
        id: id,
        link: link,
        poster: poster,
        title: title,
        voiceTitle: voiceTitle,
        seasonId: seasonId,
        episodeId: episodeId,
        updatedAt: updatedAt,
        isWatched: isWatched,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'link': link,
        'poster': poster,
        'title': title,
        'voiceTitle': ?voiceTitle,
        'seasonId': ?seasonId,
        'episodeId': ?episodeId,
        'updatedAt': updatedAt,
        'isWatched': isWatched,
      };

  /// As the Recent page shows the account's history.
  RecentItem toRecentItem() {
    final bool isEpisode = (seasonId?.isNotEmpty ?? false) && (episodeId?.isNotEmpty ?? false);
    return RecentItem(
      id: id,
      link: link,
      image: poster,
      name: title,
      date: formatDate(DateTime.fromMillisecondsSinceEpoch(updatedAt)),
      info: [
        if (voiceTitle?.isNotEmpty ?? false) voiceTitle!,
        if (isEpisode)
          t('Season {{season}} - Episode {{episode}}', {'season': seasonId!, 'episode': episodeId!}),
      ].join(' - '),
      isWatched: isWatched,
    );
  }
}

/// Newest first.
class LocalHistoryNotifier extends Notifier<List<LocalHistoryItem>> {
  StoreBox get _box => ref.read(storageProvider).localLibrary;

  @override
  List<LocalHistoryItem> build() {
    final Object? stored = _box.load(_historyKey);
    return [
      if (stored is List)
        for (final Object? item in stored)
          if (item is Map) LocalHistoryItem.fromJson(item.cast<String, Object?>()),
    ];
  }

  void _set(List<LocalHistoryItem> items) {
    state = items;
    _box.save(_historyKey, [for (final i in items) i.toJson()]);
  }

  /// [film] is being watched, in [voice] (and its last episode): it goes to the top.
  void record(Film film, FilmVoice voice) {
    final LocalHistoryItem? known = state.where((i) => i.id == film.id).firstOrNull;
    // Of a downloaded film: found on the disk without its page, or with a poster that goes
    // away with it.
    final String link = film.link.isEmpty ? known?.link ?? '' : film.link;
    if (link.isEmpty) return;
    final String poster =
        film.poster.isEmpty || film.poster.startsWith('/') ? known?.poster ?? film.poster : film.poster;
    _set([
      LocalHistoryItem(
        id: film.id,
        link: link,
        poster: poster,
        title: film.title,
        // Not that it is not known.
        voiceTitle: voice.id.isEmpty ? null : voice.title,
        seasonId: voice.lastSeasonId,
        episodeId: voice.lastEpisodeId,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
      ...state.where((i) => i.id != film.id),
    ].take(kMaxLocalHistoryItems).toList());
  }

  void remove(String filmId) => _set([for (final i in state) if (i.id != filmId) i]);

  void setWatched(String filmId, bool watched) =>
      _set([for (final i in state) i.id == filmId ? i.withWatched(watched) : i]);

  /// [film] is done with, also when it has not been watched here (it is only bookmarked).
  void markWatched(FilmCard film) {
    if (state.any((i) => i.id == film.id)) return setWatched(film.id, true);
    _set([
      LocalHistoryItem(
        id: film.id,
        link: film.link,
        poster: film.poster,
        title: film.title,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
        isWatched: true,
      ),
      ...state,
    ].take(kMaxLocalHistoryItems).toList());
  }
}

final NotifierProvider<LocalHistoryNotifier, List<LocalHistoryItem>> localHistoryProvider =
    NotifierProvider<LocalHistoryNotifier, List<LocalHistoryItem>>(LocalHistoryNotifier.new);

// -------------------------------------------------------------------- schedule marks

/// Episodes marked watched (or not) in the schedules: film id -> schedule item id -> mark.
class LocalScheduleMarks {
  const LocalScheduleMarks(this._box);

  final StoreBox _box;

  Map<String, Object?> get _all => _box.loadMap(_scheduleMarksKey) ?? const {};

  void set(String filmId, String itemId, bool watched) {
    final Map<String, Object?> all = _all;
    _box.save(_scheduleMarksKey, {
      ...all,
      filmId: {
        if (all[filmId] case final Map<Object?, Object?> marks) ...marks,
        itemId: watched,
      },
    });
  }

  /// [film] with the marks made here in place of what its page says.
  Film apply(Film film) {
    final Object? marks = _all[film.id];
    if (marks is! Map || marks.isEmpty || film.schedule.isEmpty) return film;
    return film.copyWith(schedule: [
      for (final Schedule season in film.schedule)
        Schedule(name: season.name, items: [
          for (final ScheduleItem item in season.items)
            marks[item.id] is bool ? item.withWatched(marks[item.id] as bool) : item,
        ]),
    ]);
  }
}

final Provider<LocalScheduleMarks> localScheduleMarksProvider =
    Provider<LocalScheduleMarks>((ref) => LocalScheduleMarks(ref.read(storageProvider).localLibrary));

// ----------------------------------------------------------------------- new episodes

/// The path of a film's link: the same on every mirror, whether it came with the host
/// or without.
String normalizeFilmLink(String link) {
  final Uri? uri = Uri.tryParse(link);
  if (uri == null) return link;
  final String path = uri.path.startsWith('/') ? uri.path : '/${uri.path}';
  return path.length > 1 ? path.replaceFirst(RegExp(r'/+$'), '') : path;
}

/// The links of the films in the library, bookmarked or in the history, to look for new
/// episodes of. One marked watched in the history is done with: marking it asks "don't
/// show new episodes" (the RN app's local mode asks too, but shows them anyway).
Set<String> localFilmLinks(LocalBookmarks bookmarks, List<LocalHistoryItem> history) => {
      for (final FilmCard film in bookmarks.films.values)
        if (film.link.isNotEmpty) normalizeFilmLink(film.link),
      for (final LocalHistoryItem item in history)
        if (item.link.isNotEmpty) normalizeFilmLink(item.link),
    }..removeAll([for (final i in history) if (i.isWatched) normalizeFilmLink(i.link)]);

/// What tells whether two links are of the same film: its number on the site, as the rest of
/// the path may name a voice (the account's history) or differ between mirrors.
String filmKeyOf(String link) {
  final String path = normalizeFilmLink(link);
  return RegExp(r'/(\d+)-').firstMatch(path)?.group(1) ?? path;
}

final RegExp _episodeMarker = RegExp(r'(\d+(?:-\d+)?)\s*сери\S*');

/// An episode of a series in the updates, in whichever voice.
String updateKeyOf(NotificationItem item) {
  final String info = item.info ?? '';
  final RegExpMatch? episode = _episodeMarker.firstMatch(info);
  return '${filmKeyOf(item.link)}|${episode == null ? info : info.substring(0, episode.end)}';
}

/// [groups] without the updates the user took off the list, by their [updateKeyOf].
List<NotificationGroup> withoutHiddenUpdates(List<NotificationGroup> groups, Set<String> hidden) =>
    hidden.isEmpty
        ? groups
        : [
            for (final NotificationGroup group in groups)
              if (group.items.where((i) => !hidden.contains(updateKeyOf(i))).toList()
                  case final List<NotificationItem> items when items.isNotEmpty)
                NotificationGroup(date: group.date, items: items),
          ];

/// Voices are spelled "Дубляж" on a film page and "(Дубляж)" in the updates. Qualifiers
/// inside a name, like "(18+)", make it another voice.
String _normalizeVoice(String voice) {
  final String text = voice.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  return (RegExp(r'^\((.*)\)$').firstMatch(text)?.group(1) ?? text).trim();
}

/// The day's updates of all series reduced to the films in the library (RN
/// filterUpdatesForLocalLibrary). The site lists an episode once per voice: of a film
/// watched here only the voice it was watched in counts, of others every episode once.
List<NotificationGroup> filterLocalUpdates(
  List<NotificationGroup> updates,
  LocalBookmarks bookmarks,
  List<LocalHistoryItem> history,
) {
  final Set<String> links = localFilmLinks(bookmarks, history);
  if (links.isEmpty) return const [];
  final Map<String, String> watchedVoices = {
    for (final LocalHistoryItem item in history)
      if (item.voiceTitle?.isNotEmpty ?? false)
        normalizeFilmLink(item.link): _normalizeVoice(item.voiceTitle!),
  };

  final List<NotificationGroup> result = [];
  for (final NotificationGroup group in updates) {
    final Map<String, NotificationItem> kept = {};
    for (final NotificationItem item in group.items) {
      final String link = normalizeFilmLink(item.link);
      if (item.link.isEmpty || !links.contains(link)) continue;
      final String info = item.info ?? '';
      final RegExpMatch? episode = _episodeMarker.firstMatch(info);
      final String? watched = watchedVoices[link];
      // "(1 сезон) - 2 серия HDrezka Studio": the voice follows the episode.
      final String voice = episode == null ? '' : _normalizeVoice(info.substring(episode.end));
      if (watched != null && watched.isNotEmpty && voice != watched) continue;
      kept.putIfAbsent('$link|${episode?.group(1) ?? ''}', () => item);
    }
    if (kept.isNotEmpty) result.add(NotificationGroup(date: group.date, items: [...kept.values]));
  }
  return result;
}
