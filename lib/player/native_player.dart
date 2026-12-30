import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What the native player is doing, as far as the controls care.
enum PlaybackState { idle, buffering, ready, ended }

@immutable
class PlayerStatus {
  const PlayerStatus({
    this.state = PlaybackState.idle,
    this.isPlaying = false,
    this.playWhenReady = false,
  });

  final PlaybackState state;
  final bool isPlaying;
  final bool playWhenReady;

  bool get isBuffering => state == PlaybackState.buffering;
}

@immutable
class PlayerProgress {
  const PlayerProgress({this.position = 0, this.buffered = 0, this.duration = 0});

  /// Milliseconds.
  final int position;
  final int buffered;
  final int duration;

  bool get hasDuration => duration > 0;
  double get fraction => hasDuration ? (position / duration).clamp(0.0, 1.0) : 0;
  double get bufferedFraction => hasDuration ? (buffered / duration).clamp(0.0, 1.0) : 0;
}

class PlayerError {
  const PlayerError(this.code, this.message);

  final String code;
  final String? message;

  @override
  String toString() => '$code: $message';
}

/// A subtitle file handed to the player, see [NativePlayer.setSource].
class PlayerSubtitle {
  const PlayerSubtitle({required this.url, required this.label, required this.language});

  final String url;
  final String label;
  final String language;

  Map<String, String> toMap() => {'url': url, 'label': label, 'language': language};
}

/// Device features the player can offer, asked once.
class PlayerCapabilities {
  const PlayerCapabilities({this.autoFrameRate = false, this.loudness = false, this.pip = false});

  final bool autoFrameRate;
  final bool loudness;

  /// Picture in picture.
  final bool pip;
}

final FutureProvider<PlayerCapabilities> playerCapabilitiesProvider =
    FutureProvider<PlayerCapabilities>((ref) => NativePlayer.capabilities());

/// The Media3 player in MainActivity (android/.../player). The video is drawn by a native
/// SurfaceView *under* the Flutter view, so the player screen paints nothing where the
/// picture should show. One player exists at a time.
class NativePlayer {
  NativePlayer() {
    _events = _eventChannel.receiveBroadcastStream().listen(_onEvent);
  }

  static const MethodChannel _channel = MethodChannel('lumen/player');
  static const EventChannel _eventChannel = EventChannel('lumen/player/events');

  static PlayerCapabilities? _capabilities;

  static Future<PlayerCapabilities> capabilities() async {
    final cached = _capabilities;
    if (cached != null) return cached;
    final Map<Object?, Object?>? result =
        await _channel.invokeMapMethod<Object?, Object?>('capabilities');
    return _capabilities = PlayerCapabilities(
      autoFrameRate: result?['autoFrameRate'] == true,
      loudness: result?['loudness'] == true,
      pip: result?['pip'] == true,
    );
  }

  /// The media volume and the screen brightness, 0..1.
  static Future<double> volume() async => await _channel.invokeMethod<double>('getVolume') ?? 0;
  static Future<void> setVolume(double value) => _channel.invokeMethod('setVolume', {'value': value});
  static Future<double> brightness() async =>
      await _channel.invokeMethod<double>('getBrightness') ?? 0;

  /// Only while the app is on screen; null goes back to the system's.
  static Future<void> setBrightness(double? value) =>
      _channel.invokeMethod('setBrightness', {'value': value});

  late final StreamSubscription<Object?> _events;

  final ValueNotifier<PlayerStatus> status = ValueNotifier(const PlayerStatus());
  final ValueNotifier<PlayerProgress> progress = ValueNotifier(const PlayerProgress());

  /// The resolution being rendered, null until the first frame.
  final ValueNotifier<Size?> videoSize = ValueNotifier(null);

  final StreamController<PlayerError> _errors = StreamController.broadcast();
  Stream<PlayerError> get errors => _errors.stream;

  final StreamController<void> _secondSubtitleErrors = StreamController.broadcast();

  /// The file of the second subtitle did not load.
  Stream<void> get secondSubtitleErrors => _secondSubtitleErrors.stream;

  final StreamController<int> _episodes = StreamController.broadcast();

  /// Next (1) or Previous (-1) of the shade, the lock screen or a headset, see [create].
  Stream<int> get episodeRequests => _episodes.stream;

  bool _disposed = false;

  /// [secondSubtitleStyle] is what allows a second subtitle beside the usual one,
  /// [episodeKeys] what has the media session ask for episodes (see [episodeRequests]).
  Future<void> create({
    required Map<String, String> headers,
    required String quality,
    int? bufferSeconds,
    int backBufferSeconds = 0,
    String resizeMode = 'contain',
    Map<String, Object?>? subtitleStyle,
    Map<String, Object?>? secondSubtitleStyle,
    bool autoFrameRate = false,
    String loudness = 'off',
    bool mediaSession = false,
    bool episodeKeys = false,
    int backwardSeconds = 10,
    int forwardSeconds = 10,
  }) =>
      _invoke('create', {
        'headers': headers,
        'quality': quality,
        'bufferSeconds': bufferSeconds,
        'backBufferSeconds': backBufferSeconds,
        'resizeMode': resizeMode,
        'subtitleStyle': subtitleStyle,
        'secondSubtitleStyle': secondSubtitleStyle,
        'autoFrameRate': autoFrameRate,
        'loudness': loudness,
        'mediaSession': mediaSession,
        'episodeKeys': episodeKeys,
        'backwardSeconds': backwardSeconds,
        'forwardSeconds': forwardSeconds,
      });

