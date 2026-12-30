import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:dio/dio.dart';

import '../../core/device.dart';
import '../../core/i18n.dart';
import '../../core/local_library.dart' show filmKeyOf;
import '../../core/messages.dart';
import '../../core/storage.dart';
import '../../net/cookies.dart';
import '../../net/http.dart';
import '../../net/web_cookies.dart';
import '../models.dart';
import 'parsers.dart';

/// Provider settings, stored as `rezkaConfig` in the config storage (same JSON as RN).
class RezkaConfig {
  const RezkaConfig({
    required this.provider,
    required this.cdn,
    required this.autoCdn,
    required this.userAgent,
    required this.officialMode,
    required this.officialModeShareLink,
  });

  factory RezkaConfig.fromJson(Map<String, Object?> json, RezkaConfig defaults) => RezkaConfig(
        provider: json['provider'] as String? ?? defaults.provider,
        cdn: json['cdn'] as String? ?? defaults.cdn,
        autoCdn: json['autoCdn'] as bool? ?? defaults.autoCdn,
        userAgent: json['userAgentNew'] as String? ?? defaults.userAgent,
        officialMode: json.containsKey('officialMode') ? json['officialMode'] : defaults.officialMode,
        officialModeShareLink:
            json['officialModeShareLink'] as String? ?? defaults.officialModeShareLink,
      );

  final String provider;
  final String cdn;
  final bool autoCdn;
  final String userAgent;

  /// Truthy in the JS sense: older versions stored a provider URL here, newer ones '1'.
  final Object? officialMode;
  final String officialModeShareLink;

  bool get isOfficialMode =>
      officialMode != null && officialMode != false && officialMode != '' && officialMode != 0;

  Map<String, Object?> toJson() => {
        'provider': provider,
        'cdn': cdn,
        'autoCdn': autoCdn,
        'userAgentNew': userAgent,
        'officialMode': officialMode,
        'officialModeShareLink': officialModeShareLink,
      };
}

/// The Rezka provider (port of src/api/RezkaApi, without the Cinemar "external voices").
///
/// Pages are fetched here and parsed in a background isolate (see parsers.dart).
class RezkaApi {
  RezkaApi({
    required this.http,
    required this.secondaryJar,
    required this.configBox,
    required this.misc,
    required this.device,
    required this.videosWithoutAccount,
  });

  final LumenHttp http;
  final CookieJar secondaryJar;
  final StoreBox configBox;
  final StoreBox misc;
  final DeviceInfo device;

  /// The setting: videos are requested as a guest, who may watch what an account without
  /// premium may not.
  final bool Function() videosWithoutAccount;

  /// The guest's cookies; never those of an account.
  final CookieJar guestJar = CookieJar.inMemory();

  static const String name = 'Rezka';
  static const String officialMirror = 'https://hdrzk.org';
  static const String supportEmail = 'mirror@hdrezka.org';
  static const List<String> defaultProviders = [
    'https://rezka.ag',
    'https://rezka-ua.net',
    'http://hdrezka.tv',
    'https://hdrezka.ag',
  ];
  static const List<String> defaultCDNs = [
    'https://prx-cogent.ukrtelcdn.net',
    'https://prx2-cogent.ukrtelcdn.net',
    'https://prx3-cogent.ukrtelcdn.net',
    'https://prx4-cogent.ukrtelcdn.net',
    'https://prx5-cogent.ukrtelcdn.net',
    'https://prx6-cogent.ukrtelcdn.net',
    'https://prx-ams.ukrtelcdn.net',
    'https://stream.voidboost.cc',
    'https://stream.voidboost.top',
    'https://stream.voidboost.link',
    'https://stream.voidboost.club',
  ];

  static const String _configKey = 'rezkaConfig';
  static const String _profileKey = 'rezkaProfile';
  static const Duration _validateTimeout = Duration(seconds: 10);

  /// A film every mirror has, to check that a CDN serves its streams (RN TEST_URL).
  static const String _cdnTestFilm =
      '/films/crime/1316-operaciya-y-i-drugie-priklyucheniya-shurika-1965.html';

  CookieJar get mainJar => http.mainJar;

  // ---------------------------------------------------------------------- configuration

  RezkaConfig get _defaults => RezkaConfig(
        provider: defaultProviders.first,
        cdn: '',
        autoCdn: true,
        userAgent: device.defaultUserAgent,
        officialMode: '1',
        officialModeShareLink: defaultProviders.first,
      );

