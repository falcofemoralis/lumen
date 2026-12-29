import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../api/rezka/rezka_api.dart';
import '../core/config.dart';
import '../core/providers.dart';
import '../core/storage.dart';
import '../net/site_images.dart';
import 'deep_links.dart';

final Provider<TvChannels> tvChannelsProvider = Provider<TvChannels>(TvChannels._);

/// Rows of the app on the Android TV home screen, one per home tab with that tab's first
/// page (RN Util/TvChannels). Published by TvChannelsChannel.kt.
class TvChannels {
  TvChannels._(this._ref);

  static const MethodChannel _channel = MethodChannel('lumen/tv_channels');

  /// Same misc key as the RN app.
  static const String _lastSyncKey = 'TV_CHANNELS_LAST_SYNC';
  static const int _refreshHours = 4;
  static const int _maxPrograms = 50;

  final Ref _ref;
  Future<void>? _running;

  StoreBox get _misc => _ref.read(storageProvider).misc;

  /// Android 8 on a TV; boxes with plain Android have no such home screen.
  bool get isSupported {
    final device = _ref.read(deviceProvider);
    return device.isTvHardware && device.sdkInt >= 26;
  }

  bool get isEnabled {
    final DeviceConfig config = _ref.read(configProvider);
    return isSupported && config.isTV && config.isConfigured && config.flag('tvChannelsEnabled');
  }

  bool get _isDue {
    final int last = int.tryParse(_misc.loadString(_lastSyncKey) ?? '') ?? 0;
    final int age = DateTime.now().millisecondsSinceEpoch - last;
    // Negative after the clock was set back.
    return age < 0 || age >= const Duration(hours: _refreshHours).inMilliseconds;
  }

  /// Refreshes the rows when it has been a while. A failure leaves the old ones up.
  Future<void> syncIfDue() async {
    if (!isEnabled || !_isDue) return;
    try {
      await sync();
    } catch (error) {
      debugPrint('TV channels were not refreshed: $error');
    }
  }

  Future<void> sync() => _running ??= _sync().whenComplete(() {
        _running = null;
      });

  Future<void> _sync() async {
    final RezkaApi api = _ref.read(apiProvider);
    final SiteImages images = _ref.read(siteImagesProvider);
    final List<Map<String, Object?>> channels = [];
    // One after another: it is not urgent, and the box may be busy with something that is.
    for (final MenuItem menu in api.homeMenu.where((m) => !m.isHidden)) {
      final FilmList list = await api.getHomeMenuFilms(menu, 1);
      final List<Map<String, Object?>> programs = programsOf(list.films, images);
      if (programs.isEmpty) continue;
      channels.add({
        'id': 'home:${menu.id}',
        'name': menu.title,
        'link': kHomeDeepLink,
        'programs': programs,
      });
    }
    // Switched off meanwhile.
    if (channels.isEmpty || !isEnabled) return;
    await _channel.invokeMethod<void>('sync', channels);
    _misc.saveString(_lastSyncKey, '${DateTime.now().millisecondsSinceEpoch}');
  }

  @visibleForTesting
  static List<Map<String, Object?>> programsOf(List<FilmCard> films, SiteImages images) {
    final Set<String> seen = {};
    return [
      for (final FilmCard film in films)
        if (film.link.isNotEmpty && seen.length < _maxPrograms && seen.add(_idOf(film)))
          {
            'id': _idOf(film),
            'title': film.title,
            'description': film.subtitle.isEmpty ? null : film.subtitle,
            'link': filmDeepLink(film.link),
            'poster': film.poster.isEmpty ? null : images.resolve(film.poster),
            'series': film.type == FilmType.series || film.type == FilmType.tvShow,
          },
    ];
  }

  static String _idOf(FilmCard film) => film.id.isNotEmpty ? film.id : film.link;

  /// Follows the setting: the job that refreshes the rows while the app is closed, and,
  /// when it was just [switchedOff], the rows themselves.
  Future<void> apply({bool switchedOff = false}) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('schedule', isEnabled ? _refreshHours : null);
      if (switchedOff) {
        await _channel.invokeMethod<void>('removeAll');
        _misc.remove(_lastSyncKey);
      }
    } on PlatformException catch (error) {
      debugPrint('TV channels: $error');
    }
  }

  /// Publishes the rows and has the launcher ask about each one it does not show yet.
  /// How many the user added.
  Future<int> addToHome() async {
    await sync();
    int added = 0;
    for (final Object? id in await _channel.invokeListMethod<Object?>('hidden') ?? const []) {
      if (await _channel.invokeMethod<bool>('requestBrowsable', id) ?? false) added++;
    }
    return added;
  }
}
