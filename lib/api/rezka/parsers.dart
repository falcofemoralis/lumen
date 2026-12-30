/// HTML/JSON extraction for the Rezka provider (port of RezkaApi/utils.ts, the parsing
/// parts of RezkaApi/index.ts and seriesUpdates.ts).
///
/// Everything here is a pure top-level function from text to models, so RezkaApi can
/// run it with `Isolate.run`: parsing a film page never blocks the UI thread.
///
/// Differences from the RN parser: node-html-parser's `rawText` leaves HTML entities
/// encoded, package:html's `text` decodes them (titles with `&amp;` come out right).
library;

import 'dart:convert';

import 'package:html/dom.dart' hide Comment;
import 'package:html/parser.dart' as html_parser;

import '../models.dart';
import 'decode.dart';

/// The provider answered with its own error page (maintenance, blocked...).
class ServiceErrorPage implements Exception {
  const ServiceErrorPage({this.code, this.title});

  final String? code;
  final String? title;

  @override
  String toString() => 'Service temporarily unavailable';
}

/// Parses a page; throws [ServiceErrorPage] when it is the provider's error page.
Element parseContent(String content) {
  final Document document = html_parser.parse(content);
  if (document.querySelector('.error-code') != null) {
    throw ServiceErrorPage(
      code: document.querySelector('.error-code div')?.text.trim(),
      title: document.querySelector('.error-title')?.text.trim(),
    );
  }
  return document.documentElement!;
}

// ---------------------------------------------------------------------------- helpers

String _text(Element? element) => element?.text ?? '';

String? _attr(Element? element, String name) => element?.attributes[name];

Iterable<Element> _childElements(Element element, String tag) =>
    element.children.where((child) => child.localName == tag);

/// `.b-navigation a`: the next to last link is the last page number.
int _totalPages(Element root) {
  final List<Element> navs = root.querySelectorAll('.b-navigation a');
  if (navs.length < 2) return 1;
  return int.tryParse(navs[navs.length - 2].text.trim()) ?? 1;
}

/// Rows of a `.b-post__info` table as (key, value cell) pairs, the key without `:`.
Iterable<(String, Element)> _infoRows(Element root) sync* {
  for (final Element row in root.querySelectorAll('.b-post__info tr')) {
    final List<Element> cells = _childElements(row, 'td').toList();
    if (cells.isEmpty) continue;
    yield (cells.first.text.replaceFirst(':', '').trim(), cells.last);
  }
}

int? _firstInt(String text) => int.tryParse(RegExp(r'\d+').firstMatch(text)?.group(0) ?? '');

String getStaticUrl(String path) {
  if (path.startsWith('http')) return path;
  return path.startsWith('/') ? 'https://statichdrezka.ac$path' : 'https://statichdrezka.ac/$path';
}

/// The path of a URL (the app keeps links host-less, so a mirror change keeps them valid).
String removeUrlHost(String url) => url.contains('http') ? Uri.parse(url).path : url;

/// [url]'s path on [newHost]'s origin (query dropped, like the RN helper).
String updateUrlHost(String url, String newHost) {
  if (!url.contains('http')) return url;
  final Uri host = Uri.parse(newHost);
  return Uri(
    scheme: host.scheme,
    host: host.host,
    port: host.hasPort ? host.port : null,
    path: Uri.parse(url).path,
  ).toString();
}

/// Rezka wraps outgoing links as `/help/<base64 of an url encoded url>/`.
String? parseHelpLink(String? rawLink) {
  if (rawLink == null) return null;
  final Match? match = RegExp(r'^/help/([^/]+)/?$').firstMatch(rawLink);
  if (match == null) return rawLink;
  try {
    return Uri.decodeComponent(latin1.decode(base64.decode(base64.normalize(match.group(1)!))));
  } catch (_) {
    return null;
  }
}

FilmType parseFilmType(String? type) {
  final String value = type ?? '';
  if (value.contains('films')) return FilmType.film;
  if (value.contains('series')) return FilmType.series;
  if (value.contains('cartoons')) return FilmType.cartoon;
  if (value.contains('animation')) return FilmType.anime;
  if (value.contains('show')) return FilmType.tvShow;
  return FilmType.film;
}

