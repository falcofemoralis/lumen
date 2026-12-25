import 'dart:convert';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../core/messages.dart';
import 'cookies.dart';

/// Anubis proof-of-work bot checks (port of the RN app's src/util/Anubis).
///
/// The interstitial embeds a challenge; the answer is the smallest nonce whose
/// sha256(randomData + nonce) starts with `difficulty` zeros. It is computed in a
/// background isolate so the UI keeps running, then sent to pass-challenge, whose
/// redirect carries the clearance cookie.
class Anubis {
  Anubis({required this.jar, required this.dio});

  final CookieJar jar;
  final Dio dio;

  static const String _passChallengePath = '/.within.website/x/cmd/anubis/api/pass-challenge';
  static const String _verificationCookie = 'techaro.lol-anubis-cookie-verification';

  static bool isChallenge(String body) =>
      body.contains('anubis_challenge') || body.contains('/.within.website/x/cmd/anubis/');

  final Map<String, Future<bool>> _inFlight = {};

  String _passCookies(String hostname, String challengeId) {
    final CookieMap cookies = jar.get(hostname);
    final bool hasVerification = cookies.keys.any((name) => name.startsWith(_verificationCookie));
    return buildCookieHeader({
      ...cookies,
      if (!hasVerification)
        _verificationCookie: StoredCookie(name: _verificationCookie, value: challengeId),
    });
  }

  bool _hasClearance(String hostname) => jar.get(hostname).values.any(
        (c) =>
            c.name.contains('anubis') &&
            !c.name.contains('verification') &&
            c.value.isNotEmpty &&
            !c.isExpired,
      );

  /// One solve at a time per host: a challenge is bound to its verification cookie and
  /// overlapping solves would clobber each other's.
  Future<bool> solve(String url, String body, String? userAgent) {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return Future.value(false);
    if (_hasClearance(uri.host)) return Future.value(true);
    return _inFlight[uri.host] ??=
        _doSolve(uri, url, body, userAgent).whenComplete(() {
          // Block body: the removed entry is this very future, and a future returned
          // from the callback would be awaited, so it would wait on itself forever.
          _inFlight.remove(uri.host);
        });
  }

  Future<bool> _doSolve(Uri uri, String originalUrl, String body, String? userAgent) async {
    final _Challenge? challenge = _Challenge.parse(body);
    if (challenge == null) {
      Messages.error('[Anubis] could not parse challenge');
      return false;
    }

    final Stopwatch elapsed = Stopwatch()..start();
    final Map<String, String> params = {'id': challenge.id, 'redir': originalUrl};

    switch (challenge.algorithm) {
      case 'fast':
      case 'slow':
        final String randomData = challenge.randomData;
        final int difficulty = challenge.difficulty;
        final (int, String) solution = await Isolate.run(() => _solvePow(randomData, difficulty));
        params['response'] = solution.$2;
        params['nonce'] = '${solution.$1}';
      case 'metarefresh':
        // No work, only a short wait.
        await Future<void>.delayed(Duration(seconds: challenge.difficulty + 1));
      default:
        Messages.error('[Anubis] unsupported algorithm: ${challenge.algorithm}');
        return false;
    }
    params['elapsedTime'] = '${elapsed.elapsedMilliseconds}';

    final String origin = '${uri.scheme}://${uri.authority}';
    final String query = params.entries
        .map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    final String passUrl = '$origin${challenge.basePrefix}$_passChallengePath?$query';

    try {
      // Not following the redirect: the clearance cookie is on it.
      final Response<String> response = await dio.get<String>(
        passUrl,
        options: Options(
          followRedirects: false,
          headers: {
            'User-Agent': ?userAgent,
            // The challenge response set the verification cookie (its name carries a
            // per-deployment suffix, its value is the challenge id) and pass-challenge
            // requires it back, so the host's jar is sent as it is.
            'Cookie': _passCookies(uri.host, challenge.id),
          },
        ),
      );
      jar.absorb(uri.host, response.headers['set-cookie'] ?? const []);
    } catch (error) {
      Messages.error('[Anubis] pass-challenge request failed $error');
      return false;
    }

    if (!_hasClearance(uri.host)) {
      Messages.error('[Anubis] clearance cookie not obtained after solving');
      return false;
    }
    return true;
  }
}

/// (nonce, hex hash) of the proof of work. Top-level so it can run in an isolate.
(int, String) _solvePow(String randomData, int difficulty) {
  final String prefix = '0' * (difficulty < 0 ? 0 : difficulty);
  for (int nonce = 0;; nonce++) {
    final String hash = sha256.convert(ascii.encode('$randomData$nonce')).toString();
    if (hash.startsWith(prefix)) return (nonce, hash);
  }
}

class _Challenge {
  const _Challenge(this.id, this.randomData, this.algorithm, this.difficulty, this.basePrefix);

  final String id;
  final String randomData;
  final String algorithm;
  final int difficulty;
  final String basePrefix;

  static String? _jsonScript(String body, String id) {
    final Match? match = RegExp(
      '<script[^>]*\\bid=["\']$id["\'][^>]*>([\\s\\S]*?)</script>',
      caseSensitive: false,
    ).firstMatch(body);
    return match?.group(1)?.trim();
  }

  static _Challenge? parse(String body) {
    final String? raw = _jsonScript(body, 'anubis_challenge');
    if (raw == null) return null;
    final Map<String, dynamic> data;
    try {
      data = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
    final Map<String, dynamic> challenge = (data['challenge'] as Map<String, dynamic>?) ?? {};
    final Map<String, dynamic> rules = (data['rules'] as Map<String, dynamic>?) ?? {};
    final String id = challenge['id'] as String? ?? '';
    final String randomData = challenge['randomData'] as String? ?? '';
    final num? difficulty = (rules['difficulty'] ?? challenge['difficulty']) as num?;
    if (id.isEmpty || randomData.isEmpty || difficulty == null) return null;

    String basePrefix = '';
    final String? rawPrefix = _jsonScript(body, 'anubis_base_prefix');
    if (rawPrefix != null) {
      try {
        final Object? parsed = jsonDecode(rawPrefix);
        if (parsed is String) basePrefix = parsed;
      } catch (_) {}
    }
    return _Challenge(
      id,
      randomData,
      rules['algorithm'] as String? ?? 'fast',
      difficulty.toInt(),
      basePrefix,
    );
  }
}
