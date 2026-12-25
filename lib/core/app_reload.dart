import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Rebuilds the app's screens from scratch: after the language changed (labels are
/// translated as they are built), after the provider changed (every listing came from
/// the old one), and when a TV comes back after hours away (RN useAwake's restart).
///
/// The shell is keyed by this counter, so bumping it remounts every page.
class AppReload extends Notifier<int> {
  @override
  int build() => 0;

  String? _handedOverPage;
  Object? _handedOverState;

  /// Remounts the app. [page] (a drawer label key, e.g. 'Settings') is where the new
  /// shell opens instead of the initial route; [state] is anything that page wants back
  /// (Settings keeps its open group).
  void reload({String? page, Object? state}) {
    _handedOverPage = page;
    _handedOverState = state;
    this.state++;
  }

  /// The page handed over by [reload], once.
  String? takePage() {
    final String? page = _handedOverPage;
    _handedOverPage = null;
    return page;
  }

  /// The page state handed over by [reload], once.
  Object? takeState() {
    final Object? state = _handedOverState;
    _handedOverState = null;
    return state;
  }
}

final NotifierProvider<AppReload, int> appReloadProvider =
    NotifierProvider<AppReload, int>(AppReload.new);