  RezkaConfig? _config;

  RezkaConfig get config {
    final Map<String, Object?>? stored = configBox.loadMap(_configKey);
    return _config ??= stored == null
        ? _defaults
        : RezkaConfig.fromJson(
            {
              ...stored,
              'userAgentNew': device.customUserAgent(stored['userAgentNew'] as String?),
            },
            _defaults,
          );
  }

  void setConfig(String key, Object? value) {
    if (!configBox.save(_configKey, {...config.toJson(), key: value})) {
      Messages.error('Failed to save config');
      return;
    }
    _config = null;
  }

  /// Build-time override for testing (`--dart-define=REZKA_PROVIDER=https://...`): uses
  /// that mirror as an unofficial provider, whatever the stored config says, until the
  /// provider or the official mode is changed in Settings ([materializeProviderOverride]).
  static const String _providerOverride = String.fromEnvironment('REZKA_PROVIDER');
  static const String _overrideOffKey = 'rezkaProviderOverrideOff';

  bool get _overrideActive =>
      _providerOverride.isNotEmpty && configBox.loadString(_overrideOffKey) != '1';

  /// Whether requests go to the official mirror as the official app (effective value).
  bool get isOfficialMode => !_overrideActive && config.isOfficialMode;

  bool get _isOfficialMode => isOfficialMode;

  /// The provider picked for the unofficial mode (what Settings shows).
  String get configuredProvider => _overrideActive ? _providerOverride : config.provider;

  String get provider {
    if (_overrideActive) return _providerOverride;
    return config.isOfficialMode ? officialMirror : config.provider;
  }

  /// The config as it is in effect, for a backup: with the build-time override active, that
  /// provider rather than the stored one, so that importing it back changes nothing.
  Map<String, Object?> get effectiveConfig => {
        ...config.toJson(),
        if (_overrideActive) ...{'provider': _providerOverride, 'officialMode': ''},
      };

  /// Turns the build-time override into the stored config (that provider, official mode
  /// off) and stops applying it, so Settings changes from there on take effect.
  void materializeProviderOverride() {
    if (!_overrideActive) return;
    setConfig('provider', _providerOverride);
    setConfig('officialMode', '');
    configBox.saveString(_overrideOffKey, '1');
  }

  String get _host => Uri.parse(provider).host;

  String get cdn => config.cdn.isNotEmpty ? config.cdn : defaultCDNs.first;

  /// Request headers. [includeCookies] is for requests made outside [LumenHttp] (the
  /// native player), which do not get the jar applied otherwise.
  Map<String, String> headers({bool includeCookies = false}) =>
      _headers(mainJar, includeCookies: includeCookies);

  /// The headers a video is played with.
  Map<String, String> get videoHeaders => _headers(_guestJar ?? mainJar, includeCookies: true);

  Map<String, String> _headers(CookieJar jar, {bool includeCookies = false}) {
    final bool guest = _isGuest(jar);
    final String host = guest ? Uri.parse(guestProvider).host : _host;
    final String cookies = includeCookies ? http.requestCookies(host, jar) : '';
    return {
      // A Cloudflare clearance is bound to the user agent that earned it.
      'User-Agent': http.cloudflare.clearanceUserAgent(host) ?? config.userAgent,
      if (_isOfficialMode && !guest) ...{
        'X-Hdrezka-Android-App': '1',
        'X-Hdrezka-Android-App-Version': '2.2.1',
      },
      if (cookies.isNotEmpty) 'Cookie': cookies,
    };
  }

  // ------------------------------------------------------------------------- transport

  bool _isGuest(CookieJar? jar) => identical(jar, guestJar);

  /// Where a request made with [jar] goes.
  String _providerOf(CookieJar? jar) => _isGuest(jar) ? guestProvider : provider;

  Future<String> _get(String query, {Variables params = const {}, CookieJar? jar}) =>
      http.get(query, _providerOf(jar), _headers(jar ?? mainJar), params: params, jar: jar);

  Future<String> _post(String query, Variables form, {CookieJar? jar}) => http.postFormData(
        '$query/?t=${DateTime.now().millisecondsSinceEpoch}',
        _providerOf(jar),
        _headers(jar ?? mainJar),
        form,
        jar: jar,
      );

