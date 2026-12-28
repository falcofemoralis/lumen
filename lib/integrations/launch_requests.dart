import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Something the app was opened with from outside: a link, or a search from the TV's
/// search box.
class LaunchRequest {
  const LaunchRequest({this.link, this.search});

  final String? link;
  final String? search;
}

/// The request still to be acted on, null when there is none. The shell takes it: right
/// away when it is up, else (a cold start, the welcome screen) as soon as it is.
class LaunchRequests extends Notifier<LaunchRequest?> {
  static const MethodChannel _channel = MethodChannel('lumen/launch');

  @override
  LaunchRequest? build() => null;

  /// Starts listening, and picks up what started the app.
  Future<void> init() async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'open') _add(call.arguments as Map?);
    });
    _add(await _channel.invokeMapMethod<Object?, Object?>('initial'));
  }

  void _add(Map<Object?, Object?>? request) {
    if (request == null) return;
    state = LaunchRequest(link: request['link'] as String?, search: request['search'] as String?);
  }

  LaunchRequest? take() {
    final LaunchRequest? request = state;
    if (request != null) state = null;
    return request;
  }

  /// Whether the TV's search box gets results from the app.
  static Future<void> setTvSearch(bool enabled) => _channel.invokeMethod<void>('setTvSearch', enabled);
}

final NotifierProvider<LaunchRequests, LaunchRequest?> launchRequestsProvider =
    NotifierProvider<LaunchRequests, LaunchRequest?>(LaunchRequests.new);
