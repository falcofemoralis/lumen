import 'dart:async';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/api/models.dart';
import 'package:lumen/api/rezka/rezka_api.dart';
import 'package:lumen/integrations/background.dart';
import 'package:lumen/integrations/tv_channels.dart';
import 'package:lumen/net/site_images.dart';

class _Api implements RezkaApi {
  @override
  String provider = 'https://rezka-ua.net';

  @override
  Map<String, String> headers({bool includeCookies = false}) =>
      {'User-Agent': 'UA', if (includeCookies) 'Cookie': 'a=1'};

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Response implements FileServiceResponse {
  _Response(this.statusCode, {this.type = '.jpg', Stream<List<int>>? content})
      : content = content ?? Stream.value([1, 2, 3]);

  @override
  final int statusCode;
  final String type;

  @override
  final Stream<List<int>> content;

  @override
  String get fileExtension => type;

  @override
  int? get contentLength => null;

  @override
  String? get eTag => null;

  @override
  DateTime get validTill => DateTime(2030);
}

/// Hosts answer as told; the others are not to be asked.
class _Service extends FileService {
  final List<(String, Map<String, String>?)> asked = [];
  final Map<String, Future<FileServiceResponse> Function()> hosts = {};

  List<String> get askedHosts => [for (final (url, _) in asked) Uri.parse(url).host];

  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) {
    asked.add((url, headers));
    return hosts[Uri.parse(url).host]!();
  }
}

void main() {
  const String poster = 'https://static.hdrezka.ac/i/2026/1/2/poster.jpg';
  late _Api api;
  late bool fromMirror;
  late SiteImages images;

  setUp(() {
    api = _Api();
    fromMirror = true;
    images = SiteImages(api: api, isFromMirror: () => fromMirror);
  });

  test('images come from the mirror of the moment', () {
    expect(images.resolve(poster), 'https://rezka-ua.net/i/2026/1/2/poster.jpg');
    expect(images.resolve('https://statichdrezka.ac/i/nopersonphoto.png'),
        'https://rezka-ua.net/i/nopersonphoto.png');
    api.provider = 'http://hdrezka.tv';
    expect(images.resolve('$poster?v=2'), 'http://hdrezka.tv/i/2026/1/2/poster.jpg?v=2');
    api.provider = 'http://192.168.0.2:8080';
    expect(images.resolve(poster), 'http://192.168.0.2:8080/i/2026/1/2/poster.jpg');
  });

  test('what is not on the image host is left alone', () {
    for (final String url in [
      '',
      '/storage/emulated/0/poster.jpg',
      'https://rezka-ua.net/i/share.jpg',
      'https://prx-cogent.ukrtelcdn.net/frames/1.jpg',
      'https://static.example.com/rezka.jpg',
    ]) {
      expect(images.resolve(url), url);
    }
  });

  group('loading', () {
    const String site = 'static.hdrezka.ac';
    const String mirror = 'rezka-ua.net';
    late _Service service;
    late SiteImageService loader;

    setUp(() {
      fromMirror = false;
      service = _Service();
      loader = SiteImageService(
        images,
        service: service,
        patience: const Duration(milliseconds: 50),
        lastPatience: const Duration(milliseconds: 200),
      );
      service.hosts[mirror] = () async => _Response(200);
    });

    Future<List<int>> load([String url = poster]) async {
      final FileServiceResponse response = await loader.get(url);
      expect(response.statusCode, 200);
      return [for (final part in await response.content.toList()) ...part];
    }

    test('the mirror is not bothered while the image host works', () async {
      service.hosts[site] = () async => _Response(200);
      expect(await load(), [1, 2, 3]);
      expect(await load(), [1, 2, 3]);
      expect(service.asked, [(poster, null), (poster, null)]);
      expect(images.resolve(poster), poster);
    });

    final Map<String, Future<FileServiceResponse> Function()> blocked = {
      'refuses': () async => throw 'refused',
      'never answers': () => Completer<FileServiceResponse>().future,
      'puts a page in its place': () async => _Response(200, type: '.html'),
      'forbids': () async => _Response(403),
      'goes silent half way': () async =>
          _Response(200, content: (StreamController<List<int>>()..add([1])).stream),
      'is cut half way': () async => _Response(
            200,
            content: Stream.fromIterable([1, 2]).map((i) => i == 1 ? [1] : throw 'reset'),
          ),
    };
    for (final MapEntry(key: how, value: answer) in blocked.entries) {
      test('a host that $how: the mirror has it, and is asked first from then on', () async {
        service.hosts[site] = answer;
        expect(await load(), [1, 2, 3]);
        expect(service.askedHosts, [site, mirror]);
        expect(service.asked.last.$2, {'User-Agent': 'UA', 'Cookie': 'a=1'});

        expect(await load(), [1, 2, 3]);
        expect(service.askedHosts, [site, mirror, mirror]);
        expect(images.resolve(poster), startsWith('https://$mirror/'));
      });
    }

    test('an image the site does not have is not looked for elsewhere', () async {
      service.hosts[site] = () async => _Response(404);
      expect((await loader.get(poster)).statusCode, 404);
      expect(service.askedHosts, [site]);
    });

    test('with no network at all nothing is concluded', () async {
      service.hosts[site] = () async => throw 'offline';
      service.hosts[mirror] = () async => throw 'offline too';
      await expectLater(loader.get(poster), throwsA('offline'));
      expect(images.isMirrorFirst, isFalse);
    });

    test('a page put in place of the image never gets into the cache', () async {
      service.hosts[site] = () async => _Response(200, type: '.html');
      service.hosts[mirror] = () async => _Response(200, type: '.html');
      await expectLater(loader.get(poster), throwsStateError);
    });

    test('a slow network gets its time from the second one', () async {
      Future<FileServiceResponse> slow() =>
          Future.delayed(const Duration(milliseconds: 120), () => _Response(200));
      service.hosts[site] = slow;
      service.hosts[mirror] = slow;
      expect(await load(), [1, 2, 3]);
    });

    test('the setting: the mirror first, the image host if that fails', () async {
      fromMirror = true;
      service.hosts[site] = () async => _Response(200);
      expect(await load(), [1, 2, 3]);
      expect(service.askedHosts, [mirror]);

      service.hosts[mirror] = () async => _Response(404);
      expect(await load(), [1, 2, 3]);
      expect(service.askedHosts, [mirror, mirror, site]);
      expect(images.isMirrorFirst, isTrue);

      service.hosts[mirror] = () async => throw 'refused';
      expect(await load(), [1, 2, 3]);
      expect(images.isMirrorFirst, isFalse);

      // Changing it starts over.
      fromMirror = false;
      expect(images.isMirrorFirst, isFalse);
    });

    test('preview frames go where they always did', () async {
      const String frame = 'https://prx-cogent.ukrtelcdn.net/frames/1.jpg';
      service.hosts['prx-cogent.ukrtelcdn.net'] = () async => throw 'refused';
      await expectLater(() => loader.get(frame), throwsA('refused'));
      expect(service.asked, [(frame, null)]);
    });
  });

  test('cards on the home screen of a TV and in its search follow', () {
    const FilmCard card = FilmCard(
      id: '1',
      link: '/films/1-film.html',
      type: FilmType.film,
      poster: poster,
      title: 'Film',
      subtitle: '2026',
    );
    const String mirrored = 'https://rezka-ua.net/i/2026/1/2/poster.jpg';
    expect(TvChannels.programsOf([card], images).single['poster'], mirrored);
    expect(searchRowsOf([card], images).single['poster'], mirrored);
  });
}