  Future<Map<String, dynamic>?> _postJson(String query, Variables form, {CookieJar? jar}) async {
    final String body = await _post(query, form, jar: jar);
    try {
      final Object? json = jsonDecode(body);
      return json is Map<String, dynamic> ? json : null;
    } catch (_) {
      return null;
    }
  }

  /// Runs a parser in a background isolate. The closure must not capture `this`.
  Future<T> _parse<T>(T Function() parser) async {
    try {
      return await Isolate.run(parser);
    } on ServiceErrorPage catch (error) {
      Messages.errorScreen(code: error.code, title: error.title, info: t('Try again later'));
      rethrow;
    }
  }

  /// The site sends numbers as text at times, in groups of three digits too.
  static num _number(Object? value) =>
      value is num ? value : num.tryParse('$value'.replaceAll(RegExp(r'[\s\u00a0]'), '')) ?? 0;

  /// The answer's message; some endpoints (login) send one per form field instead.
  static String _message(Map<String, dynamic>? json) {
    final Object? message = json?['message'];
    if (message is Map) return stripHtml(message.values.join('\n'));
    return stripHtml(message?.toString());
  }

  /// Checks that a provider URL answers. The deadline stands aside while a Cloudflare
  /// challenge is being worked: the user may be busy with a checkbox.
  Future<void> validateUrl(String url) => _validateUrl(url, mainJar);

  /// Checks that videos can be requested without an account.
  Future<void> validateGuest() => _validateUrl(guestProvider, guestJar);

  Future<void> _validateUrl(String url, CookieJar jar) async {
    final CancelToken cancel = CancelToken();
    bool wasSolving = false;
    final Timer timer = Timer.periodic(_validateTimeout, (_) {
      final bool solving = http.cloudflare.isSolving;
      if (solving || wasSolving) {
        wasSolving = solving;
        return;
      }
      cancel.cancel();
    });
    try {
      await http.get(url, '', _headers(jar), jar: jar, cancelToken: cancel);
    } catch (_) {
      throw HttpException(t('Invalid URL'));
    } finally {
      timer.cancel();
    }
  }

  /// Checks the configured CDN: a film's first stream has to load from it.
  Future<void> validateCdn() async {
    final Film film = await getFilm(_cdnTestFilm);
    final List<FilmStream> streams = film.voices.firstOrNull?.video?.streams ?? const [];
    if (streams.isEmpty) throw HttpException(t('Something went wrong'));
    await validateUrl(Uri.parse(modifyCDN(streams).first.url).origin);
  }

  /// A text file the site serves next to a video (the storyboard).
  Future<String> getFile(String url) => _get(url, jar: _guestJar);

  List<FilmStream> modifyCDN(List<FilmStream> streams) {
    if (config.autoCdn) return streams;
    final String host = cdn;
    return [for (final s in streams) FilmStream(url: updateUrlHost(s.url, host), quality: s.quality)];
  }

  // --------------------------------------------------------------------------- account

  bool _hasSession(CookieJar jar) => jar.get(_host)['dle_password']?.value.isNotEmpty ?? false;

  bool get isSignedIn => _hasSession(mainJar);

  bool get isSecondarySignedIn => _hasSession(secondaryJar);

  /// The official mirror turns away who is not signed in, so a guest goes to the provider
  /// picked for the unofficial mode.
  String get guestProvider => configuredProvider;

  CookieJar? get _guestJar => videosWithoutAccount() ? guestJar : null;

  /// The jar for requests that may be made as somebody else (film page and its streams): a
  /// guest or the second account; null for the main account.
  CookieJar? get _videoJar => _guestJar ?? (isSecondarySignedIn ? secondaryJar : null);

  /// Whether film pages are the main account's, with its bookmarks and what it watched.
  bool get isFilmPageOwn => isSignedIn && _videoJar == null;

  Future<void> _requestLogin(String name, String password, {CookieJar? jar}) async {
    final Map<String, dynamic>? data = await _postJson(
      '/ajax/login/',
      {'login_name': name, 'login_password': password, 'login_not_save': '0'},
      jar: jar,
    );
    if (data?['success'] != true) throw HttpException(_message(data));
  }

  Future<void> login(String name, String password) async {
    await _requestLogin(name, password);
    misc.remove(_profileKey);
  }

  Future<void> logout() async {
    mainJar.reset();
    await WebCookies.clear();
    misc.remove(_profileKey);
  }