String formatDuration(int minutes) {
  if (minutes <= 0) return '0м';
  final int hours = minutes ~/ 60;
  final int rest = minutes % 60;
  if (hours == 0) return '$rest мин.';
  if (rest == 0) return '$hours ч';
  return '$hours ч $rest мин.';
}

/// Film sorting values of the listings (RN `FILM_SORTING`).
abstract final class FilmSorting {
  static const String all = 'all';
  static const String films = 'films';
  static const String series = 'series';
  static const String cartoons = 'mulfilms';
  static const String anime = 'anime';
}

/// [variables] with the genre filter for [sort] applied.
Map<String, String> applyFilmSorting(String sort, Map<String, String> variables, [String? name]) {
  final String key = name ?? 'genre';
  final Map<String, String> result = {...variables};
  final String? value = switch (sort) {
    FilmSorting.films => '1',
    FilmSorting.series => '2',
    FilmSorting.cartoons => '3',
    FilmSorting.anime => '82',
    _ => null,
  };
  if (value == null) {
    result.remove(key);
  } else {
    result[key] = value;
  }
  return result;
}

// ------------------------------------------------------------------------------ cards

FilmCard parseFilmCard(Element el) {
  final Element? link = el.querySelector('.b-content__inline_item-link a');
  final Element? cover = el.querySelector('.b-content__inline_item-cover');
  final Element? info = el.querySelector('.b-content__inline_item-cover .info');
  // "1 сезон<br>3 серия": one part per line, like the RN card shows it.
  final String infoText = info == null
      ? ''
      : info.nodes
          .whereType<Text>()
          .map((node) => node.text.trim())
          .where((part) => part.isNotEmpty)
          .join('\n');
  return FilmCard(
    id: _attr(el, 'data-id') ?? '',
    link: removeUrlHost(_attr(link, 'href') ?? ''),
    type: parseFilmType(_attr(el.querySelector('.cat'), 'class')),
    poster: _attr(el.querySelector('.b-content__inline_item-cover img'), 'src') ?? '',
    title: _text(link).trim(),
    subtitle: _text(el.querySelector('.b-content__inline_item-link div')).trim(),
    info: infoText.isEmpty ? null : infoText,
    isPendingRelease: _attr(cover, 'class')?.contains('wait') ?? false,
  );
}

FilmList parseFilmsListRoot(Element root) => FilmList(
      films: root.querySelectorAll('.b-content__inline_item').map(parseFilmCard).toList(),
      totalPages: _totalPages(root),
    );

/// A listing page (`getFilms`); [key] selects the part of the page with the list.
FilmList parseFilmListPage(String html, String? key) {
  final Element root = parseContent(html);
  final Element? content = key == null ? root : root.querySelector(key);
  return content == null ? FilmList.empty : parseFilmsListRoot(content);
}

/// The "hot new releases" slider fragment.
FilmList parseSliderFragment(String html) {
  final Element root = parseContent('<div>$html</div>');
  return FilmList(
    films: root.querySelectorAll('.b-content__inline_item').map(parseFilmCard).toList(),
    totalPages: 1,
  );
}

ActorCard parseActorCard(Element node, {bool isDirector = false}) {
  final String? photo = _attr(node, 'data-photo');
  return ActorCard(
    name: _text(node.querySelector('span')).trim(),
    photo: photo == null || photo == 'null' ? getStaticUrl('/i/nopersonphoto.png') : photo,
    link: _attr(node.querySelector('a'), 'href'),
    job: _attr(node, 'data-job'),
    isDirector: isDirector,
  );
}

List<Bookmark> parseFilmBookmarks(Element root) => root
    .querySelectorAll('.hd-label-row')
    .map(
      (el) => Bookmark(
        id: _attr(el.querySelector('input'), 'value') ?? '',
        title: _text(el.querySelector('label')).trim(),
        isBookmarked: _attr(el.querySelector('input'), 'checked') != null,
      ),
    )
    .toList();

// --------------------------------------------------------------------- player payload

List<FilmStream> parseStreams(Object? streams) {
  if (streams is! String || streams.isEmpty) return const [];
  final Map<String, FilmStream> unique = {};
  for (final String entry in decryptStreams(streams).split(',')) {
    final int close = entry.indexOf(']');
    if (close < 1) continue;
    final String quality = entry.substring(1, close).replaceAll(RegExp(r'<[^>]*>'), '').trim();
    final String url = entry.substring(close + 1).split(' or ').first;
    unique.putIfAbsent(url, () => FilmStream(url: url, quality: quality));
  }
  return unique.values.toList();
}