  /// Replaces what is playing and starts it at [start]. The subtitle to show is named by
  /// its label (language as a fallback), null for none; the second one, by the url of its file. [title], [subtitle] and [artwork], a url,
  /// are for the notification shade.
  Future<void> setSource({
    required String url,
    Duration start = Duration.zero,
    List<PlayerSubtitle> subtitles = const [],
    String? subtitleLabel,
    String? subtitleLanguage,
    String? secondSubtitleUrl,
    String? title,
    String? subtitle,
    String? artwork,
  }) {
    progress.value = const PlayerProgress();
    videoSize.value = null;
    return _invoke('setSource', {
      'url': url,
      'startMs': start.inMilliseconds,
      'subtitles': [for (final s in subtitles) s.toMap()],
      'subtitleLabel': subtitleLabel,
      'subtitleLanguage': subtitleLanguage,
      'secondSubtitleUrl': secondSubtitleUrl,
      'title': title,
      'subtitle': subtitle,
      'artwork': artwork,
    });
  }

  Future<void> play() => _invoke('play');
  Future<void> pause() => _invoke('pause');

  Future<void> seekTo(Duration position) {
    final PlayerProgress current = progress.value;
    final int ms = current.hasDuration
        ? position.inMilliseconds.clamp(0, current.duration)
        : position.inMilliseconds;
    // published right away, so the bar does not jump back until the next tick
    progress.value = PlayerProgress(position: ms, buffered: current.buffered, duration: current.duration);
    return _invoke('seekTo', {'position': ms});
  }

  Future<void> setSpeed(double speed) => _invoke('setSpeed', {'speed': speed});
  Future<void> setResizeMode(String mode) => _invoke('setResizeMode', {'mode': mode});

  /// Narrows the picture to the left [fraction] of the screen, for a side panel.
  Future<void> setWidthFraction(double fraction) =>
      _invoke('setWidthFraction', {'fraction': fraction});

  Future<void> setSubtitle(String? label, String? language) =>
      _invoke('setSubtitle', {'label': label, 'language': language});

  Future<void> setSubtitleStyle(Map<String, Object?>? style) =>
      _invoke('setSubtitleStyle', {'style': style});

  Future<void> setSecondSubtitle(String? url) => _invoke('setSecondSubtitle', {'url': url});

  Future<void> setSecondSubtitleStyle(Map<String, Object?> style) =>
      _invoke('setSecondSubtitleStyle', {'style': style});

  Future<void> setAutoFrameRate(bool enabled) => _invoke('setAutoFrameRate', {'enabled': enabled});

  Future<Map<Object?, Object?>?> autoFrameRateStatus() =>
      _channel.invokeMapMethod<Object?, Object?>('autoFrameRateStatus');

  Future<void> setLoudness(String strength) => _invoke('setLoudness', {'strength': strength});

  /// Shrinks the app to a picture-in-picture window. It shows the whole screen, so the
  /// controls have to be gone by now.
  Future<void> enterPip() => _invoke('enterPip');

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    // First: nothing below may leave the sound playing.
    final Future<void> released = _channel.invokeMethod<void>('dispose');
    // Not after the release: a player opened meanwhile listens to the same channel.
    await _events.cancel();
    await released;
    await _errors.close();
    await _secondSubtitleErrors.close();
    await _episodes.close();
    status.dispose();
    progress.dispose();
    videoSize.dispose();
  }

  Future<void> _invoke(String method, [Map<String, Object?>? args]) async {
    if (_disposed) return;
    await _channel.invokeMethod<void>(method, args);
  }

  void _onEvent(Object? event) {
    if (_disposed || event is! Map) return;
    switch (event['type']) {
      case 'state':
        status.value = PlayerStatus(
          state: switch (event['state']) {
            'buffering' => PlaybackState.buffering,
            'ready' => PlaybackState.ready,
            'ended' => PlaybackState.ended,
            _ => PlaybackState.idle,
          },
          isPlaying: event['isPlaying'] == true,
          playWhenReady: event['playWhenReady'] == true,
        );
      case 'progress':
        progress.value = PlayerProgress(
          position: (event['position'] as num?)?.toInt() ?? 0,
          buffered: (event['buffered'] as num?)?.toInt() ?? 0,
          duration: (event['duration'] as num?)?.toInt() ?? 0,
        );
      case 'videoSize':
        videoSize.value = Size(
          (event['width'] as num).toDouble(),
          (event['height'] as num).toDouble(),
        );
      case 'secondSubtitleError':
        _secondSubtitleErrors.add(null);
      case 'episode':
        _episodes.add((event['direction'] as num).toInt());
      case 'error':
        _errors.add(PlayerError(event['code'] as String? ?? 'ERROR', event['message'] as String?));
    }
  }
}
