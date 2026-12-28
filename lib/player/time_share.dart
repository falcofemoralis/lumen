import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../core/config.dart';
import '../core/providers.dart';
import '../core/session.dart';
import '../core/storage.dart';
import 'player_storage.dart';

/// "Time share": the positions of the signed-in account's films, shared between its
/// devices through a Firestore collection. Off by default, and its switch is hidden (see
/// the settings' About group).
///
/// The documents are the RN app's (`timestamps/playerTime-<filmId>-<userId>`, with the
/// saved time as a JSON string), so the two apps share positions with each other. They are
/// read and written over Firestore's REST API: two requests do not need the Firebase SDK.
class TimeShare {
  TimeShare(this._ref, {this.baseUrl = _baseUrl, this.testUser = _testUser});

  final Ref _ref;
  final String baseUrl;
  final String testUser;

  /// Build-time override for testing against a local stand-in.
  static const String _baseUrl = String.fromEnvironment(
    'TIME_SHARE_URL',
    defaultValue: 'https://firestore.googleapis.com/v1',
  );

  /// With it, the user id to act as without being signed in.
  static const String _testUser = String.fromEnvironment('TIME_SHARE_USER');

  /// The project of google-services.json.
  String get _collection =>
      '$baseUrl/projects/lumen-91801/databases/(default)/documents/timestamps';

