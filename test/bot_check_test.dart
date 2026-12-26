import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/net/cloudflare.dart';
import 'package:lumen/net/cookies.dart';
import 'package:lumen/net/http.dart';

import 'fakes.dart';

const String _host = '127.0.0.1';
const String _clearance = 'techaro.lol-anubis-auth-site';
const String _verification = 'techaro.lol-anubis-cookie-verification-site';

/// A site behind Anubis.
class _Site {
  late HttpServer server;
  final Set<String> accepted = {};
  bool passable = true;

  /// Removes a clearance it refuses and answers with 200, as rezka-ua.net does; else it only
  /// checks again.
  bool removes = false;

  /// Answers one in two requests that late.
  Duration late = Duration.zero;
  int requests = 0;
  int solved = 0;
  int challenges = 0;
  final List<String> wrong = [];

  String get url => 'http://$_host:${server.port}/page';

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final Map<String, String> cookies =
          parseCookieHeader(request.headers.value('cookie') ?? '');
      final HttpResponse response = request.response;
      if (request.uri.path.endsWith('/pass-challenge')) {
        final Map<String, String> q = request.uri.queryParameters;
        final String hash = sha256.convert(ascii.encode('data${q['id']}${q['nonce']}')).toString();
        if (cookies[_verification] != q['id'] || q['response'] != hash || !hash.startsWith('0')) {
          wrong.add('${cookies[_verification]} for ${q['id']}');
          response.statusCode = 500;
        } else {
          final String token = 'token${++solved}';
          if (passable) accepted.add(token);
          response
            ..statusCode = 302
            ..headers.add('set-cookie', '$_clearance=$token; Path=/; Max-Age=600000');
        }
      } else if (accepted.contains(cookies[_clearance])) {
        response.write('content ${cookies['dle_password'] ?? ''}');
      } else {
        final String id = 'c${++challenges}';
        if (removes) {
          response.headers.add('set-cookie', '$_clearance=; Path=/; Max-Age=0');
          if (requests++ % 2 == 1) await Future<void>.delayed(late);
        }
        response
          ..statusCode = removes ? 200 : 403
          ..headers.add('set-cookie', '$_verification=$id; Path=/; Max-Age=1800')
          ..write('<script id="anubis_challenge" type="application/json">${jsonEncode({
                'rules': {'algorithm': 'fast', 'difficulty': 1},
                'challenge': {'id': id, 'randomData': 'data$id'},
              })}</script>');
      }
      await response.close();
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Site site;
  late MemoryStorage storage;
  late CookieJar jar;
  late CookieJar secondary;
  late LumenHttp http;

  setUp(() async {
    HttpOverrides.global = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('lumen/web_cookies'),
      (call) async => true,
    );
    site = _Site();
    await site.start();
    storage = MemoryStorage();
    jar = CookieJar(storage.cookies);
    secondary = CookieJar(storage.secondaryCookies);
    http = LumenHttp(mainJar: jar, cloudflare: Cloudflare(jar: jar, misc: storage.misc));
    // Left from long ago: not expired, but the site takes it no more.
    jar.set(_host, {
      for (final (String name, String value) in [
        (_clearance, 'old'),
        (_verification, 'old'),
        ('dle_password', 'me'),
      ])
        name: StoredCookie(
            name: name, value: value, expires: DateTime.now().add(const Duration(days: 6))),
    });
  });
  tearDown(() => site.server.close(force: true));

  Future<String> get([CookieJar? jar]) => http.get(site.url, '', const {}, jar: jar);

  test('a clearance the site refuses is earned anew, the session stays', () async {
    expect(await get(), 'content me');
    expect(site.solved, 1);
    // And lasts, after a restart too.
    expect(CookieJar(storage.cookies).get(_host)[_clearance]!.value, 'token1');
    expect(await get(), 'content me');
    expect(site.solved, 1);
  });

  test('requests at once pass the check once', () async {
    expect(await Future.wait([for (int i = 0; i < 8; i++) get()]), everyElement('content me'));
    expect(site.wrong, isEmpty);
    expect(site.solved, 1);
  });

  test('a late answer does not take away what another request earned', () async {
    site
      ..removes = true
      ..late = const Duration(milliseconds: 300);
    expect(await Future.wait([for (int i = 0; i < 8; i++) get()]), everyElement('content me'));
    expect(site.wrong, isEmpty);
    expect(site.solved, 1);
    expect(jar.get(_host)[_clearance]?.value, 'token1');
  });

  test('also when the second account meets it', () async {
    secondary.seed(_host, 'dle_password', 'second');
    expect(await get(secondary), 'content second');
    expect(site.wrong, isEmpty);
    expect(await get(), 'content me');
    expect(site.solved, 1);
  });

  test('a check that cannot be passed ends, and is not taken for a block or a page', () async {
    site.passable = false;
    for (final bool removes in [false, true]) {
      site.removes = removes;
      await expectLater(
        get(),
        throwsA(isA<HttpException>()
            .having((e) => e.message, 'message', 'The site check was not passed')),
      );
    }
    expect(site.solved, 2);
  });

  test('the reset forgets the checks on every host, but no session', () async {
    jar.seed('other.example', 'cf_clearance', 'x');
    jar.seed('other.example', 'dle_password', 'x');
    secondary.seed(_host, _verification, 'x');
    storage.misc.save('cloudflareUserAgent', {'other.example': 'UA'});
    await http.resetBotChecks(jars: [jar, secondary]);
    expect(CookieJar(storage.cookies).get(_host).keys, ['dle_password']);
    expect(jar.get('other.example').keys, ['dle_password']);
    expect(secondary.get(_host), isEmpty);
    expect(http.cloudflare.clearanceUserAgent('other.example'), isNull);
  });
}
