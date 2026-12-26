import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../core/providers.dart';
import '../core/storage.dart';

/// Percent watched past which a saved position counts as finished and playback starts
/// over instead of resuming at the end.
const double kWatchedProgress = 98;

final Provider<PlayerStorage> playerStorageProvider =
    Provider<PlayerStorage>((ref) => PlayerStorage(ref.read(storageProvider)));

/// Where playback got to, per film, voice and episode - stored exactly like the RN app's
/// Util/Player (`playerTime-<filmId>` in the `player` storage), so positions carry over
/// in both directions:
///
/// ```json
/// {"filmId": "1", "lastVoiceId": "56",
///  "voices": {"56": {"lastSeasonId": "1", "lastEpisodeId": "2",
///                    "timestamps": {"1-2": {"time": 61.5, "progress": 4.2, "deviceId": "..."}}}}}
/// ```
///
/// Times are seconds, progress is a percentage. A film without seasons uses the key `0`.
class PlayerStorage {
  PlayerStorage(this._storage);

  final AppStorage _storage;

  static const String _savedTimeKey = 'playerTime';
  static const String _qualityKey = 'playerQuality';
  static const String _deviceIdKey = 'deviceId';
  static const String _resetAtKey = 'resetAt';

  StoreBox get _box => _storage.player;

  String? _deviceId;

  /// The RN app's getDeviceId: a timestamp made once and kept in `misc`.
  String get deviceId {
    final cached = _deviceId;
    if (cached != null) return cached;
    String? id = _storage.misc.loadString(_deviceIdKey);
    if (id == null || id.isEmpty) {
      id = DateTime.now().millisecondsSinceEpoch.toString();
      _storage.misc.saveString(_deviceIdKey, id);
    }
    return _deviceId = id;
  }

  /// The quality picked last, `720p` by default like in the RN app.
  String get quality {
    final String? stored = _box.loadString(_qualityKey);
    return stored == null || stored.isEmpty ? '720p' : stored;
  }

  set quality(String value) => _box.saveString(_qualityKey, value);

  static String _filmKey(String filmId) => '$_savedTimeKey-$filmId';

  static String timestampKey(FilmVoice voice) {
    final String? season = voice.lastSeasonId;
    final String? episode = voice.lastEpisodeId;
    if (season == null || season.isEmpty || episode == null || episode.isEmpty) return '0';
    return '$season-$episode';
  }

  /// What is saved of every film, for a backup.
  List<Map<String, Object?>> loadAll() => [
        for (final String key in _box.keys)
          if (key.startsWith('$_savedTimeKey-')) ?_box.loadMap(key),
      ];

  /// Puts [saved] (see [loadAll]) in place of everything saved here.
  void replaceAll(List<Map<String, Object?>> saved) {
    for (final String key in [..._box.keys]) {
      if (key.startsWith('$_savedTimeKey-')) _box.remove(key);
    }
    for (final Map<String, Object?> film in saved) {
      _box.save(_filmKey(film['filmId']! as String), film);
    }
  }

  Map<String, Object?>? load(String filmId) => _box.loadMap(_filmKey(filmId));

  /// Forgets every position in the film. When that was is kept, for the devices that share
  /// positions to forget theirs too (see [merged]).
  void reset(String filmId, DateTime at) => _box.save(_filmKey(filmId), emptied(filmId, at));

  static Map<String, Object?> emptied(String filmId, DateTime at) => {
        'filmId': filmId,
        'voices': <String, Object?>{},
        'lastVoiceId': null,
        _resetAtKey: at.millisecondsSinceEpoch,
      };

  Map<String, Object?>? _timestamp(Map<String, Object?>? saved, FilmVoice voice) {
    final Object? voices = saved?['voices'];
    if (voices is! Map) return null;
    final Object? voiceData = voices[voice.id];
    if (voiceData is! Map) return null;
    final Object? timestamps = voiceData['timestamps'];
    if (timestamps is! Map) return null;
    final Object? entry = timestamps[timestampKey(voice)];
    return entry is Map ? entry.cast<String, Object?>() : null;
  }