  Future<void> loginSecondary(String name, String password) =>
      _requestLogin(name, password, jar: secondaryJar);

  /// See [LumenHttp.resetBotChecks].
  Future<void> resetBotChecks() => http.resetBotChecks(jars: [mainJar, secondaryJar, guestJar]);

  void logoutSecondary() => secondaryJar.reset();

  Future<int?> getSecondaryPremiumDays() async {
    final String html = await _get('/', jar: secondaryJar);
    return _parse(() => parsePremiumDays(html));
  }

  /// The profile is cached until login/logout.
  Future<Profile> getProfile({String? id}) async {
    final Map<String, Object?>? stored = misc.loadMap(_profileKey);
    if (stored != null) {
      final Profile profile = Profile.fromJson(stored);
      return Profile(
        id: profile.id,
        name: profile.name,
        email: profile.email,
        avatar: getStaticUrl(profile.avatar),
        premiumDays: profile.premiumDays,
      );
    }
    final String? userId = mainJar.get(_host)['dle_user_id']?.value ?? id;
    if (userId == null) throw HttpException('Something went wrong');
    final String html = await _get('/user/$userId');
    final Profile profile = await _parse(() => parseProfilePage(html, userId));
    misc.save(_profileKey, profile.toJson());
    return profile;
  }

  /// Brings the cached profile's premium up to date with what a newer page says; false
  /// when nothing changed.
  bool updateProfilePremium(int? days) {
    final Map<String, Object?>? stored = misc.loadMap(_profileKey);
    if (stored == null || Profile.fromJson(stored).premiumDays == days) return false;
    return misc.save(_profileKey, {...stored, 'premiumDays': days});
  }

  Future<UserData> getUserData() async {
    final String html = await _get('/');
    return _parse(() => parseUserDataPage(html));
  }

  /// Fills each notification item with its film card (3 pages at a time).
  Future<List<NotificationGroup>> getFilmsFromNotifications(List<NotificationGroup> groups) async {
    final List<String> links = {for (final g in groups) for (final i in g.items) i.link}.toList();
    final Map<String, FilmCard> films = {};
    for (int i = 0; i < links.length; i += 3) {
      final List<String> batch = links.sublist(i, i + 3 > links.length ? links.length : i + 3);
      await Future.wait(batch.map((link) async => films[link] = await _filmCard(link)));
    }
    return [
      for (final g in groups)
        NotificationGroup(
          date: g.date,
          items: [
            for (final item in g.items)
              NotificationItem(
                name: item.name,
                link: item.link,
                info: item.info,
                film: films[item.link]?.copyWith(info: item.info),
              ),
          ],
        ),
    ];
  }

  /// Kept apart from the batching above: the parse closure goes to another isolate,
  /// and one made inside a closure that uses `this` would take the whole API along.
  Future<FilmCard> _filmCard(String link) async {
    final String html = await _get(link);
    return _parse(() => parseFilmCardPage(html, link));
  }

  String _shareable(String link) =>
      config.isOfficialMode ? updateUrlHost(link, config.officialModeShareLink) : link;

  String profileLink(Profile profile) => _shareable('$provider/user/${profile.id}/');

  String get paymentsLink => _shareable('$provider/payments/');

  String shareLink(Film film) => _shareable(formatUri(film.link, const {}, provider));

  // ------------------------------------------------------------------------- bookmarks

  Future<List<Bookmark>> getBookmarks() async {
    final String html = await _get('/favorites');
    return _parse(() => parseBookmarksPage(html));
  }

  Future<FilmList> getBookmarkedFilms(Bookmark bookmark, int page) async {
    final String id = bookmark.id;
    final String html;
    try {
      html = await _get('/favorites/$id/page/$page/');
    } on NotFoundException {
      return FilmList.empty;
    }
    return _parse(() => parseBookmarkedFilmsPage(html, id));
  }

  Future<void> addBookmark(String filmId, String bookmarkId) async {
    final Map<String, dynamic>? res = await _postJson(
      '/ajax/favorites',
      {'post_id': filmId, 'cat_id': bookmarkId, 'action': 'add_post'},
    );
    if (res?['success'] != true) throw HttpException(_message(res));
  }

  /// The endpoint toggles, so removing is the same call.
  Future<void> removeBookmark(String filmId, String bookmarkId) => addBookmark(filmId, bookmarkId);

  // -------------------------------------------------------------------- recently watched

