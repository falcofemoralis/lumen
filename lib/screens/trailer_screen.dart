import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../core/i18n.dart';
import '../theme.dart';
import '../widgets/login_form.dart' show InfoBlock;

/// A film's trailer (RN FilmTrailerScreen on TV): YouTube's embedded player, full
/// screen. OK pauses and resumes, Left/Right skip 10 seconds.
class TrailerScreen extends ConsumerStatefulWidget {
  const TrailerScreen({super.key, required this.film});

  final Film film;

  @override
  ConsumerState<TrailerScreen> createState() => _TrailerScreenState();
}

class _TrailerScreenState extends ConsumerState<TrailerScreen> {
  WebViewController? _controller;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    String? videoId;
    try {
      final String? url = await ref.read(apiProvider).getFilmTrailer(widget.film.id);
      videoId = url == null ? null : youTubeId(url);
    } catch (_) {
      // shown as "not found", like in the RN app
    }
    if (!mounted) return;
    if (videoId == null) {
      setState(() => _loading = false);
      return;
    }

    final WebViewController controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(AppColors.background)
      ..addJavaScriptChannel('LumenTrailer', onMessageReceived: (message) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          // removed, private, or not allowed outside YouTube
          if (message.message == 'error') _controller = null;
        });
      });
    final platform = controller.platform;
    if (platform is AndroidWebViewController) {
      await platform.setMediaPlaybackRequiresUserGesture(false);
    }
    // YouTube refuses an embed that has no page around it, so it gets the site's address.
    await controller.loadHtmlString(_page(videoId), baseUrl: ref.read(apiProvider).provider);
    if (mounted) setState(() => _controller = controller);
  }

  void _run(String script) {
    // Before the player is ready there is nothing to control.
    if (!_loading) _controller?.runJavaScript(script).catchError((Object _) {});
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final LogicalKeyboardKey key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.mediaRewind) {
      _run('skip(-10)');
    } else if (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.mediaFastForward) {
      _run('skip(10)');
    } else if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.gameButtonA ||
        key == LogicalKeyboardKey.mediaPlayPause) {
      if (event is KeyDownEvent) _run('toggle()');
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final WebViewController? controller = _controller;
    return Scaffold(
      body: Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        child: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Focus stays out of the page: its own controls cannot be used with a remote.
              if (controller != null) ExcludeFocus(child: WebViewWidget(controller: controller)),
              if (_loading)
                Center(child: CircularProgressIndicator(color: AppColors.text))
              else if (controller == null)
                Center(
                  child: InfoBlock(title: t('Tailer not found'), subtitle: t('Try again later')),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The video id in a YouTube link: `/embed/<id>`, `youtu.be/<id>` or `watch?v=<id>`.
String? youTubeId(String url) =>
    RegExp(r'(?:/embed/|youtu\.be/|[?&]v=)([\w-]{6,})').firstMatch(url)?.group(1);

String _page(String videoId) => '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>html, body, #player { margin: 0; width: 100%; height: 100%; background: #000; overflow: hidden; border: 0; }</style>
</head>
<body>
<div id="player"></div>
<script>
var player;
function onYouTubeIframeAPIReady() {
  player = new YT.Player('player', {
    width: '100%',
    height: '100%',
    videoId: '$videoId',
    playerVars: { autoplay: 1, controls: 1, playsinline: 1, rel: 0, origin: location.origin },
    events: {
      onReady: function () { player.playVideo(); LumenTrailer.postMessage('ready'); },
      onError: function () { LumenTrailer.postMessage('error'); }
    }
  });
}
function toggle() {
  if (player.getPlayerState() === YT.PlayerState.PLAYING) player.pauseVideo();
  else player.playVideo();
}
function skip(seconds) { player.seekTo(Math.max(0, player.getCurrentTime() + seconds), true); }
</script>
<script src="https://www.youtube.com/iframe_api" onerror="LumenTrailer.postMessage('error')"></script>
</body>
</html>
''';