  /// Seconds into this voice/episode, 0 when never watched.
  double time(String filmId, FilmVoice voice, {Map<String, Object?>? saved}) =>
      (_timestamp(saved ?? load(filmId), voice)?['time'] as num?)?.toDouble() ?? 0;

  /// Where playback of this voice/episode should start, in seconds: the saved time, or
  /// 0 when never watched or watched to the end. A position at the very end is not one
  /// to resume: HLS reports it slightly past the last segment, and starting there fails
  /// to prepare ("Loading finished before preparation is complete").
  double resumeTime(String filmId, FilmVoice voice) {
    final Map<String, Object?>? saved = load(filmId);
    if (progress(voice, saved) >= kWatchedProgress) return 0;
    return time(filmId, voice, saved: saved);
  }

  /// Percent watched of this voice/episode, 0 when never watched.
  double progress(FilmVoice voice, Map<String, Object?>? saved) =>
      (_timestamp(saved, voice)?['progress'] as num?)?.toDouble() ?? 0;

  void save(String filmId, FilmVoice voice, double time, double progress) => _box.save(
        _filmKey(filmId),
        withPosition(
          load(filmId),
          filmId: filmId,
          voice: voice,
          time: time,
          progress: progress,
          deviceId: deviceId,
        ),
      );

  /// [previous] (a film's saved time, null if none) with one more position in it.
  static Map<String, Object?> withPosition(
    Map<String, Object?>? previous, {
    required String filmId,
    required FilmVoice voice,
    required double time,
    required double progress,
    required String deviceId,
  }) {
    final Map<String, Object?> saved = {
      'filmId': filmId,
      'voices': <String, Object?>{},
      'lastVoiceId': null,
      ...?previous,
    };

    final Map<String, Object?> voices = {...?(saved['voices'] as Map?)?.cast<String, Object?>()};
    final Map<String, Object?> voiceData = {...?(voices[voice.id] as Map?)?.cast<String, Object?>()};
    final Map<String, Object?> timestamps = {
      ...?(voiceData['timestamps'] as Map?)?.cast<String, Object?>(),
    };

    timestamps[timestampKey(voice)] = {
      'time': time,
      // the position of a finished HLS stream runs a little past its duration
      'progress': progress.clamp(0, 100),
      'deviceId': deviceId,
    };
    voiceData
      ..['timestamps'] = timestamps
      ..['lastSeasonId'] = voice.lastSeasonId
      ..['lastEpisodeId'] = voice.lastEpisodeId;
    voices[voice.id] = voiceData;

    saved
      ..['voices'] = voices
      ..['lastVoiceId'] = voice.id;
    return saved;
  }

  /// The device that made the position watched last, null when that is not known.
  static String? lastDeviceOf(Map<String, Object?> saved) {
    final Object? voices = saved['voices'];
    final Object? voice = voices is Map ? voices[saved['lastVoiceId']] : null;
    if (voice is! Map) return null;
    final Object? timestamps = voice['timestamps'];
    if (timestamps is! Map) return null;
    final Object? last =
        timestamps['${voice['lastSeasonId']}-${voice['lastEpisodeId']}'] ?? timestamps['0'];
    final Object? device = last is Map ? last['deviceId'] : null;
    return device is String ? device : null;
  }

  /// Puts what other devices shared for the film into what is saved here (time share).
  void mergeShared(String filmId, Map<String, Object?> shared) =>
      _box.save(_filmKey(filmId), merged(load(filmId), shared, deviceId: deviceId));

