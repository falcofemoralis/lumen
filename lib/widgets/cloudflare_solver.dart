import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../core/i18n.dart';
import '../core/messages.dart';
import '../net/cloudflare.dart';
import '../theme.dart';

/// Hooks [cloudflare] up to the UI: every solve becomes a [CloudflareSolverScreen] pushed
/// on the root navigator (port of the RN CloudflareSolver container).
///
/// A route rather than an overlay, so Back reaches it first and the screen underneath
/// gives up focus while the check is up.
void registerCloudflareSolver(Cloudflare cloudflare) {
  cloudflare.registerSolver((origin, userAgent) async {
    final NavigatorState? navigator = Messages.navigatorKey.currentState;
    if (navigator == null) return CloudflareOutcome.failed;
    final CloudflareOutcome? outcome = await navigator.push<CloudflareOutcome>(
      PageRouteBuilder<CloudflareOutcome>(
        pageBuilder: (context, animation, secondaryAnimation) => CloudflareSolverScreen(
          cloudflare: cloudflare,
          origin: origin,
          userAgent: userAgent,
        ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
    return outcome ?? CloudflareOutcome.cancelled;
  });
}

/// Reports whether the page on screen is still a bot check (same markers as
/// [Cloudflare.isChallenge], read from the live DOM). The interval is parked on a window
/// flag so a navigation starts exactly one probe for the new document.
const String _probeScript = '''
(function () {
  var report = function () {
    try {
      LumenProbe.postMessage(JSON.stringify({
        challenge: !!(
          window._cf_chl_opt ||
          document.getElementById('challenge-form') ||
          document.getElementById('challenge-running') ||
          document.getElementById('challenge-error-title') ||
          document.querySelector('script[src*="/cdn-cgi/challenge-platform/"]')
        ),
      }));
    } catch (e) {}
  };
  report();
  if (!window.__lumenCfProbe) {
    window.__lumenCfProbe = setInterval(report, 1000);
  }
})();
''';

/// Works one Cloudflare challenge in a WebView the user can see and reach.
///
/// On screen rather than hidden: past the plain "checking your browser" case Cloudflare
/// escalates to a checkbox that wants a real click. It settles the moment the clearance
/// cookie appears (Cloudflare sets it before it redirects), on the page reporting it is
/// no longer a challenge, on the time limit, or on Back.
class CloudflareSolverScreen extends StatefulWidget {
  const CloudflareSolverScreen({
    super.key,
    required this.cloudflare,
    required this.origin,
    this.userAgent,
  });

  final Cloudflare cloudflare;
  final String origin;
  final String? userAgent;

  @override
  State<CloudflareSolverScreen> createState() => _CloudflareSolverScreenState();
}

class _CloudflareSolverScreenState extends State<CloudflareSolverScreen> {
  late final WebViewController _controller;
  Timer? _poll;
  Timer? _prompt;
  Timer? _timeout;
  bool _needsUser = false;
  bool _settled = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(AppColors.background)
      ..addJavaScriptChannel('LumenProbe', onMessageReceived: _onProbe)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) => _controller.runJavaScript(_probeScript).catchError((_) {}),
        ),
      );
    final platform = _controller.platform;
    if (platform is AndroidWebViewController) {
      // The Turnstile widget lives in a challenges.cloudflare.com frame.
      final cookies = WebViewCookieManager().platform;
      if (cookies is AndroidWebViewCookieManager) {
        unawaited(cookies.setAcceptThirdPartyCookies(platform, true));
      }
    }
    // Clearance is bound to the user agent that earned it.
    if (widget.userAgent != null) unawaited(_controller.setUserAgent(widget.userAgent));
    unawaited(_controller.loadRequest(Uri.parse(widget.origin)));

    _poll = Timer.periodic(Cloudflare.pollInterval, (_) => _checkCleared());
    // Not a failure: the point where it stops looking like it will finish by itself.
    _prompt = Timer(Cloudflare.autoSolveTimeout, () {
      if (mounted) setState(() => _needsUser = true);
    });
    _timeout = Timer(Cloudflare.solveTimeout, () => _settle(CloudflareOutcome.failed));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _prompt?.cancel();
    _timeout?.cancel();
    super.dispose();
  }

  Future<void> _checkCleared() async {
    if (_settled) return;
    if (await widget.cloudflare.harvest(widget.origin)) _settle(CloudflareOutcome.passed);
  }

  /// Only ever settles in the affirmative: a probe that misreads a challenge page would
  /// otherwise fail the solve, where leaving it to the poll costs only time.
  void _onProbe(JavaScriptMessage message) {
    try {
      final Object? data = jsonDecode(message.message);
      if (data is Map && data['challenge'] == false) unawaited(_checkCleared());
    } on FormatException {
      // Not ours.
    }
  }

  void _settle(CloudflareOutcome outcome) {
    if (_settled || !mounted) return;
    _settled = true;
    Navigator.of(context).pop(outcome);
  }

  @override
  Widget build(BuildContext context) {
    TextStyle secondary = TextStyle(fontSize: 14, color: AppColors.textSecondary);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _settle(CloudflareOutcome.cancelled);
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      t('Verifying that you are not a robot'),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                    Text(widget.origin, style: secondary),
                    Text(
                      _needsUser
                          ? t('Complete the check to continue, or press Back to cancel')
                          : t('This can take a few seconds'),
                      style: secondary,
                    ),
                  ],
                ),
              ),
              Expanded(
                // Hybrid composition puts the real WebView in the Android view tree, so the
                // native focus engine can drive the page's controls with the D-pad.
                child: Focus(
                  autofocus: true,
                  child: _webView(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _webView() {
    final platform = _controller.platform;
    if (platform is! AndroidWebViewController) return WebViewWidget(controller: _controller);
    return WebViewWidget.fromPlatformCreationParams(
      params: AndroidWebViewWidgetCreationParams(
        controller: platform,
        displayWithHybridComposition: true,
      ),
    );
  }
}
