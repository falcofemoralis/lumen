import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/i18n.dart';
import '../core/links.dart';
import '../core/messages.dart';
import '../integrations/deep_links.dart';
import '../integrations/launch_requests.dart';
import '../screens/film_screen.dart';
import 'routes.dart';

/// How long a second Back press still exits the app (RN BACK_HANDLER_DELAY).
const Duration _exitWindow = Duration(seconds: 2);

/// What the TV and the phone shell do alike: opening what the app was launched with, and
/// leaving the app on a second Back.
mixin ShellActions<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  /// When Back last asked to be pressed again to exit.
  DateTime? _exitRequestedAt;

  /// The navigation stack of the page on screen.
  NavigatorState? get currentNavigator;

  /// Shows the search page with [query] in it.
  void openSearch(String query);

  /// A film from a link was pushed on the current page.
  void onLinkOpened() {}

  /// To be called from initState.
  void listenToLaunchRequests() {
    // What the app was opened with, once the pages are there to open it on.
    ref.listenManual(launchRequestsProvider, (_, request) {
      if (request == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final LaunchRequest? request = ref.read(launchRequestsProvider.notifier).take();
        if (request != null) _open(request);
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }, fireImmediately: true);
  }

  void _open(LaunchRequest request) {
    if (request.search case final String query) {
      closeOverlays();
      openSearch(query);
      return;
    }
    switch (parseDeepLink(request.link ?? '')) {
      case final FilmDeepLink film:
        closeOverlays();
        currentNavigator?.push(tvRoute<void>(FilmScreen(card: film.card), safeArea: false));
        onLinkOpened();
      case BrowserDeepLink(:final String url):
        openLinkInBrowser(url);
      case null:
    }
  }

  /// The player and dialogs lie over the whole shell, and would over what is opened now.
  void closeOverlays() => Navigator.of(context).popUntil((route) => route.isFirst);

  void exitOnSecondPress() {
    final DateTime now = DateTime.now();
    final DateTime? requested = _exitRequestedAt;
    if (requested != null && now.difference(requested) < _exitWindow) {
      SystemNavigator.pop();
      return;
    }
    _exitRequestedAt = now;
    Messages.show(t('Press back again to exit'), duration: _exitWindow);
  }
}

/// A page's own navigation stack. `Navigator.of(context)` inside the page finds this one,
/// so `push` keeps new screens inside the shell.
class PageNavigator extends StatelessWidget {
  const PageNavigator({super.key, required this.navigatorKey, required this.root});

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget root;

  @override
  Widget build(BuildContext context) {
    return Navigator(
      key: navigatorKey,
      onGenerateRoute: (settings) => PageRouteBuilder<void>(
        settings: settings,
        transitionDuration: Duration.zero,
        pageBuilder: (context, animation, secondaryAnimation) => root,
      ),
    );
  }
}