List<Subtitle> parseSubtitles(Object? subtitle, Object? subtitleDef, Object? subtitleLns) {
  if (subtitle is! String || subtitle.isEmpty) return const [];
  final Map<String, String> urls = {};
  for (final String entry in subtitle.split(',')) {
    final int close = entry.indexOf(']');
    if (close < 1) continue;
    urls[entry.substring(1, close)] = entry.substring(close + 1);
  }
  if (subtitleLns is! Map) return const [];
  return [
    for (final MapEntry<dynamic, dynamic> lang in subtitleLns.entries)
      if (lang.key != 'откл.')
        Subtitle(
          name: '${lang.key}',
          languageCode: '${lang.value}',
          url: urls['${lang.key}'] ?? '',
          isDefault: lang.value == subtitleDef,
        ),
  ];
}

/// The streams payload of `/ajax/get_cdn_series` (and of a movie page).
FilmVideo parseFilmVideo(Map<String, dynamic> json, String provider, {String streamsKey = 'url'}) {
  final Object? thumbnails = json['thumbnails'];
  return FilmVideo(
    streams: parseStreams(json[streamsKey]),
    subtitles: parseSubtitles(json['subtitle'], json['subtitle_def'], json['subtitle_lns']),
    storyboardUrl: thumbnails is String && thumbnails.isNotEmpty ? '$provider$thumbnails' : null,
  );
}

SeasonsInfo parseSeasons(Element root) {
  final List<Season> seasons = [];
  String? lastSeasonId;
  String? lastEpisodeId;

  final List<Element> seasonItems = root.querySelectorAll('.b-simple_season__item');
  for (final Element el in seasonItems) {
    final String seasonId = _attr(el, 'data-tab_id') ?? '';
    final List<Episode> episodes = [];
    for (final Element list in root.querySelectorAll('#simple-episodes-list-$seasonId')) {
      for (final Element ep in list.querySelectorAll('.b-simple_episode__item')) {
        if (ep.classes.contains('active')) {
          lastSeasonId = _attr(ep, 'data-season_id');
          lastEpisodeId = _attr(ep, 'data-episode_id');
        }
        episodes.add(Episode(name: ep.text.trim(), episodeId: _attr(ep, 'data-episode_id') ?? ''));
      }
    }
    seasons.add(Season(name: el.text.trim(), seasonId: seasonId, episodes: episodes));
  }

  // Some films have episodes but no seasons.
  if (seasonItems.isEmpty) {
    final List<Element> items = root.querySelectorAll('.b-simple_episode__item');
    if (items.isNotEmpty) {
      final List<Episode> episodes = [];
      for (final Element el in items) {
        if (el.classes.contains('active')) lastEpisodeId = _attr(el, 'data-episode_id');
        episodes.add(Episode(name: el.text.trim(), episodeId: _attr(el, 'data-episode_id') ?? ''));
      }
      lastSeasonId = '1';
      seasons.add(Season(name: '', seasonId: '1', episodes: episodes, isOnlyEpisodes: true));
    }
  }
  return SeasonsInfo(seasons: seasons, lastSeasonId: lastSeasonId, lastEpisodeId: lastEpisodeId);
}

/// `get_episodes` answer: season and episode lists as HTML fragments.
SeasonsInfo parseSeasonsFragment(String seasons, String episodes) =>
    parseSeasons(html_parser.parse('<div>$seasons$episodes</div>').documentElement!);

// --------------------------------------------------------------------------- film page

List<CollectionItem> _links(Element value) => _childElements(value, 'a')
    .map((a) => CollectionItem(name: a.text.trim(), link: _attr(a, 'href') ?? ''))
    .toList();