  List<RecentItem>? _recentItems;
  static const int _recentPerPage = 20;

  /// The whole list is one page on the site; it is cached and paged locally.
  Future<Paginated<RecentItem>> getRecent(int page, {bool refresh = false}) async {
    final List<RecentItem> items;
    final List<RecentItem>? cached = refresh ? null : _recentItems;
    if (cached != null) {
      items = cached;
    } else {
      final String html = await _get('/continue/');
      items = await _parse(() => parseRecentPage(html));
      _recentItems = items;
    }
    final int start = (page - 1) * _recentPerPage;
    final int end = page * _recentPerPage;
    return Paginated(
      items: start >= items.length ? const [] : items.sublist(start, end > items.length ? items.length : end),
      totalPages: (items.length / _recentPerPage).ceil(),
    );
  }

  /// The account's history entry of the film at [link], null when there is none. Entries have
  /// ids of their own, which nothing but the history page tells.
  Future<RecentItem?> findRecent(String link) async {
    final String html = await _get('/continue/');
    final List<RecentItem> items = await _parse(() => parseRecentPage(html));
    final String key = filmKeyOf(link);
    return items.where((item) => filmKeyOf(item.link) == key).firstOrNull;
  }

  Future<void> removeRecent(String filmId) async {
    final Map<String, dynamic>? data =
        await _postJson('/engine/ajax/cdn_saves_remove.php', {'id': filmId});
    if (data?['success'] != true) throw HttpException(_message(data));
  }

  Future<ApiResult> hideRecent(String filmId) async {
    final Map<String, dynamic>? data =
        await _postJson('/engine/ajax/cdn_saves_view.php', {'id': filmId});
    if (data?['success'] != true) throw HttpException(_message(data));
    return ApiResult(success: true, message: _message(data));
  }

  void unloadRecent() => _recentItems = null;

  // ----------------------------------------------------------------------------- films

  static const String _sliderKey = '.b-newest_slider__wrapper';

  List<MenuItem> get homeMenu => [
        MenuItem(
          id: 'slider',
          title: t('Hot New Releases'),
          path: '/engine/ajax/get_newest_slider_content.php',
          variables: const {'id': '0'},
          key: _sliderKey,
        ),
        MenuItem(id: 'new', title: t('New Releases'), path: '/new'),
        MenuItem(
          id: 'watching',
          title: t('Watching Now'),
          path: '/new',
          variables: const {'filter': 'watching'},
        ),
        MenuItem(
          id: 'popular',
          title: t('Popular'),
          path: '/new',
          variables: const {'filter': 'popular'},
        ),
        MenuItem(id: 'soon', title: t('Awaiting'), path: '/announce'),
      ];

  List<MenuItem> categoryMenu(String link) {
    if (link.contains('/best/')) {
      return [MenuItem(id: 'category', title: 'Category', path: link, isHidden: true)];
    }
    return [
      MenuItem(id: 'last', title: t('Last Additions'), path: link, variables: const {'filter': 'last'}),
      MenuItem(id: 'popular', title: t('Popular'), path: link, variables: const {'filter': 'popular'}),
      MenuItem(id: 'soon', title: t('Awaiting'), path: link, variables: const {'filter': 'soon'}),
      MenuItem(id: 'watching', title: t('Watching Now'), path: link, variables: const {'filter': 'watching'}),
    ];
  }

  List<SortingOption> get sortingOptions => [
        SortingOption(label: t('All'), value: FilmSorting.all),
        SortingOption(label: t('Films'), value: FilmSorting.films),
        SortingOption(label: t('Series'), value: FilmSorting.series),
        SortingOption(label: t('Multfilms'), value: FilmSorting.cartoons),
        SortingOption(label: t('Anime'), value: FilmSorting.anime),
      ];

  Future<FilmList> getHomeMenuFilms(MenuItem menu, int page, {String? sort}) async {
    if (menu.key == _sliderKey) {
      final Variables variables =
          sort == null ? menu.variables : applyFilmSorting(sort, menu.variables, 'id');
      final String html = await _post(menu.path, variables);
      return _parse(() => parseSliderFragment(html));
    }
    return getFilms(page, path: menu.path, variables: menu.variables, key: menu.key, sort: sort);
  }

