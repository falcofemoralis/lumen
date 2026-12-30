import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/api/models.dart';
import 'package:lumen/api/providers.dart';
import 'package:lumen/api/rezka/rezka_api.dart';
import 'package:lumen/core/backup.dart';
import 'package:lumen/core/config.dart';
import 'package:lumen/core/providers.dart';
import 'package:lumen/net/cookies.dart';

import 'fakes.dart';

const String _mirror = 'https://mirror.example';
const String _official = RezkaApi.officialMirror;
const String _clearance = 'techaro.lol-anubis-auth-site';

/// The site, on every host: keeps what was asked and starts a session of its own.
class _Site implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  /// Instead of the usual one.
  Map<String, Object?>? answer;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancel) async {
    requests.add(options);
    final Uri uri = options.uri;
    final String text = answer != null
        ? jsonEncode(answer)
        : uri.path.startsWith('/ajax/')
        ? jsonEncode({'success': true, 'url': '', 'thumbnails': '/thumbs/1', 'seasons': '', 'episodes': ''})
        : '<html><body><div class="b-post__title"><h1>Film</h1></div>'
            '<table class="b-post__info"><tr><td><h2>Жанр</h2></td>'
            '<td><a href="${uri.origin}/films/drama/">Drama</a></td></tr></table>'
            '<a class="b-translator__item active" title="A" data-translator_id="56"></a>'
            '<a class="b-translator__item" title="B" data-translator_id="57"></a></body></html>';
    return ResponseBody.fromString(text, 200, headers: {
      'set-cookie': ['PHPSESSID=${requests.length}; path=/'],
    });
  }

  @override
  void close({bool force = false}) {}

  RequestOptions get last => requests.last;
  Map<String, String> get cookies => parseCookieHeader(last.headers['Cookie'] as String? ?? '');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MemoryStorage storage;
  late ProviderContainer container;
  late RezkaApi api;
  late _Site site;

  void start({required bool official}) {
    storage = MemoryStorage();
    storage.config.save('rezkaConfig', {'provider': _mirror, 'officialMode': official ? '1' : ''});
    container = ProviderContainer.test(overrides: [
      storageProvider.overrideWithValue(storage),
      deviceProvider.overrideWithValue(testDevice),
    ]);
    api = container.read(apiProvider);
    site = _Site();
    api.http.dio.httpClientAdapter = site;
    final String host = Uri.parse(api.provider).host;
    api.mainJar
      ..seed(host, 'dle_password', 'main')
      ..seed(host, _clearance, 'passed');
  }

  void guest(bool value) =>
      container.read(configProvider.notifier).set('videosWithoutAccount', value);

  final Film film = testFilm('1');
  final FilmVoice voice = testVoice('56');

  /// Everything a video takes.
  final Map<String, Future<Object?> Function()> videoRequests = {
    'page': () => api.getFilm('/films/1-film.html'),
    'seasons': () => api.getFilmSeasons(film, voice),
    'film': () => api.getFilmStreamsByVoice(film, voice),
    'episode': () => api.getFilmStreamsByEpisodeId(film, voice, '1', '2'),
    'storyboard': () => api.getFile('${api.guestProvider}/thumbs/1'),
  };

  test('off: as before, the account asks for everything', () async {
    start(official: false);
    for (final MapEntry(:key, :value) in videoRequests.entries) {
      await value();
      expect(site.cookies['dle_password'], 'main', reason: key);
    }
    expect(api.videoHeaders, api.headers(includeCookies: true));
    expect(api.videoHeaders['Cookie'], contains('dle_password=main'));
    expect(api.isFilmPageOwn, isTrue);
  });

  test('videos are asked for without the account, the rest with it', () async {
    start(official: false);
    guest(true);
    for (final MapEntry(:key, :value) in videoRequests.entries) {
      await value();
      expect(site.cookies.containsKey('dle_password'), isFalse, reason: key);
      // The robot check is not to be passed again for the guest.
      expect(site.cookies[_clearance], 'passed', reason: key);
      expect(site.last.uri.origin, _mirror, reason: key);
    }
    expect(api.videoHeaders['Cookie'], isNot(contains('dle_password')));
    expect(api.isFilmPageOwn, isFalse);

    await api.getFilmBookmarks('/films/1-film.html');
    expect(site.cookies['dle_password'], 'main');
    await api.saveWatch(filmId: '1', voiceId: '56');
    expect(site.cookies['dle_password'], 'main');

    guest(false);
    await videoRequests['page']!();
    expect(site.cookies['dle_password'], 'main');
  });

  test("the guest's session is its own and is not stored", () async {
    start(official: false);
    guest(true);
    await videoRequests['page']!();
    await videoRequests['film']!();
    expect(site.cookies['PHPSESSID'], '1');
    expect(api.mainJar.get('mirror.example').containsKey('PHPSESSID'), isFalse);
    expect(storage.secondaryCookies.keys, isEmpty);
  });

  test('goes before the second account', () async {
    start(official: false);
    api.secondaryJar.seed('mirror.example', 'dle_password', 'second');
    await videoRequests['film']!();
    expect(site.cookies['dle_password'], 'second');
    guest(true);
    await videoRequests['film']!();
    expect(site.cookies.containsKey('dle_password'), isFalse);
  });

  test('in the official mode the guest goes to the provider', () async {
    start(official: true);
    guest(true);
    final Film page = await api.getFilm('$_official/films/1-film.html');
    expect(site.last.uri.toString(), '$_mirror/films/1-film.html');
    expect(site.last.headers.keys.where((k) => k.startsWith('X-Hdrezka')), isEmpty);
    // What the page links to is opened where the account is.
    expect(page.genres.single.link, '$_official/films/drama/');

    final FilmVideo video = await api.getFilmStreamsByVoice(film, voice);
    expect(site.last.uri.origin, _mirror);
    expect(video.storyboardUrl, '$_mirror/thumbs/1');
    expect(api.videoHeaders.keys.where((k) => k.startsWith('X-Hdrezka')), isEmpty);
    expect(api.videoHeaders['Cookie'] ?? '', isNot(contains('dle_password')));

    await api.getFilmBookmarks('/films/1-film.html');
    expect(site.last.uri.origin, _official);
    expect(site.last.headers['X-Hdrezka-Android-App'], '1');
    expect(site.cookies['dle_password'], 'main');
  });

  test('numbers the site sends as text are read', () async {
    start(official: false);
    site.answer = {'success': true, 'num': '8.75', 'votes': '1 234', 'count': '7', 'type': 'plus'};
    final RatingResult rating = await api.postRating('1', 9);
    expect((rating.num, rating.votes), (8.75, 1234));
    expect((await api.postLike('1')).count, 7);

    site.answer = {'success': true, 'num': 9, 'votes': 12, 'count': 3, 'type': 'plus'};
    final RatingResult plain = await api.postRating('1', 9);
    expect((plain.num, plain.votes), (9, 12));
    expect((await api.postLike('1')).count, 3);
  });

  test('is off by default and part of the network settings of a backup', () {
    expect(DeviceConfig.defaults['videosWithoutAccount'], isFalse);
    expect(sectionConfig(BackupSection.settingsNetwork, {'videosWithoutAccount': true}),
        {'videosWithoutAccount': true});
  });
}