Film parseFilmPage(
  String html, {
  required String link,
  required String provider,
  required bool includeBookmarks,
}) {
  final Element root = parseContent(html);

  String? originalTitle = root.querySelector('.b-post__origtitle')?.text.trim();
  String? releaseDate;
  String? age;
  String? duration;
  int? ratingScale;
  List<Rating> ratings = const [];
  List<InfoListItem> includedIn = const [];
  List<InfoListItem> fromCollections = const [];
  List<CollectionItem> countries = const [];
  List<CollectionItem> genres = const [];
  List<ActorCard> directors = const [];
  List<ActorCard> actors = const [];

  for (final (String key, Element value) in _infoRows(root)) {
    switch (key) {
      case 'Рейтинги':
        ratingScale = 10;
        ratings = _childElements(value, 'span').map((span) {
          final List<Node> nodes = span.nodes;
          String nodeText(int i) => i < nodes.length ? nodes[i].text ?? '' : '';
          final Node? first = nodes.isEmpty ? null : nodes.first;
          return Rating(
            text: span.text.trim(),
            name: nodeText(0).trim(),
            rating: double.tryParse(nodeText(2).trim()) ?? 0,
            votes: int.tryParse(nodeText(4).replaceAll(RegExp(r'[\s()\u00a0]'), '')) ?? 0,
            link: parseHelpLink(first is Element ? first.attributes['href'] : null),
          );
        }).toList();
      case 'Входит в списки':
        final List<Node> nodes = value.nodes;
        includedIn = [
          for (int i = 0; i < nodes.length; i++)
            if (nodes[i] is Element && (nodes[i] as Element).localName == 'a')
              InfoListItem(
                name: nodes[i].text?.trim() ?? '',
                position: i + 1 < nodes.length ? nodes[i + 1].text?.trim() : null,
                link: (nodes[i] as Element).attributes['href'] ?? '',
              ),
        ];
      case 'Дата выхода':
        releaseDate = value.text.trim();
      case 'Страна':
        countries = _links(value);
      case 'Режиссер':
        directors = value
            .querySelectorAll('.person-name-item')
            .map((node) => parseActorCard(node, isDirector: true))
            .toList();
      case 'Жанр':
        genres = _links(value);
      case 'Возраст':
        age = value.text.trim();
      case 'Время':
        duration = formatDuration(_firstInt(value.text) ?? 0);
      case 'Из серии':
        fromCollections = _links(value)
            .map((c) => InfoListItem(name: c.name, link: c.link))
            .toList();
      default:
        if (key.contains('В ролях актеры')) {
          actors = value.querySelectorAll('.person-name-item').map(parseActorCard).toList();
        }
    }
  }

  Rating? mainRating;
  final Element? ratingNode = root.querySelector('.b-post__rating');
  if (ratingNode != null) {
    final String num = _text(ratingNode.querySelector('.num')).trim();
    final String votes =
        _text(ratingNode.querySelector('.votes')).replaceAll(RegExp(r'[\s()\u00a0]'), '');
    mainRating = Rating(
      text: '$num ($votes)',
      name: 'Rezka',
      rating: double.tryParse(num) ?? 0,
      votes: int.tryParse(votes) ?? 0,
    );
  }

  final bool isPendingRelease = root.querySelector('.b-post__go_status') != null;
  final String title = _text(root.querySelector('.b-post__title h1')).trim();
  List<FilmVoice> voices = [];
  bool hasSeasons = false;

  if (!isPendingRelease) {
    for (final Element el in root.querySelectorAll('.b-translator__item')) {
      final bool isActive = (_attr(el, 'class') ?? '').contains('active');
      final FilmVoice voice = FilmVoice(
        id: _attr(el, 'data-translator_id') ?? '',
        identifier: '',
        title: _attr(el, 'title') ?? el.text.trim(),
        img: _attr(el.querySelector('img'), 'src'),
        isCamrip: _attr(el, 'data-camrip') ?? '0',
        isDirector: _attr(el, 'data-director') ?? '0',
        isAds: _attr(el, 'data-ad') ?? '0',
        isActive: isActive,
        isPremium: el.classes.contains('b-prem_translator'),
      );
      voices.add(isActive ? voice.withSeasons(parseSeasons(root)) : voice);
    }

    // A single translation: the player payload is only in an inline script.
    if (voices.isEmpty) {
      final bool isMovie = _attr(root.querySelector('meta[property="og:type"]'), 'content')
              ?.contains('video.movie') ??
          false;
      if (isMovie) {
        final int index = html.indexOf('initCDNMoviesEvents');
        final int start = html.indexOf('{"id"', index);
        final int end = html.indexOf('});', index);
        FilmVideo? video;
        if (index != -1 && start != -1 && end > start) {
          final Map<String, dynamic> json =
              jsonDecode(html.substring(start, end + 1)) as Map<String, dynamic>;
          video = parseFilmVideo(json, provider, streamsKey: 'streams');
        }
        voices.add(
          FilmVoice(
            id: '',
            identifier: '',
            title: '',
            isCamrip: '0',
            isDirector: '0',
            isAds: '0',
            isActive: true,
            isPremium: false,
            video: video,
          ),
        );
      } else {
        final int start = html.indexOf('initCDNSeriesEvents');
        int end = html.indexOf('{"id"', start);
        if (end == -1) end = html.indexOf('{"url"', start);
        final List<String> args =
            start != -1 && end > start ? html.substring(start, end).split(',') : const [];
        voices.add(
          FilmVoice(
            id: args.length > 1 ? args[1].replaceAll(' ', '') : '',
            identifier: '',
            title: '',
            isCamrip: '0',
            isDirector: '0',
            isAds: '0',
            isActive: true,
            isPremium: false,
          ).withSeasons(parseSeasons(root)),
        );
      }
    }

    hasSeasons = voices
            .firstWhere((v) => v.isActive, orElse: () => voices.first)
            .seasons
            .isNotEmpty;
    voices = voices
        .map(
          (v) => v.copyWith(
            // The "false" was the premium flag, which the RN app never set. It stays, and
            // whatever the voice is: watch progress and downloads are stored under this.
            identifier: '${v.id}-${v.isDirector}-${v.isCamrip}-false-${v.isAds}',
          ),
        )
        .toList();
  }

  final List<Schedule> schedule = root.querySelectorAll('.b-post__schedule_block').map((table) {
    final String name = _text(table.querySelector('.b-post__schedule_block_title .title')).trim();
    final List<ScheduleItem> items = table
        .querySelectorAll('tr')
        .map((row) => row.querySelectorAll('td'))
        .where((cells) => cells.length > 2)
        .map((cells) {
      final Element? mark = cells[2].querySelector('i');
      final Element? exists = cells.length > 4 ? cells[4] : null;
      return ScheduleItem(
        id: _attr(mark, 'data-id') ?? '',
        name: cells[0].text.trim(),
        episodeName: _text(cells[1].querySelector('b')).trim(),
        episodeNameOriginal: cells[1].querySelector('span')?.text.trim(),
        date: cells.length > 3 ? cells[3].text.trim() : '',
        releaseDate: exists?.text.trim(),
        isWatched: _attr(mark, 'class')?.contains('watched') ?? false,
        isReleased: exists != null &&
            (exists.innerHtml.contains('check') || exists.text.contains('✓')),
      );
    }).toList();
    final String header = '$title - даты выхода серий ';
    return Schedule(
      name: name.contains(header) ? name.replaceFirst(header, '').replaceFirst(RegExp(r'.$'), '') : name,
      items: items,
    );
  }).toList();

  final List<FranchiseItem> franchise = root.querySelectorAll('.b-post__partcontent_item').map((el) {
    final String rating = _text(el.querySelector('.rating')).trim();
    return FranchiseItem(
      name: _text(el.querySelector('.title')).trim(),
      year: _text(el.querySelector('.year')).trim(),
      rating: rating.contains('dash') || rating.isEmpty ? '0.00' : rating,
      link: _attr(el, 'data-url') ?? '',
    );
  }).toList();

  List<VoiceRating> voiceRating = const [];
  final String? voicesRatingHtml = _attr(root.querySelector('.b-rgstats__help'), 'title');
  if (voicesRatingHtml != null) {
    voiceRating = html_parser.parse(voicesRatingHtml).querySelectorAll('.b-rgstats__list_item').map((el) {
      final String? img = _attr(el.querySelector('.title img'), 'src');
      return VoiceRating(
        title: _text(el.querySelector('.title')).trim(),
        rating: double.tryParse(
              _text(el.querySelector('.count')).replaceAll('%', '').replaceAll(',', '.').trim(),
            ) ??
            0,
        img: img == null ? null : getStaticUrl(img),
      );
    }).toList();
  }

  return Film(
    id: _attr(root.querySelector('#user-favorites-holder'), 'data-post_id') ?? '',
    link: link,
    type: parseFilmType(link),
    title: title,
    poster: _attr(root.querySelector('.b-sidecover img'), 'src') ?? '',
    largePoster: _attr(root.querySelector('.b-sidecover a'), 'href'),
    originalTitle: originalTitle == null || originalTitle.isEmpty ? null : originalTitle,
    releaseDate: releaseDate,
    countries: countries,
    genres: genres,
    ratings: ratings,
    ratingScale: ratingScale,
    mainRating: mainRating,
    description: root.querySelector('.b-post__description_text')?.text.trim(),
    actors: actors,
    directors: directors,
    duration: duration,
    age: age,
    schedule: schedule,
    franchise: franchise,
    related: root.querySelectorAll('.b-sidelist .b-content__inline_item').map(parseFilmCard).toList(),
    bookmarks: includeBookmarks ? parseFilmBookmarks(root) : null,
    includedIn: includedIn,
    fromCollections: fromCollections,
    voiceRating: voiceRating,
    voices: voices,
    hasVoices: voices.length > 1,
    hasSeasons: hasSeasons,
    isPendingRelease: isPendingRelease,
    isRestricted: root.querySelector('.b-player__restricted__block_message') != null,
    isRatingPosted: root.querySelector('.b-rating .current') != null,
  );
}

