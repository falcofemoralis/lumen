import 'dart:async';

import '../core/messages.dart';
import '../core/storage.dart';
import 'cookies.dart';
import 'web_cookies.dart';

/// How a solve ended. `cancelled` is kept apart so backing out raises no error.
enum CloudflareOutcome { passed, failed, cancelled }

/// Works a challenge for an origin in a real browser engine (the solver overlay).
typedef CloudflareSolverFn = Future<CloudflareOutcome> Function(String origin, String? userAgent);

/// Cloudflare bot checks (port of the RN app's src/util/Cloudflare).
///
/// The check grades the browser that runs it, so the only way through is a WebView:
/// the solver overlay loads the origin, the clearance cookie it earns is lifted out of
/// the WebView store into the app's jar, and the request that hit the check is re-sent.
/// The cookie is bound to the user agent that earned it, which is remembered per host.
class Cloudflare {
  Cloudflare({required this.jar, required this.misc});

  final CookieJar jar;
  final StoreBox misc;

  static const String clearanceCookie = 'cf_clearance';
  static const String _clearanceUserAgentKey = 'cloudflareUserAgent';

  static const Duration autoSolveTimeout = Duration(seconds: 20);
  static const Duration solveTimeout = Duration(minutes: 3);
  static const Duration pollInterval = Duration(milliseconds: 500);

  static const List<String> _cookiePrefixes = [
    clearanceCookie,
    '__cf_bm',
    '__cflb',
    '__cfwaitingroom',
    'cf_chl_',
  ];

  /// Markers only the challenge interstitial carries (not block pages, which cannot be
  /// solved, nor ordinary pages that mention /cdn-cgi/).
  static const List<String> _challengeMarkers = [
    '/cdn-cgi/challenge-platform/',
    '_cf_chl_opt',
    'cf-browser-verification',
    'id="challenge-form"',
    'id="challenge-running"',
    'id="challenge-error-title"',
  ];

  static bool isCloudflareCookie(String name) => _cookiePrefixes.any(name.startsWith);

  static bool isChallenge(String body, int status, String? cfMitigated) {
    if (_challengeMarkers.any(body.contains)) return true;
    return const [403, 429, 503].contains(status) && cfMitigated?.toLowerCase() == 'challenge';
  }

  /// The app's user agent with its Chrome version corrected to the installed WebView's:
  /// a claimed version the engine does not match fails the check.
  static String? reconcileUserAgentVersion(String? appUserAgent, String webViewUserAgent) {
    if (appUserAgent == null) return null;
    final RegExp version = RegExp(r'Chrome/([\d.]+)', caseSensitive: false);
    final Match? installed = version.firstMatch(webViewUserAgent);
    if (installed == null || !version.hasMatch(appUserAgent)) return appUserAgent;
    return appUserAgent.replaceFirst(version, 'Chrome/${installed.group(1)}');
  }

  CloudflareSolverFn? _solver;
  final Map<String, Future<bool>> _inFlight = {};

  /// The overlay registers itself on mount; with none registered a solve fails fast.
  void registerSolver(CloudflareSolverFn? solver) => _solver = solver;

  /// A challenge is being worked (possibly waiting on the user).
  bool get isSolving => _inFlight.isNotEmpty;

  /// The user agent this host's clearance was issued to, if any.
  String? clearanceUserAgent(String hostname) {
    final Map<String, Object?>? stored = misc.loadMap(_clearanceUserAgentKey);
    return stored?[hostname] as String?;
  }

  void _setClearanceUserAgent(String hostname, String userAgent) {
    final Map<String, Object?> stored = misc.loadMap(_clearanceUserAgentKey) ?? {};
    misc.save(_clearanceUserAgentKey, {...stored, hostname: userAgent});
  }

  /// Forgets what is kept of passed checks outside the jar. The WebView's own cookies are of
  /// these checks only, and would be taken for a fresh clearance.
  Future<void> forget() async {
    misc.remove(_clearanceUserAgentKey);
    await WebCookies.clear();
  }

  /// Copies the WebView's Cloudflare cookies for [url] into the app's jar and answers
  /// whether a clearance cookie is there now. Only Cloudflare's own cookies cross over:
  /// the WebView is signed out and its site cookies would replace the user's session.
  Future<bool> harvest(String url) async {
    final String hostname = Uri.tryParse(url)?.host ?? '';
    if (hostname.isEmpty) return false;

    final Map<String, String> webCookies = parseCookieHeader(await WebCookies.getCookies(url));
    final CookieMap cookies = {...jar.get(hostname)};
    bool changed = false;
    webCookies.forEach((name, value) {
      if (!isCloudflareCookie(name) || value.isEmpty || cookies[name]?.value == value) return;
      cookies[name] = StoredCookie(name: name, value: value);
      changed = true;
    });
    if (changed) {
      jar.set(hostname, cookies);
      unawaited(WebCookies.flush());
    }
    return cookies[clearanceCookie]?.value.isNotEmpty ?? false;
  }

  /// Passes the check for [url]'s origin. Concurrent requests to the same host join
  /// one solve instead of each raising its own WebView.
  Future<bool> solve(String url, String? userAgent) {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return Future.value(false);
    return _inFlight[uri.host] ??=
        _doSolve(uri, userAgent).whenComplete(() {
          // Block body: the removed entry is this very future, and a future returned
          // from the callback would be awaited, so it would wait on itself forever.
          _inFlight.remove(uri.host);
        });
  }

  Future<bool> _doSolve(Uri uri, String? appUserAgent) async {
    final CloudflareSolverFn? solver = _solver;
    if (solver == null) {
      Messages.error('[Cloudflare] no solver available for the challenge');
      return false;
    }

    // The site root: clearance covers the whole origin, and the failing URL is often a
    // POST-only endpoint.
    final String origin = '${uri.scheme}://${uri.authority}';

    // Reaching a solve means the clearance we had was refused: forget it, or the check
    // below would pass on the very cookie that just failed.
    jar.set(uri.host, {...jar.get(uri.host)}..removeWhere((name, _) => isCloudflareCookie(name)));

    final String? userAgent =
        reconcileUserAgentVersion(appUserAgent, await WebCookies.defaultUserAgent());

    final CloudflareOutcome outcome = await solver(origin, userAgent);

    // The cookie decides, not the verdict: a solve that timed out may still have one.
    final bool cleared = await harvest(origin);
    if (cleared && userAgent != null) _setClearanceUserAgent(uri.host, userAgent);

    if (!cleared && outcome != CloudflareOutcome.cancelled) {
      Messages.error(
        outcome == CloudflareOutcome.passed
            ? '[Cloudflare] challenge passed but no clearance cookie was set'
            : '[Cloudflare] could not pass the challenge',
      );
    }
    return cleared;
  }
}