  Future<FilmList> getFilms(
    int page, {
    String path = '',
    Variables variables = const {},
    String? key,
    String? sort,
  }) async {
    final Variables params = sort == null ? variables : applyFilmSorting(sort, variables);
    final String html;
    try {
      html = await _get('${path == '/' ? '' : path}/page/$page/', params: params);
    } on NotFoundException {
      // An empty listing (no films for a filter, a page past the end) is a 404.
      return FilmList.empty;
    }
    return _parse(() => parseFilmListPage(html, key));
  }

  Future<Film> getFilm(String link) async {
    // The page carries the player payload, so it is requested as whoever the videos are;
    // bookmarks are unknown when that is not the main account (see getFilmBookmarks).
    final CookieJar? jar = _videoJar;
    final String provider = _providerOf(jar);
    final bool elsewhere = provider != this.provider;
    String html = await _get(elsewhere ? updateUrlHost(link, provider) : link, jar: jar);
    // Everything the page links to is opened as usual.
    if (elsewhere) html = html.replaceAll('$provider/', '${this.provider}/');
    final bool includeBookmarks = jar == null;
    return _parse(
      () => parseFilmPage(html, link: link, provider: provider, includeBookmarks: includeBookmarks),
    );
  }

  /// Bookmark categories of a film for the main account.
  Future<List<Bookmark>> getFilmBookmarks(String link) async {
    final String html = await _get(link);
    return _parse(() => parseFilmBookmarksPage(html));
  }

  Future<String?> getFilmTrailer(String filmId) async {
    final Map<String, dynamic>? result =
        await _postJson('/engine/ajax/gettrailervideo.php', {'id': filmId});
    if (result?['success'] != true) return null;
    final String code = result!['code'] as String? ?? '';
    final int start = code.indexOf('https://');
    final int end = code.indexOf('lay=1');
    return start == -1 || end == -1 ? null : code.substring(start, end + 5);
  }

  Future<FilmVoice> getFilmSeasons(Film film, FilmVoice voice) async {
    final Map<String, dynamic>? result = await _postJson(
      '/ajax/get_cdn_series',
      {'id': film.id, 'translator_id': voice.id, 'action': 'get_episodes'},
      jar: _guestJar,
    );
    if (result == null) throw HttpException('Failed to get seasons');
    final String seasons = result['seasons']?.toString() ?? '';
    final String episodes = result['episodes']?.toString() ?? '';
    return voice.withSeasons(await _parse(() => parseSeasonsFragment(seasons, episodes)));
  }

  Future<FilmVideo> _requestVideo(Variables form) async {
    final CookieJar? jar = _videoJar;
    final Map<String, dynamic>? json = await _postJson('/ajax/get_cdn_series', form, jar: jar);
    if (json?['success'] != true) throw HttpException(_message(json));
    final String provider = _providerOf(jar);
    final Map<String, dynamic> payload = json!;
    try {
      final FilmVideo video = await _parse(() => parseFilmVideo(payload, provider));
      return FilmVideo(
        streams: modifyCDN(video.streams),
        subtitles: video.subtitles,
        storyboardUrl: video.storyboardUrl,
      );
    } catch (error) {
      Messages.error(error);
      return const FilmVideo(streams: []);
    }
  }

  Future<FilmVideo> getFilmStreamsByVoice(Film film, FilmVoice voice) => _requestVideo({
        'id': film.id,
        'translator_id': voice.id,
        'is_camrip': voice.isCamrip,
        'is_ads': voice.isAds,
        'is_director': voice.isDirector,
        'action': 'get_movie',
      });

  Future<FilmVideo> getFilmStreamsByEpisodeId(
    Film film,
    FilmVoice voice,
    String seasonId,
    String episodeId,
  ) =>
      _requestVideo({
        'id': film.id,
        'translator_id': voice.id,
        'season': seasonId,
        'episode': episodeId,
        'action': 'get_stream',
      });

  /// Throws when the site was not reached. Its answer says nothing: it is
  /// `success: false` even when it saved.
  Future<void> saveWatch({
    required String filmId,
    required String voiceId,
    String? seasonId,
    String? episodeId,
  }) async {
    await _postJson('/ajax/send_save', {
      'post_id': filmId,
      'translator_id': voiceId,
      'season': seasonId ?? '0',
      'episode': episodeId ?? '0',
      'current_time': '1',
    });
  }