List<Bookmark> parseFilmBookmarksPage(String html) => parseFilmBookmarks(parseContent(html));

// ---------------------------------------------------------------------------- account

int? _premiumDays(Element root) {
  final Element? node = root.querySelector('.b-tophead-premuser');
  return node == null ? null : _firstInt(node.text);
}

/// The days of premium left to the account that [html], any page, was requested as.
int? parsePremiumDays(String html) => _premiumDays(parseContent(html));

Profile parseProfilePage(String html, String userId) {
  final Element root = parseContent(html);
  final String? avatar = _attr(root.querySelector('.b-userprofile__avatar_holder img'), 'src');
  return Profile(
    id: userId,
    name: _text(root.querySelector('head title')).trim(),
    email: _attr(root.querySelector('#email'), 'value') ?? '',
    avatar: avatar == null ? '' : getStaticUrl(avatar),
    premiumDays: _premiumDays(root),
  );
}

const String _updateBlock = '.b-seriesupdate__block';
const String _updateRow = '.b-seriesupdate__block_list_item';
const String _updateLink = '.b-seriesupdate__block_list_link';

NotificationItem _parseUpdateRow(Element item) {
  final Element? link = item.querySelector(_updateLink);
  return NotificationItem(
    name: _text(link).trim(),
    link: _attr(link, 'href') ?? '',
    info: '${_text(item.querySelector('.season')).trim()} - ${_text(item.querySelector('.cell-2')).trim()}',
  );
}