  /// Every device writes each position both here and to the shared copy. So a shared
  /// position another device made replaced ours and is the newer one, and one this device
  /// made is at best as new as the local one. The same goes for what was watched last.
  static Map<String, Object?> merged(
    Map<String, Object?>? local,
    Map<String, Object?> shared, {
    required String deviceId,
  }) {
    Map<String, Object?> map(Object? value) =>
        value is Map ? value.cast<String, Object?>() : const {};
    int resetAt(Map<String, Object?>? saved) => switch (saved?[_resetAtKey]) {
          final num at => at.toInt(),
          _ => 0,
        };
    // The film was reset on another device since: all there is here is from before that.
    if (resetAt(shared) > resetAt(local)) local = null;

    bool ours(Object? timestamp) => map(timestamp)['deviceId'] == deviceId;

    final Map<String, Object?> voices = {...map(local?['voices'])};
    map(shared['voices']).forEach((id, sharedVoice) {
      final Map<String, Object?> theirs = map(sharedVoice);
      final Map<String, Object?> voice = {...map(voices[id])};
      final Map<String, Object?> timestamps = {...map(voice['timestamps'])};
      map(theirs['timestamps']).forEach((key, timestamp) {
        if (timestamp is! Map) return;
        if (timestamps[key] is! Map || !ours(timestamp)) timestamps[key] = timestamp;
      });
      if (timestamps.isEmpty) return;

      final Object? season = theirs['lastSeasonId'];
      final Object? episode = theirs['lastEpisodeId'];
      final Object? last = map(theirs['timestamps'])['$season-$episode'];
      final bool known = voice['lastSeasonId'] != null && voice['lastEpisodeId'] != null;
      if (season != null && episode != null && (!known || (last != null && !ours(last)))) {
        voice
          ..['lastSeasonId'] = season
          ..['lastEpisodeId'] = episode;
      }
      voices[id] = voice..['timestamps'] = timestamps;
    });

    Object? lastVoiceId = local?['lastVoiceId'];
    final Object? theirVoiceId = shared['lastVoiceId'];
    if (theirVoiceId is String && voices[theirVoiceId] != null) {
      final Map<String, Object?> theirs = map(map(shared['voices'])[theirVoiceId]);
      final Object? season = theirs['lastSeasonId'];
      final Object? episode = theirs['lastEpisodeId'];
      final Map<String, Object?> timestamps = map(theirs['timestamps']);
      final Object? last = timestamps['$season-$episode'] ?? timestamps['0'];
      if (lastVoiceId == null || (last != null && !ours(last))) lastVoiceId = theirVoiceId;
    }

    return {...shared, ...?local, 'voices': voices, 'lastVoiceId': lastVoiceId};
  }

  /// Whether anything of the film was watched past the first 5 seconds.
  bool hasProgress(String filmId) {
    final Object? voices = load(filmId)?['voices'];
    if (voices is! Map) return false;
    for (final Object? voice in voices.values) {
      final Object? timestamps = voice is Map ? voice['timestamps'] : null;
      if (timestamps is! Map) continue;
      if (timestamps.values.any((e) => e is Map && e['time'] is num && (e['time'] as num) > 5)) {
        return true;
      }
    }
    return false;
  }

  /// The voice last watched and where in it, as the RN film screen reads it: the stored
  /// last voice, or (older data) the first voice with any timestamp.
  ({String voiceId, String? seasonId, String? episodeId})? lastWatched(String filmId) {
    final Map<String, Object?>? saved = load(filmId);
    final Object? voices = saved?['voices'];
    if (voices is! Map || voices.isEmpty) return null;

    bool hasTimestamps(Object? data) =>
        data is Map && data['timestamps'] is Map && (data['timestamps'] as Map).isNotEmpty;

    String? voiceId = saved?['lastVoiceId'] as String?;
    if (voiceId == null || !hasTimestamps(voices[voiceId])) {
      voiceId = null;
      for (final MapEntry<Object?, Object?> entry in voices.entries) {
        if (hasTimestamps(entry.value)) {
          voiceId = entry.key as String?;
          break;
        }
      }
    }
    if (voiceId == null) return null;

    final Map<Object?, Object?> data = voices[voiceId] as Map<Object?, Object?>;
    return (
      voiceId: voiceId,
      seasonId: data['lastSeasonId'] as String?,
      episodeId: data['lastEpisodeId'] as String?,
    );
  }
}