  // Not the app's client: that one sends the site's cookies.
  final Dio _dio = Dio(BaseOptions(
    responseType: ResponseType.plain,
    validateStatus: (_) => true,
    connectTimeout: const Duration(seconds: 10),
    sendTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 10),
  ));

  Future<void> _pushes = Future.value();

  /// A position that waited longer than this for a connection may no longer be the last one.
  static const Duration _late = Duration(minutes: 1);

  bool get isActive {
    final DeviceConfig config = _ref.read(configProvider);
    return config.flag('isFirestore') &&
        !config.isLocalLibrary &&
        (testUser.isNotEmpty || _ref.read(apiProvider).isSignedIn);
  }

  PlayerStorage get _storage => _ref.read(playerStorageProvider);

  Future<String> _url(String filmId) async {
    final String userId =
        testUser.isNotEmpty ? testUser : (await _ref.read(apiProvider).getProfile()).id;
    if (userId.isEmpty) throw StateError('No user id');
    return '$_collection/playerTime-$filmId-$userId';
  }

  /// The shared saved time, null when there is none. Throws when it could not be read:
  /// taking that for "none" would overwrite what the other devices saved.
  Future<({Map<String, Object?>? saved, DateTime? updatedAt})> _load(String url) async {
    final Response<String> response = await _dio.get<String>(url);
    if (response.statusCode == 404) return (saved: null, updatedAt: null);
    if (response.statusCode != 200) throw StateError('Reading failed: ${response.statusCode}');
    final Object? document = jsonDecode(response.data ?? '');
    final Object? fields = document is Map ? document['fields'] : null;
    String? text(String name) {
      final Object? field = fields is Map ? fields[name] : null;
      final Object? value = field is Map ? field['stringValue'] : null;
      return value is String ? value : null;
    }

    return (
      saved: switch (text('savedTime')) { final String saved => _decode(saved), null => null },
      updatedAt: parseDate(text('updatedAt') ?? ''),
    );
  }

  static Map<String, Object?>? _decode(String text) {
    try {
      final Object? value = jsonDecode(text);
      return value is Map<String, dynamic> ? value : null;
    } on FormatException {
      return null;
    }
  }

  /// Takes over what other devices saved for the film. Whether it did; never throws.
  Future<bool> pull(String filmId) async {
    if (!isActive) return false;
    // What is shared is taken for newer than what is here.
    if (_isPending(filmId)) await flush();
    if (_isPending(filmId)) return false;
    try {
      final Map<String, Object?>? shared = (await _load(await _url(filmId))).saved;
      if (shared == null) return false;
      _storage.mergeShared(filmId, shared);
      return true;
    } catch (error) {
      debugPrint('Time share: $error');
      return false;
    }
  }

  StoreBox get _box => _ref.read(storageProvider).misc;

  /// The positions that are not shared yet, one per episode.
  Map<String, Object?> get _pending => _box.loadMap(kPendingPositionsKey) ?? const {};

  set _pending(Map<String, Object?> positions) => positions.isEmpty
      ? _box.remove(kPendingPositionsKey)
      : _box.save(kPendingPositionsKey, positions);

  bool _isPending(String filmId) =>
      _pending.values.any((p) => p is Map && p['filmId'] == filmId);

  /// Shares a position: right away, or with the next [flush] when there is no connection.
  void push(String filmId, FilmVoice voice, double time, double progress) {
    if (!isActive || voice.id.isEmpty) return;
    final String key = '$filmId|${voice.id}|${PlayerStorage.timestampKey(voice)}';
    // The last one watched stays the last one.
    _pending = {
      for (final p in _pending.entries)
        if (p.key != key) p.key: p.value,
      key: {
        'filmId': filmId,
        'voiceId': voice.id,
        'seasonId': ?voice.lastSeasonId,
        'episodeId': ?voice.lastEpisodeId,
        'time': time,
        'progress': progress,
        'at': DateTime.now().millisecondsSinceEpoch,
      },
    };
    unawaited(flush());
  }

  /// Shares that the film starts over: its positions are gone, those still waiting too.
  void reset(String filmId, DateTime at) {
    if (!isActive) return;
    _pending = {
      for (final p in _pending.entries)
        if (p.value case final Map<Object?, Object?> position when position['filmId'] != filmId)
          p.key: position,
      '$filmId|reset': {'filmId': filmId, 'reset': true, 'at': at.millisecondsSinceEpoch},
    };
    unawaited(flush());
  }

  /// Shares what is waiting, one after the other, as each adds to the stored document. Never
  /// throws.
  Future<void> flush() => _pushes = _pushes.then((_) async {
        bool retried = false;
        while (isActive) {
          final MapEntry<String, Object?>? next = _pending.entries.firstOrNull;
          if (next == null) return;
          try {
            if (next.value case final Map<Object?, Object?> position) {
              await _push(position.cast<String, Object?>());
            }
          } catch (error) {
            debugPrint('Time share: $error');
            if (retried) return;
            // The last position of a film has no next one to make up for it.
            retried = true;
            await Future<void>.delayed(const Duration(seconds: 3));
            continue;
          }
          final Map<String, Object?> left = {..._pending};
          final Object? now = left[next.key];
          final Object? sent = next.value;
          // A newer position may have been written down meanwhile.
          if (now is! Map || sent is! Map || mapEquals(now, sent)) left.remove(next.key);
          _pending = left;
        }
      });

  Future<void> _push(Map<String, Object?> position) async {
    final String filmId = position['filmId']! as String;
    final String url = await _url(filmId);
    final DateTime at = DateTime.fromMillisecondsSinceEpoch((position['at']! as num).toInt());
    final shared = await _load(url);
    if (DateTime.now().difference(at) > _late &&
        isOutdated(at, saved: shared.saved, updatedAt: shared.updatedAt, deviceId: _storage.deviceId)) {
      return;
    }
    if (position['reset'] == true) {
      // Nothing to reset when nothing was shared.
      if (shared.saved != null) await _save(url, PlayerStorage.emptied(filmId, at), at);
      return;
    }

    final Map<String, Object?> saved = PlayerStorage.withPosition(
      shared.saved,
      filmId: filmId,
      voice: _voiceOf(position),
      time: (position['time']! as num).toDouble(),
      progress: (position['progress']! as num).toDouble(),
      deviceId: _storage.deviceId,
    );
    await _save(url, saved, at);
  }

  Future<void> _save(String url, Map<String, Object?> saved, DateTime at) async {
    final Response<String> response = await _dio.patch<String>(
      url,
      options: Options(contentType: Headers.jsonContentType),
      data: jsonEncode({
        'fields': {
          'savedTime': {'stringValue': jsonEncode(saved)},
          'updatedAt': {'stringValue': formatDate(at)},
        },
      }),
    );
    if (response.statusCode != 200) throw StateError('Saving failed: ${response.statusCode}');
  }

  static FilmVoice _voiceOf(Map<String, Object?> position) => FilmVoice(
        id: position['voiceId']! as String,
        identifier: position['voiceId']! as String,
        title: '',
        isCamrip: '',
        isDirector: '',
        isAds: '',
        isPremium: false,
        isActive: false,
        lastSeasonId: position['seasonId'] as String?,
        lastEpisodeId: position['episodeId'] as String?,
      );

  /// Whether another device went on with the film after [at], which then is not to be shared
  /// any more: it would take the film back there.
  @visibleForTesting
  static bool isOutdated(
    DateTime at, {
    required Map<String, Object?>? saved,
    required DateTime? updatedAt,
    required String deviceId,
  }) {
    if (saved == null || updatedAt == null || !updatedAt.isAfter(at)) return false;
    final String? last = PlayerStorage.lastDeviceOf(saved);
    return last != null && last != deviceId;
  }

  /// RN getFormattedDate.
  @visibleForTesting
  static String formatDate(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} '
        '${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
  }

  @visibleForTesting
  static DateTime? parseDate(String text) {
    final Match? m = RegExp(r'^(\d+)/(\d+)/(\d+) (\d+):(\d+):(\d+)$').firstMatch(text);
    if (m == null) return null;
    final [int day, int month, int year, int hour, int minute, int second] =
        [for (int i = 1; i <= 6; i++) int.parse(m[i]!)];
    return DateTime(year, month, day, hour, minute, second);
  }
}

final Provider<TimeShare> timeShareProvider = Provider<TimeShare>((ref) => TimeShare(ref));