/// All update rows of a date block; falls back to climbing from each link to the row
/// that holds the episode cell when the row class does not match.
List<Element> _allUpdateRows(Element block) {
  final List<Element> rows = block.querySelectorAll(_updateRow);
  if (rows.isNotEmpty) return rows;
  return block.querySelectorAll(_updateLink).map((link) {
    Element? candidate = link.parent;
    while (candidate != null && candidate != block && candidate.querySelector('.cell-2') == null) {
      candidate = candidate.parent;
    }
    return candidate != null && candidate != block ? candidate : link.parent!;
  }).toList();
}

List<NotificationGroup> _parseUpdateBlocks(Element root, List<Element> Function(Element) rows) =>
    root.querySelectorAll(_updateBlock).map((block) {
      return NotificationGroup(
        date: _text(block.querySelector('.b-seriesupdate__block_date'))
            .replaceAll(' развернуть', '')
            .trim(),
        items: rows(block).map(_parseUpdateRow).toList(),
      );
    }).toList();

UserData parseUserDataPage(String html) {
  final Element root = parseContent(html);
  return UserData(
    notifications: _parseUpdateBlocks(root, (block) => block.querySelectorAll('.tracked')),
    updates: _parseUpdateBlocks(root, _allUpdateRows),
    premiumDays: _premiumDays(root),
  );
}

