import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/config.dart';
import '../core/messages.dart';
import '../core/network.dart';
import '../player/time_share.dart';
import '../player/watch_log.dart';
import '../widgets/update_dialog.dart';
import 'app_update.dart';
import 'launch_requests.dart';
import 'tv_channels.dart';

/// Keeps what the app shows outside itself (home screen channels, TV search) in step with
/// the settings, looks for updates (RN Root's useTvChannels, useTvSearch, checkVersion), and
/// sends off what was watched without a connection.
class Integrations {
  Integrations(this._ref) {
    _ref.listenManual(
      configProvider.select((c) => c.isTV && c.isConfigured && c.flag('tvSearchEnabled')),
      (_, enabled) => unawaited(LaunchRequests.setTvSearch(enabled)),
      fireImmediately: true,
    );
    _ref.listenManual(
      configProvider.select((c) => c.isTV && c.isConfigured && c.flag('tvChannelsEnabled')),
      (previous, enabled) => unawaited(_applyChannels(switchedOff: (previous ?? false) && !enabled)),
      fireImmediately: true,
    );
    // After the setup too: there is nothing to update to while the user is still in it.
    _ref.listenManual(configProvider.select((c) => c.isConfigured), (_, configured) {
      if (!configured) return;
      _timer?.cancel();
      _timer = Timer(_startupDelay, _afterStartup);
    }, fireImmediately: true);
    _ref.listenManual(reconnectProvider, (_, _) => _sendWatched());
    unawaited(_ref.read(appUpdaterProvider).cleanUp());
  }

  /// The first page has the connection and the processor to itself.
  static const Duration _startupDelay = Duration(seconds: 5);
  static const Duration _busyRetry = Duration(minutes: 1);

  final WidgetRef _ref;
  Timer? _timer;
  bool _started = false;

  TvChannels get _channels => _ref.read(tvChannelsProvider);

  Future<void> _applyChannels({required bool switchedOff}) async {
    await _channels.apply(switchedOff: switchedOff);
    // Before that the first sync waits for [_afterStartup].
    if (_started) await _channels.syncIfDue();
  }

  void _afterStartup() {
    _started = true;
    _sendWatched();
    unawaited(_channels.syncIfDue());
    unawaited(_checkForUpdate());
  }

  /// The app is on screen again: on a TV box it may have been away for days.
  void onShow() {
    if (!_started) return;
    _sendWatched();
    unawaited(_channels.syncIfDue());
  }

  /// What was watched without a connection.
  void _sendWatched() {
    unawaited(_ref.read(watchLogProvider).flush());
    unawaited(_ref.read(timeShareProvider).flush());
  }

  Future<void> _checkForUpdate() async {
    if (!_ref.read(configProvider).flag('checkForUpdates') || _ref.read(offlineProvider)) return;
    try {
      final found = await _ref.read(appUpdaterProvider).check();
      if (found != null) _offer(found.update, found.current);
    } catch (error) {
      debugPrint('No update check: $error');
    }
  }

  /// Not over a film that is playing or another dialog.
  void _offer(AppUpdate update, String current) {
    final NavigatorState? navigator = Messages.navigatorKey.currentState;
    if (navigator == null || navigator.canPop()) {
      _timer = Timer(_busyRetry, () => _offer(update, current));
      return;
    }
    unawaited(showUpdateDialog(navigator.context, update, current: current));
  }

  void dispose() => _timer?.cancel();
}
