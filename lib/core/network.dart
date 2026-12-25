import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/providers.dart';
import 'config.dart';
import 'session.dart';

/// What the system says about the connection (see NetworkChannel.kt).
class NetworkState {
  const NetworkState({required this.online, required this.vpn, this.confirmed = false});

  factory NetworkState.fromMap(Map<Object?, Object?> map) =>
      NetworkState(online: map['online'] == true, vpn: map['vpn'] == true);

  /// There is a network and Android has checked that it reaches the internet.
  final bool online;

  /// Only a VPN is known about the connection.
  final bool vpn;

  /// The site answered although the system said otherwise ([NetworkNotifier.retry]).
  /// Holds until the system reports a change.
  final bool confirmed;

  bool get usable => confirmed || (online && !vpn);
}

/// The connection's state, null until the first reading: neither online nor offline, so
/// a start shows the usual skeletons rather than a flash of the offline page.
class NetworkNotifier extends Notifier<NetworkState?> {
  static const MethodChannel _channel = MethodChannel('lumen/network');

  @override
  NetworkState? build() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') _update(NetworkState.fromMap(call.arguments as Map));
    });
    ref.onDispose(() => _channel.setMethodCallHandler(null));
    unawaited(_read());
    return null;
  }

  Future<void> _read() async {
    try {
      final Map<Object?, Object?>? map = await _channel.invokeMapMethod('get');
      if (map != null && ref.mounted) _update(NetworkState.fromMap(map));
    } on PlatformException catch (_) {
      // Stays unknown, which never blocks anything.
    }
  }

  void _update(NetworkState next) {
    final NetworkState? previous = state;
    if (previous != null && previous.online == next.online && previous.vpn == next.vpn) return;
    state = next;
    if (previous != null && !previous.usable && next.usable) _reconnected();
  }

  void _reconnected() => ref.read(reconnectProvider.notifier).bump();

  /// Asks the system again and, if it still sees no connection, the site itself: Android's
  /// own check fails on networks that block Google, and the user should not be locked
  /// out by it. True once there is a connection.
  Future<bool> retry() async {
    await _read();
    if (state?.usable ?? true) return true;
    final api = ref.read(apiProvider);
    try {
      await api.validateUrl(api.provider);
    } catch (_) {
      return state?.usable ?? true;
    }
    if (!ref.mounted) return true;
    final NetworkState current = state!;
    if (!current.usable) {
      state = NetworkState(online: current.online, vpn: current.vpn, confirmed: true);
      _reconnected();
    }
    return true;
  }
}

final NotifierProvider<NetworkNotifier, NetworkState?> networkProvider =
    NotifierProvider<NetworkNotifier, NetworkState?>(NetworkNotifier.new);

/// Whether pages are replaced by the offline block (RN NetworkContext.isOffline). Without
/// the strict check the system's word is not taken for it: requests are simply made, and
/// a page whose request failed says so itself.
final Provider<bool> offlineProvider = Provider<bool>((ref) {
  final bool strict = ref.watch(configProvider.select((c) => c.flag('strictConnectionCheck')));
  final NetworkState? network = ref.watch(networkProvider);
  return strict && network != null && !network.usable;
});

/// Whether there is a connection for sure.
final Provider<bool> isConnectedProvider =
    Provider<bool>((ref) => ref.watch(networkProvider)?.usable ?? false);

/// Bumped when the connection comes back, so whatever failed meanwhile loads again.
final NotifierProvider<Revision, int> reconnectProvider =
    NotifierProvider<Revision, int>(Revision.new);