/// The card of a film, read off its page (for notifications).
FilmCard parseFilmCardPage(String html, String link) {
  final Element root = parseContent(html);
  final List<String> subtitle = [];
  for (final (String key, Element value) in _infoRows(root)) {
    switch (key) {
      case 'Дата выхода':
        final String? release = value.querySelector('a')?.text.trim();
        if (release != null && release.isNotEmpty) subtitle.add(release);
      case 'Страна':
      case 'Жанр':
        final List<CollectionItem> links = _links(value);
        if (links.isNotEmpty) subtitle.add(links.first.name);
    }
  }
  return FilmCard(
    id: _attr(root.querySelector('#user-favorites-holder'), 'data-post_id') ?? '',
    link: link,
    type: parseFilmType(link),
    poster: _attr(root.querySelector('.b-sidecover img'), 'src') ?? '',
    title: _text(root.querySelector('.b-post__title h1')).trim(),
    subtitle: subtitle.join(', '),
  );
}

const String _bookmarkCategory = '.b-favorites_content__cats_list_item';

/// The category whose films a bookmarks page lists. Not always the one asked for: the site
/// opens another one in place of an empty one.
String? _openBookmarkCategory(Element root) {
  for (final Element el in root.querySelectorAll(_bookmarkCategory)) {
    if (el.querySelector('.b-favorites_content__cats_list_link.active') != null) {
      return _attr(el, 'data-cat_id');
    }
  }
  return null;
}

bool _isEmptyCategory(Element category) =>
    _text(category.querySelector('.num-holder b')).trim() == '0';

/// The categories. Those whose films the page tells have them: the open one and the empty ones.
List<Bookmark> parseBookmarksPage(String html) {
  final Element root = parseContent(html);
  final String? open = _openBookmarkCategory(root);
  final List<Bookmark> bookmarks = [];
  for (final Element el in root.querySelectorAll(_bookmarkCategory)) {
    final String? id = _attr(el, 'data-cat_id');
    final String title = _text(el.querySelector('.name')).trim();
    if (id == null || title.isEmpty) continue;
    final FilmList? films = _isEmptyCategory(el)
        ? FilmList.empty
        : id == open
        ? parseFilmsListRoot(root)
        : null;
    bookmarks.add(Bookmark(id: id, title: title, filmList: films));
  }
  return bookmarks;
}

/// The films of the category [id], none when the site shows those of another one instead.
FilmList parseBookmarkedFilmsPage(String html, String id) {
  final Element root = parseContent(html);
  final String? open = _openBookmarkCategory(root);
  final bool empty = root
      .querySelectorAll(_bookmarkCategory)
      .any((el) => _attr(el, 'data-cat_id') == id && _isEmptyCategory(el));
  return empty || (open != null && open != id) ? FilmList.empty : parseFilmsListRoot(root);
}

List<RecentItem> parseRecentPage(String html) {
  final Element root = parseContent(html);
  // The first row is the table header.
  return root.querySelectorAll('.b-videosaves__list_item').skip(1).map((el) {
    final Element? link = el.querySelector('.title a');
    final Element? info = el.querySelector('.info');
    return RecentItem(
      id: _attr(el.querySelector('.delete'), 'data-id') ?? '',
      link: _attr(link, 'href') ?? '',
      image: _attr(link, 'data-cover_url') ?? '',
      date: _text(el.querySelector('.date')).trim(),
      name: _text(el.querySelector('.title')).trim(),
      info: info == null || info.nodes.isEmpty ? '' : info.nodes.first.text?.trim() ?? '',
      additionalInfo: _text(el.querySelector('.new-episode')).trim(),
      isWatched: el.classes.contains('watched-row'),
    );
  }).toList();
}

// ------------------------------------------------------------------- actor, collections

Actor parseActorPage(String html) {
  final Element root = parseContent(html);
  final List<ActorRole> roles = root.querySelectorAll('.b-person__career').map((el) {
    return ActorRole(
      role: _text(el.querySelector('h2')).trim(),
      info: _text(el.querySelector('.b-person__career_stats')).trim(),
      films: parseFilmsListRoot(el).films,
    );
  }).toList();

  String? dob;
  String? birthPlace;
  String? height;
  List<String> careers = const [];
  for (final (String key, Element value) in _infoRows(root)) {
    switch (key) {
      case 'Дата рождения':
        dob = value.text.trim();
      case 'Место рождения':
        birthPlace = value.text.trim();
      case 'Рост':
        height = value.text.trim();
      case 'Карьера':
        careers = _childElements(value, 'a').map((a) => a.text.trim()).toList();
    }
  }
  return Actor(
    name: _text(root.querySelector('.b-post__title .t1')).trim(),
    originalName: _text(root.querySelector('.b-post__title .t2')).trim(),
    photo: _attr(root.querySelector('.b-sidecover img'), 'src') ?? '',
    roles: roles,
    careers: careers,
    dob: dob,
    birthPlace: birthPlace,
    height: height,
  );
}

