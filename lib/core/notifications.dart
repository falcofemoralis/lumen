import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../api/rezka/rezka_api.dart';
import 'config.dart';
import 'local_library.dart';
import 'network.dart';
import 'providers.dart';
import 'session.dart';
import 'storage.dart';

/// How long the account's user data (tracked series updates) is reused (RN
/// USER_DATA_STORAGE_CACHE_TTL).
const Duration _userDataTtl = Duration(hours: 1);

/// Startup is left alone first: the badge can appear a moment after the drawer does.
const Duration _startupDelay = Duration(seconds: 3);

/// The tracked series updates of the account (RN ServiceContext fetchUserData /
/// getNotifications / resetNotifications). Its state is the drawer badge: how many of
/// them are new since the Notifications page was last opened.
///
/// In the local mode they are the site's updates of all series, reduced to the films in
/// the library on this device; that works signed out as well.
///
/// Storage is the RN app's: the user data is cached in `misc` under
/// USER_DATA_STORAGE_CACHE as `{data, ttl}`, and the items already seen under
/// NOTIFICATIONS_STORAGE.
class NotificationsNotifier extends Notifier<int> {
  StoreBox get _misc => ref.read(storageProvider).misc;

  @override
  int build() {
    ref.listen<bool>(sessionProvider, (previous, signedIn) {
      if (signedIn || _isLocal) {
        unawaited(_refreshQuietly());
      } else {
        state = 0;
      }
    });
    ref.listen<bool>(configProvider.select((c) => c.isLocalLibrary), (_, _) {
      state = 0;
      if (_isEnabled) unawaited(_refreshQuietly());
    });
    ref.listen(reconnectProvider, (_, _) {
      if (_isEnabled) unawaited(_refreshQuietly());
    });
    if (_isEnabled) {
      Timer(_startupDelay, () {
        if (ref.mounted) unawaited(_refreshQuietly());
      });
    }
    return 0;
  }

  bool get _isLocal => ref.read(configProvider).isLocalLibrary;
  bool get _isEnabled => _isLocal || ref.read(sessionProvider);

  /// The ones that matter in the current mode.
  List<NotificationGroup> _relevant(UserData userData) => withoutHiddenUpdates(
        _isLocal
            ? filterLocalUpdates(
                userData.updates,
                ref.read(localBookmarksProvider),
                ref.read(localHistoryProvider),
              )
            : userData.notifications,
        _hidden,
      );

  /// The updates taken off the list, by their [updateKeyOf].
  Set<String> get _hidden => switch (_misc.load(kHiddenUpdatesKey)) {
        final List<Object?> keys => {...keys.whereType<String>()},
        _ => const {},
      };

  set _hidden(Set<String> keys) =>
      keys.isEmpty ? _misc.remove(kHiddenUpdatesKey) : _misc.save(kHiddenUpdatesKey, [...keys]);

  /// Takes updates off the list. A later episode of the same series is listed again.
  void hide(Iterable<NotificationItem> items) =>
      _hidden = {..._hidden, for (final item in items) updateKeyOf(item)};

  void unhide(Iterable<NotificationItem> items) =>
      _hidden = {..._hidden}..removeAll([for (final item in items) updateKeyOf(item)]);

  /// The film is done with: it stays in the history as watched, and nothing new is told of it.
  /// Whether that was possible: the account can only do so for what is in its history.
  Future<bool> markWatched(FilmCard film) async {
    if (_isLocal) {
      ref.read(localHistoryProvider.notifier).markWatched(film);
      return true;
    }
    final RezkaApi api = ref.read(apiProvider);
    final RecentItem? entry = await api.findRecent(film.link);
    if (entry == null) return false;
    // The site only knows how to switch it.
    if (!entry.isWatched) {
      await api.hideRecent(entry.id);
      ref.read(recentRevisionProvider.notifier).bump();
    }
    return true;
  }

  /// Removes the film from the history; whether it was there.
  Future<bool> removeFromHistory(FilmCard film) async {
    if (_isLocal) {
      if (!ref.read(localHistoryProvider).any((i) => i.id == film.id)) return false;
      ref.read(localHistoryProvider.notifier).remove(film.id);
      return true;
    }
    final RezkaApi api = ref.read(apiProvider);
    final RecentItem? entry = await api.findRecent(film.link);
    if (entry == null) return false;
    await api.removeRecent(entry.id);
    ref.read(recentRevisionProvider.notifier).bump();
    return true;
  }

  /// The badge only: a failure is not worth a message nobody asked for.
  Future<void> _refreshQuietly() async {
    try {
      await _userData();
    } catch (_) {}
  }

  Future<UserData> _userData() async {
    final Map<String, Object?>? cached = _misc.loadMap(kUserDataCacheKey);
    final Object? ttl = cached?['ttl'];
    final Object? data = cached?['data'];
    if (ttl is num && DateTime.now().millisecondsSinceEpoch < ttl &&
        data is Map &&
        // Cached by an older version, without what the local mode needs.
        (!_isLocal || data['updates'] is List)) {
      final UserData userData = UserData.fromJson(data.cast<String, Object?>());
      _updateBadge(_relevant(userData));
      return userData;
    }
    final bool signedIn = ref.read(sessionProvider);
    final UserData userData = await ref.read(apiProvider).getUserData();
    // Not from a page requested before a login or a logout.
    if (signedIn) ref.read(sessionProvider.notifier).updatePremium(userData.premiumDays);
    _misc.save(kUserDataCacheKey, {
      'data': userData.toJson(),
      'ttl': DateTime.now().add(_userDataTtl).millisecondsSinceEpoch,
    });
    // Those the site does not list any more.
    if (_hidden case final Set<String> hidden when hidden.isNotEmpty) {
      final Set<String> listed = {
        for (final item in _items(userData.notifications).followedBy(_items(userData.updates)))
          updateKeyOf(item),
      };
      _hidden = hidden.intersection(listed);
    }
    _updateBadge(_relevant(userData));
    return userData;
  }

  static Iterable<NotificationItem> _items(List<NotificationGroup> groups) =>
      groups.expand((g) => g.items);

  Set<String> get _seenLinks {
    final Object? stored = _misc.load(kNotificationsKey);
    return {
      if (stored is List)
        for (final Object? item in stored)
          if (item is Map && item['link'] is String) item['link'] as String,
    };
  }

  void _updateBadge(List<NotificationGroup> notifications) {
    final Set<String> seen = _seenLinks;
    state = _items(notifications).where((item) => !seen.contains(item.link)).length;
  }

  void _markSeen(List<NotificationGroup> notifications) {
    _misc.save(kNotificationsKey, [for (final i in _items(notifications)) i.toJson()]);
    state = 0;
  }

  /// The notifications with their film cards, for the Notifications page; opening it
  /// counts as having seen them. Throws on failure.
  Future<List<NotificationGroup>> load() async {
    final List<NotificationGroup> notifications = _relevant(await _userData());
    if (notifications.isEmpty) return const [];
    _markSeen(notifications);
    return ref.read(apiProvider).getFilmsFromNotifications(notifications);
  }
}

final NotifierProvider<NotificationsNotifier, int> notificationsProvider =
    NotifierProvider<NotificationsNotifier, int>(NotificationsNotifier.new);