  Future<void> saveScheduleWatch(String id) async {
    final Map<String, dynamic>? data =
        await _postJson('/engine/ajax/schedule_watched.php', {'id': id});
    if (data?['success'] != true) {
      final String message = _message(data);
      throw HttpException(message.isEmpty ? 'Something went wrong' : message);
    }
  }

  Future<RatingResult> postRating(String filmId, int rating) async {
    final Map<String, dynamic>? data = await _postJson(
      '/engine/ajax/rating.php',
      {'news_id': filmId, 'go_rate': '$rating', 'skin': 'hdrezka'},
    );
    if (data?['success'] != true) throw HttpException('Failed to update rating');
    return RatingResult(
      num: _number(data!['num']).toDouble(),
      votes: _number(data['votes']).toInt(),
    );
  }

  // ------------------------------------------------------------------ actor, collections

  Future<Actor> getActorDetails(String link) async {
    final String html = await _get(link);
    return _parse(() => parseActorPage(html));
  }

  Future<Paginated<ContentCollection>> getCollections(int page) async {
    final String html = await _get('/collections/page/$page/');
    return _parse(() => parseCollectionsPage(html));
  }

  // ---------------------------------------------------------------------------- search

  Future<FilmList> search(String query, int page) async {
    final String html = await _get(
      '/search/',
      params: {'do': 'search', 'subaction': 'search', 'q': query, 'page': '$page'},
    );
    return _parse(() => parseFilmListPage(html, null));
  }

  Future<List<String>> searchSuggestions(String query) async {
    final String html = await _post('/engine/ajax/search.php', {'q': query});
    return _parse(() => parseSuggestions(html));
  }

  Future<List<SearchableCategory>> loadAdditionalContent() async {
    final String html = await _get('/collections');
    return _parse(() => parseCategoriesPage(html));
  }

  // -------------------------------------------------------------------------- comments

  Future<Paginated<Comment>> getComments(String filmId, int page) async {
    final String body = await _get('/ajax/get_comments', params: {
      't': '${DateTime.now().millisecondsSinceEpoch}',
      'news_id': filmId,
      'cstart': '$page',
      'type': '0',
      'comment_id': '0',
      'skin': 'hdrezka',
    });
    final Object? json;
    try {
      json = jsonDecode(body);
    } catch (_) {
      throw HttpException('Failed to fetch comments');
    }
    if (json is! Map<String, dynamic>) throw HttpException('Failed to fetch comments');
    final String comments = json['comments']?.toString() ?? '';
    final String navigation = json['navigation']?.toString() ?? '';
    return _parse(() => parseComments(comments, navigation));
  }

  Future<LikeResult> postLike(String commentId) async {
    final Map<String, dynamic>? data =
        await _postJson('/engine/ajax/comments_like.php', {'id': commentId});
    if (data?['success'] != true) throw HttpException('Failed to like a comment');
    return LikeResult(
      count: _number(data!['count']).toInt(),
      isPlus: data['type'] == 'plus',
    );
  }

  /// Posts a comment. Returns a moderation notice, or '' when it was published.
  Future<String> postComment(String filmId, String text, {String? replyToId}) async {
    // The site's own page sets this cookie once comments are open, and the handler
    // refuses the post without it.
    mainJar.seed(_host, 'allowed_comments', '1');
    final String result = await http.postEncoded(
      '/ajax/add_comment/',
      provider,
      {...headers(), 'X-Requested-With': 'XMLHttpRequest', 'Origin': provider},
      {
        'comments': text,
        'post_id': filmId,
        'type': '0',
        'parent': replyToId ?? '0',
        'g_recaptcha_response': '',
        'has_adb': '2',
        'replyto_id': ?replyToId,
      },
    );
    final Object? data;
    try {
      data = jsonDecode(result);
    } catch (_) {
      final String message = stripHtml(result);
      throw HttpException(message.isEmpty
          ? 'Failed to post a comment'
          : message.substring(0, message.length > 300 ? 300 : message.length));
    }
    if (data is! Map<String, dynamic>) throw HttpException('Failed to post a comment');
    final Object? raw = data['message'];
    final String message = stripHtml(raw is List ? raw.join(' ') : raw?.toString());
    if (data['on_moderation'] == true) {
      return message.isNotEmpty
          ? 'Комментарий успешно добавлен. $message'
          : 'Комментарий находится на модерации.';
    }
    if (data['success'] != true) {
      throw HttpException(message.isEmpty ? 'Failed to post a comment' : message);
    }
    return '';
  }
}