Paginated<ContentCollection> parseCollectionsPage(String html) {
  final Element root = parseContent(html);
  return Paginated(
    items: root.querySelectorAll('.b-content__collections_item').map((item) {
      final String title = _text(item.querySelector('.title')).trim();
      return ContentCollection(
        id: title,
        title: title,
        image: _attr(item.querySelector('.cover'), 'src') ?? '',
        url: _attr(item, 'data-url') ?? '',
        amount: int.tryParse(_text(item.querySelector('.num')).trim()) ?? 0,
      );
    }).toList(),
    totalPages: _totalPages(root),
  );
}

// ----------------------------------------------------------------------------- search

List<String> parseSuggestions(String html) => parseContent(html)
    .querySelectorAll('li')
    .map((item) => _text(item.querySelector('.enty')).trim())
    .toSet()
    .toList();

List<SearchableCategory> parseCategoriesPage(String html) {
  List<SearchableCategoryItem> options(Element cat, String selector) {
    final Set<String> seen = {};
    return [
      for (final Element option in cat.querySelectorAll(selector))
        if (seen.add(_attr(option, 'value') ?? ''))
          SearchableCategoryItem(name: option.text.trim(), value: _attr(option, 'value') ?? ''),
    ];
  }

  return [
    for (final Element cat in parseContent(html).querySelectorAll('li.b-topnav__item'))
      if (!cat.classes.contains('single'))
        SearchableCategory(
          name: _text(cat.querySelector('.b-topnav__item-link')).trim(),
          genres: options(cat, 'select.select-category option'),
          years: [
            const SearchableCategoryItem(name: 'за последнее время', value: '-1'),
            ...options(cat, 'select.select-year option'),
          ],
        ),
  ];
}

// --------------------------------------------------------------------------- comments

Paginated<Comment> parseComments(String commentsHtml, String navigationHtml) {
  final Element root = parseContent(commentsHtml);
  final List<Comment> comments = root.querySelectorAll('.comments-tree-item').map((comment) {
    final Element? textRoot = comment.querySelector('.text div');
    final List<CommentText> text = [];
    for (final Node node in textRoot?.nodes ?? const <Node>[]) {
      // Spoilers stand between HTML comments (<!--dle_spoiler-->), whose text is no text.
      if (node.nodeType == Node.COMMENT_NODE) continue;
      final Element? el = node is Element ? node : null;
      if (el != null && el.classes.contains('title_spoiler')) continue;
      final CommentTextType type = switch (el?.localName) {
        'b' => CommentTextType.bold,
        'i' => CommentTextType.inclined,
        'u' => CommentTextType.underline,
        's' => CommentTextType.crossed,
        'br' => CommentTextType.lineBreak,
        _ when el != null && el.classes.contains('text_spoiler') => CommentTextType.spoiler,
        _ => CommentTextType.regular,
      };
      text.add(CommentText(type: type, text: node.text ?? ''));
    }
    return Comment(
      id: _attr(comment, 'data-id') ?? '',
      avatar: _attr(comment.querySelector('.ava img'), 'src') ?? '',
      username: _text(comment.querySelector('.name')).trim(),
      date: _text(comment.querySelector('.date')).replaceAll('оставлен ', '').trim(),
      indent: int.tryParse(_attr(comment, 'data-indent') ?? '') ?? 0,
      likes: int.tryParse(_attr(comment.querySelector('.b-comment__like_it'), 'data-likes_num') ?? '') ?? 0,
      isDisabled: comment.querySelector('.show-likes-comment')?.classes.contains('disabled') ?? false,
      text: text,
    );
  }).toList();
  return Paginated(items: comments, totalPages: _totalPages(parseContent(navigationHtml)));
}

/// Plain text of a provider message that may contain HTML.
String stripHtml(String? message) {
  if (message == null || message.isEmpty) return '';
  try {
    return html_parser.parse('<div>$message</div>').documentElement!.text.trim().replaceAll(RegExp(r'\s+'), ' ');
  } catch (_) {
    return message;
  }
}
