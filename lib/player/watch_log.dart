import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../core/config.dart';
import '../core/providers.dart';
import '../core/session.dart';
import '../core/storage.dart';
import '../net/http.dart';

/// Told to the site too late, a film would only push newer ones off the top of the history.
const Duration _maxAge = Duration(days: 60);

/// Times the site may refuse one before it is given up on.
const int _maxRefusals = 5;

/// Tells the site what the account watches (its history, and the episode to go on with).
///
/// It is written down first and sent when it can be: a downloaded film is often watched
/// without a connection. Whatever is still waiting goes out when the connection is back, or
/// the app is opened again. Only the last episode of a film matters, as the site keeps one.
class WatchLog {
  WatchLog(this._ref);

  final Ref _ref;
  Future<void>? _sending;

  StoreBox get _box => _ref.read(storageProvider).misc;

  /// The local mode keeps a history of its own.
  bool get _isActive =>
      _ref.read(apiProvider).isSignedIn && !_ref.read(configProvider).isLocalLibrary;

  /// Oldest first.
  List<Map<String, Object?>> get _pending => [
        if (_box.load(kPendingWatchesKey) case final List<Object?> stored)
          for (final Object? item in stored)
            if (item is Map && item['filmId'] is String && item['voiceId'] is String)
              item.cast<String, Object?>(),
      ];

  set _pending(List<Map<String, Object?>> items) =>
      items.isEmpty ? _box.remove(kPendingWatchesKey) : _box.save(kPendingWatchesKey, items);

  /// The site does not know yet what of the film was watched last.
  bool isPending(String filmId) => _pending.any((w) => w['filmId'] == filmId);

  /// [film] is being watched in [voice], and its last episode.
  void report(Film film, FilmVoice voice) {
    // A file found on the disk may not say which voice it is.
    if (!_isActive || voice.id.isEmpty) return;
    _pending = [
      ..._pending.where((w) => w['filmId'] != film.id),
      {
        'filmId': film.id,
        'voiceId': voice.id,
        'seasonId': ?voice.lastSeasonId,
        'episodeId': ?voice.lastEpisodeId,
        'at': DateTime.now().millisecondsSinceEpoch,
      },
    ];
    unawaited(flush());
  }

  /// Sends what is waiting, in the order it was watched. Never throws.
  Future<void> flush() => _sending ??= _flush().whenComplete(() => _sending = null);

  Future<void> _flush() async {
    bool sent = false;
    final Set<Object?> refused = {};
    // One added meanwhile is sent as well.
    while (_isActive) {
      final Map<String, Object?>? next =
          _pending.where((w) => !refused.contains(w['filmId'])).firstOrNull;
      if (next == null) break;
      final int at = (next['at'] as num?)?.toInt() ?? 0;
      final Duration age = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(at));
      if (age < _maxAge) {
        try {
          await _ref.read(apiProvider).saveWatch(
                filmId: next['filmId']! as String,
                voiceId: next['voiceId']! as String,
                seasonId: next['seasonId'] as String?,
                episodeId: next['episodeId'] as String?,
              );
          sent = true;
        } on HttpException catch (error) {
          debugPrint('Not told to the site yet: $error');
          if (error is NetworkException) break;
          // The others may do better.
          refused.add(next['filmId']);
          final int refusals = ((next['refusals'] as num?)?.toInt() ?? 0) + 1;
          if (refusals < _maxRefusals) {
            _replace(next, {...next, 'refusals': refusals});
            continue;
          }
        } catch (error) {
          debugPrint('Not told to the site: $error');
          break;
        }
      }
      _replace(next, null);
    }
    if (sent) _ref.read(recentRevisionProvider.notifier).bump();
  }

  /// Unless another episode of the film was started meanwhile.
  void _replace(Map<String, Object?> watch, Map<String, Object?>? replacement) => _pending = [
        for (final w in _pending) if (mapEquals(w, watch)) ?replacement else w,
      ];
}

final Provider<WatchLog> watchLogProvider = Provider<WatchLog>(WatchLog.new);
