import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../api/rezka/rezka_api.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/links.dart';
import '../core/local_library.dart';
import '../core/messages.dart';
import '../core/network.dart';
import '../core/system_bars.dart';
import '../core/session.dart';
import '../net/site_images.dart';
import '../player/native_player.dart';
import '../player/phone_player_controls.dart';
import '../player/player_storage.dart';
import '../player/time_share.dart';
import '../player/player_utils.dart';
import '../player/storyboard.dart';
import '../player/subtitle_choice.dart';
import '../player/subtitle_style.dart';
import '../player/video_selector.dart';
import '../player/watch_log.dart';
import '../theme.dart';
import '../tv/tv_focus_region.dart';
import '../tv/tv_focusable.dart';
import '../widgets/bookmarks_dialog.dart';
import '../widgets/comments/comments_panel.dart';
import '../widgets/comments/phone_comments.dart';
import '../widgets/lumen_icons.dart';
import '../widgets/storyboard_view.dart';
import '../widgets/subtitle_style_panel.dart';
import '../widgets/tv_picker.dart';

/// How long the controls stay up without a key press while playing.
const Duration _controlsTimeout = Duration(seconds: 3);
const Duration _controlsAnimation = Duration(milliseconds: 150);

/// Positions are written down this often while playing (RN SAVE_TIME_EVERY_MS).
const Duration _saveEvery = Duration(seconds: 30);

/// A press held this long on Left/Right starts the accelerating seek.
const Duration _longPress = Duration(milliseconds: 250);

/// The accelerating seek (RN smart seeking): every tick moves `15s * e^(0.05 * n)`.
const Duration _seekTick = Duration(milliseconds: 65);
const double _seekBaseMs = 15000;
const double _seekVelocity = 0.05;

const Color _onVideo = Color(0xFFE3E3E3);

/// The player (RN Player.component; on phones see [PhonePlayerControls]). The picture is the native player under the
/// Flutter view (see [NativePlayer]); this screen only draws the controls over it, and
/// paints nothing where they are not.
class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({
    super.key,
    required this.film,
    required this.video,
    required this.voice,
    this.quality,
    this.onVoiceChanged,
    this.onBookmarksChanged,
    this.isOffline = false,
  });

  final Film film;
  final FilmVideo video;
  final FilmVoice voice;

  /// The quality picked in the selector, when the settings ask for one.
  final String? quality;

  /// Another voice or episode was picked in the player, so the film screen can show it.
  final ValueChanged<FilmVoice>? onVoiceChanged;

  /// The film's bookmark categories were changed in the player.
  final ValueChanged<List<Bookmark>>? onBookmarksChanged;

  /// Plays downloaded files: the streams are paths, and nothing is asked of the site. It is
  /// told what was watched all the same, once there is a connection.
  final bool isOffline;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  final NativePlayer _player = NativePlayer();
  late final bool _isTV;

  late FilmVideo _video;
  late FilmVoice _voice;

  /// The film as it is with bookmarks changed here.
  late Film _film = widget.film;

  /// Preview frames of the video, null until loaded or when there are none.
  Storyboard? _storyboard;

  /// What plays: a stream quality, or `auto`.
  late String _quality;

  /// What the quality picker shows as picked: `max` stays `max` across episodes.
  late String _overlayQuality;
  Subtitle? _subtitle;

  /// Shown beside [_subtitle], when the settings allow two.
  Subtitle? _secondSubtitle;

  /// See [chooseSubtitles].
  bool _mainSubtitleOff = false;
  late double _speed;
  late String _aspect;

  bool _failed = false;
  bool _switching = false;
  String? _handledErrorQuality;
  bool _endHandled = false;
  bool _wasPlaying = false;
  PlayerCapabilities _caps = const PlayerCapabilities();

  bool _showControls = false;

  /// The touch lock of a phone.
  bool _locked = false;

  /// The seek-only layout: the action rows faded out while scrubbing.
  bool _hideActions = false;

  /// Pickers open over the player; the controls do not hide under them.
  int _overlays = 0;

  Timer? _hideTimer;
  Timer? _saveTimer;
  Timer? _afrFeedback;
  final FocusNode _thumbNode = FocusNode(debugLabel: 'player-thumb');
  final GlobalKey<TvFocusRegionState> _topKey = GlobalKey(debugLabel: 'player-top');
  final GlobalKey<TvFocusRegionState> _bottomKey = GlobalKey(debugLabel: 'player-bottom');

  /// The position shown while seeking with a held key, before it is applied.
  final ValueNotifier<int?> _scrub = ValueNotifier(null);
  int? _heldDirection;
  bool _longFired = false;
  Timer? _longPressTimer;
  Timer? _seekTicker;
  bool _resumeAfterSeek = false;

  StreamSubscription<PlayerError>? _errors;
  StreamSubscription<void>? _secondSubtitleErrors;
  StreamSubscription<int>? _episodeRequests;
  late final AppLifecycleListener _lifecycle;

  RezkaApi get _api => ref.read(apiProvider);
  DeviceConfig get _config => ref.read(configProvider);

  /// Held, not read when needed: dispose() saves the position, and `ref` throws by then.
  late final PlayerStorage _storage;
  late final TimeShare _timeShare;

  @override
  void initState() {
    super.initState();
    _storage = ref.read(playerStorageProvider);
    _isTV = ref.read(isTvProvider);
    if (!_isTV) enterPhonePlayer();
    _timeShare = ref.read(timeShareProvider);
    _video = widget.video;
    _voice = widget.voice;

    final String stored = widget.quality ?? _storage.quality;
    _quality = _qualityFor(_video, stored);
    _overlayQuality = stored == kMaxQuality ? kMaxQuality : _quality;
    _chooseSubtitles();
    final double speed = _config.number('playerDefaultSpeed');
    _speed = speed > 0 ? speed : 1;
    _aspect = normalizeAspectRatio(_config.string('playerDefaultAspectRatio'));

    _player.status.addListener(_onStatus);
    _player.progress.addListener(_onProgress);
    _errors = _player.errors.listen(_onError);
    _episodeRequests = _player.episodeRequests.listen(_newEpisode);
    _secondSubtitleErrors = _player.secondSubtitleErrors.listen((_) {
      setState(() => _secondSubtitle = null);
      Messages.show(t('The second subtitles failed to load'));
    });
    _saveTimer = Timer.periodic(_saveEvery, (_) {
      if (_player.status.value.isPlaying) _saveTime();
    });
    _lifecycle = AppLifecycleListener(onPause: () {
      _saveTime();
      _player.pause();
    });

    _start();
    _loadStoryboard();
    // Not from here: providers may not change while the screen is being built.
    Future.microtask(() => _recordLocally(_voice));
  }

  @override
  void dispose() {
    if (!_isTV) leavePhonePlayer();
    _saveTime();
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    _afrFeedback?.cancel();
    _longPressTimer?.cancel();
    _seekTicker?.cancel();
    _lifecycle.dispose();
    _errors?.cancel();
    _secondSubtitleErrors?.cancel();
    _episodeRequests?.cancel();
    _player.status.removeListener(_onStatus);
    _player.progress.removeListener(_onProgress);
    _player.dispose();
    _thumbNode.dispose();
    _scrub.dispose();
    super.dispose();
  }

  /// The history of the local mode notes what the account would be told.
  void _recordLocally(FilmVoice voice) {
    if (!mounted || !_config.isLocalLibrary) return;
    ref.read(localHistoryProvider.notifier).record(_film, voice);
  }

  // ---------------------------------------------------------------- playback

  /// Nothing is fetched with the preview frames switched off (RN).
  Future<void> _loadStoryboard() async {
    _storyboard = null;
    final String? url = _video.storyboardUrl;
    if (url == null || !_config.flag('playerStoryboard')) return;
    try {
      final Storyboard storyboard = Storyboard.parse(await _api.getFile(url), url);
      // Another episode may have been picked meanwhile.
      if (!mounted || _video.storyboardUrl != url) return;
      setState(() => _storyboard = storyboard);
    } catch (error) {
      debugPrint('Storyboard: $error');
    }
  }

  /// `auto` only exists over HLS streams; anything else resolves to a stream.
  static String _qualityFor(FilmVideo video, String quality) {
    if (quality == kAutoQuality && !video.streams.any((s) => s.url.endsWith('m3u8'))) {
      return resolveQuality(video, kMaxQuality);
    }
    return resolveQuality(video, quality);
  }

  void _chooseSubtitles() {
    final SubtitleChoice choice = chooseSubtitles(_video, _config, mainOff: _mainSubtitleOff);
    _subtitle = choice.main;
    _secondSubtitle = choice.second;
  }

  /// One that failed to download would fail the film with it.
  static bool _isPlayable(Subtitle subtitle) =>
      subtitle.url.isNotEmpty &&
      (!subtitle.url.startsWith('/') || File(subtitle.url).existsSync());

  String? get _secondSubtitleUrl => switch (_secondSubtitle) {
        final Subtitle second when _isPlayable(second) => _source(second.url),
        _ => null,
      };

  bool get _afrAvailable => _isTV && _caps.autoFrameRate && _config.flag('playerAutoFrameRateEnabled');
  bool get _loudnessAvailable =>
      _caps.loudness && _config.flag('playerVolumeNormalizationEnabled');

  String get _loudnessStrength => _loudnessAvailable && _config.flag('playerVolumeNormalization')
      ? _config.string('playerVolumeNormalizationStrength') ?? 'medium'
      : 'off';

  /// Where another device got to is worth a short wait: starting without it means jumping
  /// there a moment later.
  static const Duration _sharedTimeWait = Duration(seconds: 2);

  Future<void> _start() async {
    final Future<bool>? shared =
        !_timeShare.isActive || (widget.isOffline && !ref.read(isConnectedProvider))
            ? null
            : _timeShare.pull(_film.id);
    _caps = await NativePlayer.capabilities();
    if (!mounted) return;
    setState(() {});

    final DeviceConfig config = _config;
    await _player.create(
      headers: _api.videoHeaders,
      quality: _quality,
      bufferSeconds: (config['playerBufferTimeSetting'] as num?)?.toInt(),
      backBufferSeconds: config.integer('playerBackBufferTimeSetting'),
      resizeMode: _aspect,
      subtitleStyle: subtitleStyleOf(config),
      secondSubtitleStyle: secondSubtitleStyleOf(config),
      autoFrameRate: _afrAvailable && config.flag('playerAutoFrameRate'),
      loudness: _loudnessStrength,
      mediaSession: !_isTV,
      episodeKeys: _trackKeysSwitch,
      backwardSeconds: config.integer('playerBackwardRewindSeconds'),
      forwardSeconds: config.integer('playerRewindSeconds'),
    );
    if (_speed != 1) await _player.setSpeed(_speed);

    bool late = false;
    await shared?.timeout(_sharedTimeWait, onTimeout: () => late = true);
    if (!mounted) return;
    final double seconds = _storage.resumeTime(_film.id, _voice);
    final FilmVoice voice = _voice;
    await _loadSource(start: Duration(milliseconds: (seconds * 1000).round()));

    if (!late || !await shared! || !mounted || !identical(_voice, voice)) return;
    // Not once the film is being watched or was wound somewhere.
    final double position = _position / 1000;
    if (position > 0 && (position - seconds).abs() > 15) return;
    final double time = _storage.resumeTime(_film.id, voice);
    if (time > 0 && (time - seconds).abs() > 1) {
      _player.seekTo(Duration(milliseconds: (time * 1000).round()));
    }
  }

  Future<void> _loadSource({Duration start = Duration.zero}) async {
    if (!mounted) return;
    setState(() => _failed = false);
    _endHandled = false;

    final String? url = _quality == kAutoQuality
        ? await createMasterPlaylist(_video.streams)
        : streamFor(_video, _quality)?.url;
    if (!mounted) return;
    if (url == null || url.isEmpty) {
      setState(() => _failed = true);
      return;
    }

    final String? artwork = await _artwork;
    if (!mounted) return;

    await _player.setSource(
      url: _source(url),
      start: start,
      subtitles: [
        for (final Subtitle s in _video.subtitles)
          if (_isPlayable(s))
            PlayerSubtitle(url: _source(s.url), label: s.name, language: s.languageCode),
      ],
      subtitleLabel: _subtitle?.name,
      subtitleLanguage: _subtitle?.languageCode,
      secondSubtitleUrl: _secondSubtitleUrl,
      title: _film.title,
      subtitle: [
        if (_film.hasSeasons) episodeTitle(_voice),
        if (_voice.title.isNotEmpty) _voice.title,
      ].join(' · '),
      artwork: artwork,
    );
  }

  /// The poster for the notification shade: from the app's own cache, the film's page has shown
  /// it already.
  late final Future<String?> _artwork = _findArtwork();

  Future<String?> _findArtwork() async {
    final String poster = _film.poster;
    if (_isTV || poster.isEmpty) return null;
    if (poster.startsWith('/')) return _source(poster);
    final SiteImages images = ref.read(siteImagesProvider);
    try {
      final FileInfo? cached = await CachedNetworkImageProvider.defaultCacheManager.getFileFromCache(poster);
      if (cached != null) return Uri.file(cached.file.path).toString();
    } catch (error) {
      debugPrint('Artwork: $error');
    }
    return images.resolve(poster);
  }

  /// A path becomes a url: its name may have characters that mean something in one.
  static String _source(String url) => url.startsWith('/') ? Uri.file(url).toString() : url;

  int get _position => _player.progress.value.position;

  void _saveTime() {
    final PlayerProgress progress = _player.progress.value;
    // a zero position is never worth writing: it would replace a real saved one with the
    // start of the episode when leaving before the restore landed (RN updateTime)
    if (!progress.hasDuration || progress.position < 1000) return;
    final double time = progress.position / 1000;
    final double percent = progress.position / progress.duration * 100;
    _storage.save(_film.id, _voice, time, percent);
    _timeShare.push(_film.id, _voice, time, percent);
  }

  void _onStatus() {
    final PlayerStatus status = _player.status.value;
    if (status.state == PlaybackState.ready) {
      // a source that loads clears the failure the previous one was held against
      _handledErrorQuality = null;
      if (_failed) setState(() => _failed = false);
    }
    if (status.state == PlaybackState.ended) _onPlaybackEnd();
    // Also paused from the shade, by a headset or a call. While scrubbing the pause is ours.
    if (_wasPlaying && !status.playWhenReady && _scrub.value == null) _saveTime();
    _wasPlaying = status.playWhenReady;
    _restartHideTimer();
  }

  void _onProgress() {
    final PlayerProgress progress = _player.progress.value;
    if (_player.status.value.isPlaying &&
        progress.hasDuration &&
        progress.position >= progress.duration - 1000) {
      _onPlaybackEnd();
    }
  }

  void _onPlaybackEnd() {
    if (_endHandled || !_film.hasSeasons || !_config.flag('playerAutoNextEpisode')) return;
    _endHandled = true;
    _newEpisode(1);
  }

  /// A stream the device or the connection cannot carry steps one quality down before the
  /// user is told anything; only the lowest one failing shows the error (RN
  /// handlePlaybackError).
  void _onError(PlayerError error) {
    if (_handledErrorQuality == _quality) return;
    _handledErrorQuality = _quality;
    debugPrint('Player error: $error');

    final String? lower = widget.isOffline ? null : lowerQuality(_video, _quality);
    if (lower == null) {
      setState(() => _failed = true);
      return;
    }

    Messages.show(t('Playback error, switching to a lower quality'));
    final int position = _position;
    setState(() {
      _quality = lower;
      _overlayQuality = lower;
    });
    _loadSource(start: Duration(milliseconds: position));
  }

  void _togglePlay() {
    if (_player.status.value.playWhenReady) {
      _player.pause();
    } else {
      _player.play();
    }
  }

  void _backwardToStart() {
    _player.seekTo(Duration.zero);
    _player.play();
  }

  void _rewind(int direction) {
    final int seconds = direction < 0
        ? _config.integer('playerBackwardRewindSeconds')
        : _config.integer('playerRewindSeconds');
    _player.seekTo(Duration(milliseconds: _position + direction * seconds * 1000));
  }

  /// Plays another video of this film - an episode, a voice, the same one from another
  /// CDN - starting where it was left off, or at [carried] when the position should stay.
  Future<void> _changeVideo(FilmVideo video, FilmVoice voice, {Duration? carried}) async {
    _saveTime();
    _recordLocally(voice);
    ref.read(watchLogProvider).report(_film, voice);

    setState(() {
      _video = video;
      _voice = voice;
      _chooseSubtitles();
      _quality = _qualityFor(video, _overlayQuality);
    });
    widget.onVoiceChanged?.call(voice);
    unawaited(_loadStoryboard());

    final double seconds = _storage.resumeTime(_film.id, voice);
    await _loadSource(start: carried ?? Duration(milliseconds: (seconds * 1000).round()));
  }

  Future<void> _newEpisode(int direction) async {
    if (!_film.hasSeasons || _switching) return;

    final List<Season> seasons = _voice.seasons;
    int seasonIndex = seasons.indexWhere((s) => s.seasonId == _voice.lastSeasonId);
    if (seasonIndex == -1) return;
    final List<Episode> episodes = seasons[seasonIndex].episodes;
    int episodeIndex = episodes.indexWhere((e) => e.episodeId == _voice.lastEpisodeId);
    if (episodeIndex == -1) return;

    episodeIndex += direction;
    if (episodeIndex < 0) {
      seasonIndex -= 1;
      if (seasonIndex < 0) {
        Messages.show(t('No more episodes available'));
        return;
      }
      episodeIndex = seasons[seasonIndex].episodes.length - 1;
    } else if (episodeIndex >= episodes.length) {
      seasonIndex += 1;
      if (seasonIndex >= seasons.length) {
        Messages.show(t('No more episodes available'));
        return;
      }
      episodeIndex = 0;
    }

    final Season season = seasons[seasonIndex];
    if (episodeIndex < 0 || episodeIndex >= season.episodes.length) return;
    final Episode episode = season.episodes[episodeIndex];
    final String episodeId = episode.episodeId;

    setState(() => _switching = true);
    try {
      final FilmVideo video = widget.isOffline
          ? episode.video!
          : await _api.getFilmStreamsByEpisodeId(_film, _voice, season.seasonId, episodeId);
      if (!mounted) return;
      await _changeVideo(
        video,
        _voice.copyWith(lastSeasonId: season.seasonId, lastEpisodeId: episodeId),
      );
    } catch (error) {
      Messages.error(error);
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  // ---------------------------------------------------------------- controls

  void _openControls({bool seekOnly = false}) {
    setState(() {
      _hideActions = seekOnly;
      _showControls = true;
    });
    _restartHideTimer();
  }

  void _closeControls() {
    setState(() => _showControls = false);
    if (_isTV) _thumbNode.requestFocus();
  }

  void _restartHideTimer() {
    _hideTimer?.cancel();
    if (!_showControls) return;
    _hideTimer = Timer(_controlsTimeout, () {
      if (mounted &&
          _showControls &&
          _overlays == 0 &&
          _scrub.value == null &&
          _player.status.value.isPlaying) {
        _closeControls();
      }
    });
  }

  /// Runs a picker over the player: the controls stay up while it is open.
  Future<T?> _overlay<T>(Future<T?> Function() open) async {
    _overlays++;
    try {
      return await open();
    } finally {
      _overlays--;
      if (mounted) _restartHideTimer();
    }
  }

  void _onBack(bool didPop, Object? result) {
    if (didPop) return;
    if (_isTV && _showControls) {
      _closeControls();
      return;
    }
    // The way out of the lock is its button.
    if (_locked) {
      _openControls();
      return;
    }
    _leave();
  }

  void _leave() {
    _saveTime();
    Navigator.of(context).pop();
  }

  static bool _isSelect(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.select ||
      key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter ||
      key == LogicalKeyboardKey.gameButtonA;

  /// The keys of a remote that wind just as its left and right do, wherever the focus is:
  /// the ones for tracks too, as they did in the RN app, unless the settings have them switch
  /// the episode of a series.
  int? _seekDirection(LogicalKeyboardKey key) => switch (key) {
        LogicalKeyboardKey.mediaRewind => -1,
        LogicalKeyboardKey.mediaFastForward => 1,
        LogicalKeyboardKey.mediaTrackPrevious when !_trackKeysSwitch => -1,
        LogicalKeyboardKey.mediaTrackNext when !_trackKeysSwitch => 1,
        _ => null,
      };

  bool get _trackKeysSwitch => _film.hasSeasons && _config.flag('playerTrackKeysEpisodesTV');

  /// A press winds by the step of the settings, a held key goes on until it is let go.
  void _onSeekKey(KeyEvent event, int direction) {
    if (event is KeyDownEvent) {
      _openControls(seekOnly: true);
      _seekKeyDown(direction);
    } else if (event is KeyUpEvent) {
      _seekKeyUp(direction);
      _restartHideTimer();
    }
  }

  /// Keys bubbling up from anything in the player: media keys, and keeping the controls
  /// up while the user is doing something.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (_isTV) {
      final int? direction = _seekDirection(event.logicalKey);
      if (direction != null) {
        if (event is KeyDownEvent) _thumbNode.requestFocus();
        _onSeekKey(event, direction);
        return KeyEventResult.handled;
      }
    }

    if (event is KeyUpEvent) {
      _restartHideTimer();
      return KeyEventResult.ignored;
    }
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final LogicalKeyboardKey key = event.logicalKey;
    if (key == LogicalKeyboardKey.mediaPlayPause) {
      _togglePlay();
    } else if (key == LogicalKeyboardKey.mediaPlay) {
      _player.play();
    } else if (key == LogicalKeyboardKey.mediaPause) {
      _player.pause();
    } else if (key == LogicalKeyboardKey.mediaRewind) {
      _rewind(-1);
    } else if (key == LogicalKeyboardKey.mediaFastForward) {
      _rewind(1);
    } else if (key == LogicalKeyboardKey.mediaTrackNext) {
      _newEpisode(1);
    } else if (key == LogicalKeyboardKey.mediaTrackPrevious) {
      _newEpisode(-1);
    } else if (_isTV && key == LogicalKeyboardKey.backspace) {
      _backwardToStart();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// The progress thumb is where focus rests while the controls are hidden, so it answers
  /// for the whole player then (RN keyDownListener).
  KeyEventResult _onThumbKey(FocusNode node, KeyEvent event) {
    final LogicalKeyboardKey key = event.logicalKey;
    final bool left = key == LogicalKeyboardKey.arrowLeft;
    final bool right = key == LogicalKeyboardKey.arrowRight;

    if (left || right) {
      _onSeekKey(event, left ? -1 : 1);
      return KeyEventResult.handled;
    }

    if (event is! KeyDownEvent) {
      return _isSelect(key) ? KeyEventResult.handled : KeyEventResult.ignored;
    }

    if (_isSelect(key)) {
      if (_showControls) {
        _togglePlay();
      } else if (_config.flag('playerStopPlayOnButtonTV')) {
        _togglePlay();
        if (_config.flag('playerStopPlayShowInterfaceTV')) _openControls();
      } else {
        _openControls();
      }
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowUp) {
      _openControls();
      _topKey.currentState?.requestEntry();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _openControls();
      _bottomKey.currentState?.requestEntry();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _seekKeyDown(int direction) {
    if (_heldDirection != null) return;
    _heldDirection = direction;
    _longFired = false;
    _longPressTimer = Timer(_longPress, () {
      _longFired = true;
      _startSmartSeek(direction);
    });
  }

  void _seekKeyUp(int direction) {
    if (_heldDirection != direction) return;
    _heldDirection = null;
    if (_longFired) {
      _stopSmartSeek();
    } else {
      _longPressTimer?.cancel();
      _rewind(direction);
    }
  }

  void _startSmartSeek(int direction) {
    final PlayerProgress progress = _player.progress.value;
    if (!progress.hasDuration) return;

    _resumeAfterSeek = _player.status.value.playWhenReady;
    _player.pause();
    _scrub.value = progress.position;

    int iterations = 0;
    _seekTicker?.cancel();
    _seekTicker = Timer.periodic(_seekTick, (_) {
      final int current = _scrub.value ?? progress.position;
      final double step = math.exp(iterations * _seekVelocity) * _seekBaseMs * direction;
      final int next = (current + step).round().clamp(0, progress.duration);
      iterations++;
      _scrub.value = next;
    });
  }

  void _stopSmartSeek() {
    _seekTicker?.cancel();
    _seekTicker = null;
    final int? target = _scrub.value;
    if (target != null) _player.seekTo(Duration(milliseconds: target));
    _scrub.value = null;
    if (_resumeAfterSeek) _player.play();
  }

  /// The bar is dragged with a mouse: the frame being sought to takes the place of the
  /// actions, as it does for the remote.
  void _onBarDragStart() {
    _thumbNode.requestFocus();
    _openControls(seekOnly: true);
  }

  void _onBarReleased() {
    _thumbNode.requestFocus();
    _openControls();
  }

  // ---------------------------------------------------------------- actions

  /// Comments beside the picture, which narrows to make room for them.
  Future<void> _openComments() async {
    _closeControls();
    _player.setWidthFraction(_isTV ? 0.6 : 0.5);
    await _overlay(() => _isTV
        ? showCommentsDialog(context, film: _film, side: true)
        : showPhoneCommentsPanel(context, film: _film));
    if (mounted) _player.setWidthFraction(1);
  }

  Future<void> _pickQuality() async {
    final String? quality = await _overlay(() => showTvPicker<String>(
          context,
          title: t('Quality'),
          options: [
            for (final String q in availableQualities(_video)) TvPickerOption(qualityLabel(q), q),
          ],
          selected: _overlayQuality,
        ));
    if (quality == null || quality == _overlayQuality || !mounted) return;

    if (_config.flag('playerSaveQuality')) _storage.quality = quality;
    _saveTime();
    final int position = _position;
    setState(() {
      _overlayQuality = quality;
      _quality = _qualityFor(_video, quality);
    });
    await _loadSource(start: Duration(milliseconds: position));
  }

  Future<void> _pickSpeed() async {
    final double? speed = await _overlay(() => showTvPicker<double>(
          context,
          title: t('Speed'),
          options: [
            for (final double s in kSpeeds) TvPickerOption(s == 1 ? t('Normal') : formatSpeed(s), s),
          ],
          selected: _speed,
        ));
    if (speed == null || speed == _speed || !mounted) return;
    setState(() => _speed = speed);
    await _player.setSpeed(speed);
  }

  Future<void> _pickSubtitle() async {
    const String off = '';
    const String second = '+';
    final String? code = await _overlay(() => showTvPicker<String>(
          context,
          title: t('Subtitles'),
          options: [
            if (_hasDualSubtitles)
              TvPickerOption(
                [t('Second subtitles'), ?_secondSubtitle?.name].join(': '),
                second,
                leading: const Icon(LucideIcons.captions, size: 18),
              ),
            TvPickerOption(t('Off'), off),
            for (final Subtitle s in _video.subtitles) TvPickerOption(s.name, s.languageCode),
          ],
          selected: _subtitle?.languageCode ?? off,
        ));
    if (code == null || !mounted) return;
    if (code == second) return _pickSecondSubtitle();

    Subtitle? subtitle;
    for (final Subtitle s in _video.subtitles) {
      if (s.languageCode == code) subtitle = s;
    }
    final Subtitle? previous = _subtitle;
    setState(() => _subtitle = code == off ? null : subtitle);
    await _player.setSubtitle(_subtitle?.name, _subtitle?.languageCode);
    if (!_hasDualSubtitles || !mounted) return;

    _mainSubtitleOff = code == off;
    ref.read(configProvider.notifier).set(kMainSubtitleKey, _subtitle?.languageCode);
    // The same one twice makes no sense: the two change places.
    if (_subtitle != null && _subtitle?.languageCode == _secondSubtitle?.languageCode) {
      await _setSecondSubtitle(previous);
    }
  }

  bool get _hasDualSubtitles =>
      _config.flag('playerDualSubtitles') && _video.subtitles.length > 1;

  Future<void> _pickSecondSubtitle() async {
    const String off = '';
    final String? code = await _overlay(() => showTvPicker<String>(
          context,
          title: t('Second subtitles'),
          options: [
            TvPickerOption(t('Off'), off),
            for (final Subtitle s in _video.subtitles)
              if (s.languageCode != _subtitle?.languageCode) TvPickerOption(s.name, s.languageCode),
          ],
          selected: _secondSubtitle?.languageCode ?? off,
        ));
    if (code == null || !mounted) return;
    await _setSecondSubtitle(subtitleIn(_video, code));
  }

  Future<void> _setSecondSubtitle(Subtitle? subtitle) async {
    setState(() => _secondSubtitle = subtitle);
    ref.read(configProvider.notifier).set(kSecondSubtitleKey, subtitle?.languageCode);
    await _player.setSecondSubtitle(_secondSubtitleUrl);
  }

  /// The controls make way: what is being styled is drawn on the picture.
  Future<void> _styleSubtitles() async {
    _closeControls();
    await _overlay(() => showSubtitleStylePanel(
          context,
          hasMain: _config.flag('playerSubtitlesCustomStyle'),
          hasSecond: _hasDualSubtitles,
          onChanged: () {
            _player.setSubtitleStyle(subtitleStyleOf(_config));
            if (secondSubtitleStyleOf(_config) case final Map<String, Object?> style) {
              _player.setSecondSubtitleStyle(style);
            }
          },
        ));
  }

  Future<void> _openBookmarks() async {
    if (!_config.isLocalLibrary && !ref.read(sessionProvider)) {
      Messages.show(t('Sign In to an Account'));
      return;
    }
    await _overlay(() => showBookmarksDialog(
          context,
          film: _film,
          onChanged: (bookmarks) {
            widget.onBookmarksChanged?.call(bookmarks);
            if (mounted) setState(() => _film = _film.withBookmarks(bookmarks));
          },
        ));
  }

  Future<void> _pickVideo() async {
    final PlaySelection? selection =
        await _overlay(() => showVideoSelector(
              context,
              ref,
              film: _film,
              voice: _voice,
              offline: widget.isOffline,
            ));
    if (selection == null || !mounted) return;

    final FilmVoice voice = selection.voice;
    // another voice of the same episode is the same timeline, give or take its intro, so
    // keeping the position is a setting (RN getCarriedTime)
    Duration? carried;
    final bool sameEpisode = !_film.hasSeasons ||
        (voice.lastSeasonId == _voice.lastSeasonId && voice.lastEpisodeId == _voice.lastEpisodeId);
    if (_config.flag('playerKeepTimeOnVoiceChange') && voice.id != _voice.id && sameEpisode) {
      final int position = _position;
      if (position > 0) carried = Duration(milliseconds: position);
    }
    await _changeVideo(selection.video, voice, carried: carried);
  }

  void _cycleAspect() {
    final String next = kAspectRatios[(kAspectRatios.indexOf(_aspect) + 1) % kAspectRatios.length];
    setState(() => _aspect = next);
    _player.setResizeMode(next);
    Messages.show(aspectRatioLabel(next));
  }

  /// The CDN is a provider-wide setting, so picking one here is the settings change; the
  /// streams are fetched again, since their urls are rewritten to the CDN while parsed.
  Future<void> _pickCdn() async {
    const String automatic = '';
    final RezkaApi api = _api;
    final bool wasAutomatic = api.config.autoCdn;
    final String previous = api.cdn;

    final String? choice = await _overlay(() => showTvPicker<String>(
          context,
          title: t('CDN server'),
          options: [
            TvPickerOption(t('Automatic CDN'), automatic),
            for (final String cdn in RezkaApi.defaultCDNs) TvPickerOption(cdn, cdn),
          ],
          selected: wasAutomatic ? automatic : previous,
        ));
    if (choice == null || !mounted) return;
    if ((choice == automatic) == wasAutomatic && (wasAutomatic || choice == previous)) return;

    if (choice == automatic) {
      api.setConfig('autoCdn', true);
    } else {
      api
        ..setConfig('autoCdn', false)
        ..setConfig('cdn', choice);
    }

    setState(() => _switching = true);
    try {
      final FilmVideo video = _film.hasSeasons
          ? await api.getFilmStreamsByEpisodeId(
              _film, _voice, _voice.lastSeasonId ?? '', _voice.lastEpisodeId ?? '')
          : await api.getFilmStreamsByVoice(_film, _voice);
      if (video.streams.isEmpty) throw Exception(t('Failed to load the video'));
      if (!mounted) return;

      _saveTime();
      final int position = _position;
      final String? language = _subtitle?.languageCode;
      final String? secondLanguage = _secondSubtitle?.languageCode;
      setState(() {
        _video = video;
        _quality = _qualityFor(video, _overlayQuality);
        _subtitle = null;
        for (final Subtitle s in video.subtitles) {
          if (s.languageCode == language) _subtitle = s;
        }
        _secondSubtitle = subtitleIn(video, secondLanguage);
      });
      await _loadSource(start: Duration(milliseconds: position));
    } catch (error) {
      Messages.error(error);
      api
        ..setConfig('autoCdn', wasAutomatic)
        ..setConfig('cdn', wasAutomatic ? api.config.cdn : previous);
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  void _toggleAutoFrameRate() {
    final bool enabled = !_config.flag('playerAutoFrameRate');
    ref.read(configProvider.notifier).set('playerAutoFrameRate', enabled);
    _player.setAutoFrameRate(enabled);
    _afrFeedback?.cancel();
    setState(() {});

    if (!enabled) {
      Messages.show(t('Frame rate matching off'));
      return;
    }
    _scheduleAfrFeedback(0);
  }

  /// The frame rate takes a second or two of playback to measure, so the answer to
  /// switching matching on is asked for a few times (RN scheduleFeedback).
  void _scheduleAfrFeedback(int attempt) {
    _afrFeedback = Timer(const Duration(milliseconds: 1500), () async {
      final Map<Object?, Object?>? status = await _player.autoFrameRateStatus();
      if (!mounted) return;
      final String outcome = status?['outcome'] as String? ?? 'idle';
      if ((outcome == 'idle' || outcome == 'measuring') && attempt < 3) {
        _scheduleAfrFeedback(attempt + 1);
        return;
      }
      Messages.show(_describeAfr(outcome, status));
    });
  }

  static String _describeAfr(String outcome, Map<Object?, Object?>? status) {
    String rate(Object? value) {
      final double number = (value as num?)?.toDouble() ?? 0;
      return double.parse(number.toStringAsFixed(2)).toString().replaceFirst(RegExp(r'\.0$'), '');
    }

    final Object? applied = status?['appliedRefreshRate'];
    final Object? content = status?['contentFrameRate'];
    final String unavailable = t('Frame rate matching is not available on this device');
    return switch (outcome) {
      'switched' || 'alreadyMatched' =>
        applied == null ? unavailable : t('TV switched to {{rate}} Hz', {'rate': rate(applied)}),
      'surfaceRequested' =>
        content == null ? unavailable : t('Matching the TV to {{fps}} fps', {'fps': rate(content)}),
      'noMatch' => content == null
          ? unavailable
          : t('This TV has no refresh rate that fits {{fps}} fps', {'fps': rate(content)}),
      'noFrameRate' => t('This video has no fixed frame rate'),
      'measuring' || 'idle' => t('Play the video to match its frame rate'),
      _ => unavailable,
    };
  }

  void _toggleLoudness() {
    final bool enabled = !_config.flag('playerVolumeNormalization');
    ref.read(configProvider.notifier).set('playerVolumeNormalization', enabled);
    _player.setLoudness(_loudnessStrength);
    setState(() {});
    Messages.show(enabled ? t('Volume normalization on') : t('Volume normalization off'));
  }

  // ---------------------------------------------------------------- layout

  @override
  Widget build(BuildContext context) {
    final Size size = MediaQuery.sizeOf(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: _onBack,
      // transparent: the native video is under this screen. The Scaffold is here so
      // messages (snack bars) have somewhere to show.
      child: Scaffold(
        backgroundColor: const Color(0x00000000),
        body: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _onKey,
          // expand: every layer here is Positioned except the loader, so a loose Stack
          // would shrink to nothing once the loader hides, and clip the controls away
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_isTV) ..._buildTvControls(size) else _buildPhoneControls(),
              _buildLoader(),
              if (_failed) _buildError(),
            ],
          ),
        ),
      ),
    );
  }

  bool _isLoading(PlayerStatus status) =>
      !_failed &&
      (_switching ||
          status.state == PlaybackState.buffering ||
          status.state == PlaybackState.idle);

  Widget _buildLoader() {
    return ValueListenableBuilder<PlayerStatus>(
      valueListenable: _player.status,
      builder: (context, status, _) {
        final bool visible = _isLoading(status) && (!_showControls || _hideActions || _locked);
        if (!visible) return const SizedBox.shrink();
        return Center(child: CircularProgressIndicator(color: AppColors.secondary));
      },
    );
  }

  Widget _buildError() {
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
        decoration: const BoxDecoration(
          color: Color(0x99000000),
          borderRadius: BorderRadius.all(Radius.circular(12)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              t('Failed to load the video'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 24, color: _onVideo),
            ),
            const SizedBox(height: 8),
            Text(
              t('Check your connection or try another quality'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, color: _onVideo),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildTvControls(Size size) => [
        // A mouse, or a finger on a box with a touch screen.
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _showControls ? _closeControls : _openControls,
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: size.height * 0.6,
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: _showControls ? 1 : 0,
              duration: _controlsAnimation,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [Color(0xCC000000), Color(0x00000000)],
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: AnimatedOpacity(
            opacity: _showControls ? 1 : 0,
            duration: _controlsAnimation,
            // A click where they are hidden is to bring them up, not to press one of them.
            child: IgnorePointer(ignoring: !_showControls, child: _buildControls()),
          ),
        ),
      ];

  Widget _buildPhoneControls() {
    final bool hasSubtitles = _video.subtitles.isNotEmpty;
    return PhonePlayerControls(
      player: _player,
      scrub: _scrub,
      visible: _showControls,
      locked: _locked,
      isLoading: _isLoading,
      title: _film.title,
      lines: [
        if (_film.hasSeasons)
          Text(
            episodeTitle(_voice),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
        if (_episodeName case final String name)
          Text(name, style: const TextStyle(color: Color(0xCCE3E3E3))),
        Text(_details),
      ],
      quality: _quality,
      speed: _speed,
      storyboard: _storyboard,
      hasEpisodes: _film.hasSeasons,
      topActions: [
        if (_caps.pip) PhonePlayerAction(LucideIcons.pictureInPicture2, _enterPip),
        PhonePlayerAction(LucideIcons.gauge, _pickSpeed),
        PhonePlayerAction(LucideIcons.settings2, _pickQuality),
        if (hasSubtitles) PhonePlayerAction(_subtitleIcon, _pickSubtitle),
      ],
      bottomActions: [
        if (!widget.isOffline) PhonePlayerAction(LucideIcons.server, _pickCdn),
        if (_hasPlaylist) PhonePlayerAction(LucideIcons.listVideo, _pickVideo),
        if (!widget.isOffline) ...[
          PhonePlayerAction(LucideIcons.messageSquareText, _openComments),
          PhonePlayerAction(_watchBookmarkIcon(), _openBookmarks),
          PhonePlayerAction(LucideIcons.forward, () => shareFilm(_api, _film)),
        ],
        if (_loudnessAvailable) PhonePlayerAction(_loudnessIcon, _toggleLoudness),
        if (_canStyleSubtitles)
          PhonePlayerAction(LucideIcons.type, _styleSubtitles),
        PhonePlayerAction(LucideIcons.maximize2, _cycleAspect),
      ],
      onToggle: (show) => show ? _openControls() : _closeControls(),
      onInteraction: _restartHideTimer,
      onBack: _leave,
      onLock: () => setState(() => _locked = !_locked),
      onPlayPause: _togglePlay,
      onRewind: _rewind,
      onEpisode: _newEpisode,
    );
  }

  void _enterPip() {
    _closeControls();
    // Once they have faded out, or they would be in the small window.
    Timer(_controlsAnimation * 1.5, () => _player.enterPip());
  }

  bool get _hasPlaylist => _film.hasSeasons || _film.hasVoices;

  bool get _canStyleSubtitles =>
      _hasDualSubtitles ||
      _video.subtitles.isNotEmpty && _config.flag('playerSubtitlesCustomStyle');

  IconData get _subtitleIcon =>
      _subtitle == null && _secondSubtitle == null ? LucideIcons.closedCaption : LumenIcons.closedCaptionFilled;

  IconData get _loudnessIcon =>
      _config.flag('playerVolumeNormalization') ? LumenIcons.volumeLevelledFilled : LumenIcons.volumeLevelled;

  IconData _watchBookmarkIcon() {
    final bool bookmarked = ref.watch(configProvider.select((c) => c.isLocalLibrary))
        ? ref.watch(localBookmarksProvider).films.containsKey(_film.id)
        : _film.bookmarks?.any((b) => b.isBookmarked ?? false) ?? false;
    return bookmarked ? LucideIcons.bookmarkCheck : LucideIcons.bookmark;
  }

  /// The schedule's name for the episode, when the settings ask for it.
  String? get _episodeName => _film.hasSeasons && _config.flag('playerShowEpisodeName')
      ? scheduleEpisodeName(_film, _voice, withDate: _config.flag('playerShowEpisodeDate'))
      : null;

  String get _details => [
        _film.releaseDate ?? '',
        if (_film.ratings.isNotEmpty) _film.ratings.first.text,
        if (_film.countries.isNotEmpty) _film.countries.first.name,
      ].where((s) => s.isNotEmpty).join(' • ');

  Widget _buildControls() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(48, 0, 48, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_hideActions) _buildInfo(),
          _Hideable(
            hidden: _hideActions,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _buildTopActions(),
                const Spacer(),
                _TopRightInfo(
                  player: _player,
                  scrub: _scrub,
                  quality: _quality,
                  speed: _speed,
                  showEndTime: _config.flag('playerShowEndTime'),
                ),
              ],
            ),
          ),
          Stack(
            // The bar has no width of its own.
            fit: StackFit.passthrough,
            clipBehavior: Clip.none,
            children: [
              _ProgressBar(
                player: _player,
                scrub: _scrub,
                focusNode: _thumbNode,
                onKey: _onThumbKey,
                onDragStart: _onBarDragStart,
                onReleased: _onBarReleased,
              ),
              if (_hideActions) _buildPreview(),
            ],
          ),
          Row(
            children: [
              _Hideable(hidden: _hideActions, child: _buildBottomActions()),
              const Spacer(),
              _Durations(
                player: _player,
                scrub: _scrub,
                showBuffer: _config.flag('playerShowBufferTime'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// The frame being sought to, over the bar, in place of the action row.
  Widget _buildPreview() {
    final Storyboard? storyboard = _storyboard;
    if (storyboard == null) return const SizedBox.shrink();
    final bool adjacent = _config.flag('playerStoryboardAdjacentFrames');
    return Positioned(
      left: 0,
      right: 0,
      bottom: 40,
      child: Center(
        child: ListenableBuilder(
          listenable: Listenable.merge([_player.progress, _scrub]),
          builder: (context, _) => StoryboardView(
            storyboard: storyboard,
            position: _scrub.value ?? _position,
            adjacent: adjacent,
          ),
        ),
      ),
    );
  }

  Widget _buildInfo() {
    final Film film = _film;
    final String? episodeName = _episodeName;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          film.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 36, height: 1.2, color: _onVideo),
        ),
        if (film.hasSeasons)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              episodeTitle(_voice),
              style: const TextStyle(fontSize: 36, height: 1.2, color: _onVideo),
            ),
          ),
        if (episodeName != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              episodeName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 20, color: Color(0xCCE3E3E3)),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 20),
          child: Text(_details, style: const TextStyle(fontSize: 18, color: _onVideo)),
        ),
      ],
    );
  }

  Widget _action(IconData icon, VoidCallback onSelect, {Widget? child}) => _PlayerAction(
        icon: icon,
        onSelect: () {
          _restartHideTimer();
          onSelect();
        },
        child: child,
      );

  Widget _buildTopActions() {
    return TvFocusRegion(
      key: _topKey,
      debugLabel: 'player-top',
      restoreFocus: false,
      onEdge: (direction) {
        if (direction == TraversalDirection.down) _thumbNode.requestFocus();
        return true;
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 14,
        children: [
          ValueListenableBuilder<PlayerStatus>(
            valueListenable: _player.status,
            builder: (context, status, _) => _action(
              status.playWhenReady ? LucideIcons.pause : LucideIcons.play,
              _togglePlay,
              child: _isLoading(status)
                  ? const SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: _onVideo),
                    )
                  : null,
            ),
          ),
          if (_film.hasSeasons) ...[
            _action(LucideIcons.skipBack, () => _newEpisode(-1)),
            _action(LucideIcons.skipForward, () => _newEpisode(1)),
          ],
          _action(LucideIcons.gauge, _pickSpeed),
          if (!widget.isOffline) _action(LucideIcons.messageSquareText, _openComments),
          _action(LucideIcons.undo2, _backwardToStart),
        ],
      ),
    );
  }

  Widget _buildBottomActions() {
    final bool hasSubtitles = _video.subtitles.isNotEmpty;
    return TvFocusRegion(
      key: _bottomKey,
      debugLabel: 'player-bottom',
      restoreFocus: false,
      onEdge: (direction) {
        if (direction == TraversalDirection.up) _thumbNode.requestFocus();
        return true;
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 14,
        children: [
          _action(LucideIcons.settings2, _pickQuality),
          if (_hasPlaylist) _action(LucideIcons.listVideo, _pickVideo),
          if (hasSubtitles) _action(_subtitleIcon, _pickSubtitle),
          // Otherwise they follow the TV's captioning settings.
          if (_canStyleSubtitles)
            _action(LucideIcons.type, _styleSubtitles),
          if (!widget.isOffline) _action(_watchBookmarkIcon(), _openBookmarks),
          _action(LucideIcons.maximize2, _cycleAspect),
          if (!widget.isOffline) _action(LucideIcons.server, _pickCdn),
          if (_afrAvailable)
            _action(
              _config.flag('playerAutoFrameRate') ? LumenIcons.afrFilled : LumenIcons.afr,
              _toggleAutoFrameRate,
            ),
          if (_loudnessAvailable) _action(_loudnessIcon, _toggleLoudness),
          if (_caps.pip && _config.flag('playerPictureInPictureTV'))
            _action(LucideIcons.pictureInPicture2, _enterPip),
        ],
      ),
    );
  }
}

/// Faded out (and out of reach of the pointer) in the seek-only layout, but kept in the
/// tree so the rows keep their place and focus can return to them at once.
class _Hideable extends StatelessWidget {
  const _Hideable({required this.hidden, required this.child});

  final bool hidden;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        ignoring: hidden,
        child: AnimatedOpacity(opacity: hidden ? 0 : 1, duration: _controlsAnimation, child: child),
      );
}

class _PlayerAction extends StatelessWidget {
  const _PlayerAction({required this.icon, required this.onSelect, this.child});

  final IconData icon;
  final VoidCallback onSelect;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      onSelect: onSelect,
      scrollOnFocus: false,
      builder: (context, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: focused ? const Color(0x80BFBFBF) : const Color(0x00000000),
        ),
        alignment: Alignment.center,
        child: child ?? Icon(icon, size: 26, color: _onVideo),
      ),
    );
  }
}

/// The seek bar. Its thumb is the focus home of the whole player (see `_onThumbKey`).
class _ProgressBar extends StatelessWidget {
  const _ProgressBar({
    required this.player,
    required this.scrub,
    required this.focusNode,
    required this.onKey,
    required this.onDragStart,
    required this.onReleased,
  });

  final NativePlayer player;
  final ValueNotifier<int?> scrub;
  final FocusNode focusNode;
  final FocusOnKeyEventCallback onKey;

  /// A mouse, or a finger, took the thumb; and let it go (also after a mere click).
  final VoidCallback onDragStart;
  final VoidCallback onReleased;

  void _moveTo(BuildContext context, double x) {
    final PlayerProgress progress = player.progress.value;
    if (!progress.hasDuration) return;
    scrub.value = (progress.duration * (x / context.size!.width).clamp(0.0, 1.0)).round();
  }

  void _release() {
    final int? target = scrub.value;
    if (target != null) player.seekTo(Duration(milliseconds: target));
    scrub.value = null;
    onReleased();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: focusNode,
      autofocus: true,
      onKeyEvent: onKey,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) {
          _moveTo(context, details.localPosition.dx);
          _release();
        },
        onHorizontalDragStart: (details) {
          onDragStart();
          _moveTo(context, details.localPosition.dx);
        },
        onHorizontalDragUpdate: (details) => _moveTo(context, details.localPosition.dx),
        onHorizontalDragEnd: (_) => _release(),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: SizedBox(
            height: 14,
            child: ListenableBuilder(
              listenable: Listenable.merge([player.progress, scrub, focusNode]),
              builder: (context, _) {
                final PlayerProgress progress = player.progress.value;
                final int? scrubbing = scrub.value;
                final double fraction = scrubbing != null && progress.hasDuration
                    ? (scrubbing / progress.duration).clamp(0.0, 1.0)
                    : progress.fraction;
                return CustomPaint(
                  painter: _BarPainter(
                    fraction: fraction,
                    buffered: scrubbing != null ? 0 : progress.bufferedFraction,
                    focused: focusNode.hasFocus,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  const _BarPainter({required this.fraction, required this.buffered, required this.focused});

  final double fraction;
  final double buffered;
  final bool focused;

  static const double _track = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final double y = size.height / 2;
    final Paint paint = Paint()..strokeWidth = _track;
    RRect bar(double from, double to) => RRect.fromLTRBR(
          size.width * from,
          y - _track / 2,
          size.width * to,
          y + _track / 2,
          const Radius.circular(_track / 2),
        );

    canvas
      ..drawRRect(bar(0, 1), paint..color = const Color(0xFF8B8B8B))
      ..drawRRect(bar(0, math.max(buffered, fraction)), paint..color = AppColors.buffered)
      ..drawRRect(bar(0, fraction), paint..color = AppColors.secondary)
      ..drawCircle(
        Offset(size.width * fraction, y),
        focused ? 6 : 3.5,
        paint..color = _onVideo,
      );
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.fraction != fraction || old.buffered != buffered || old.focused != focused;
}

/// "Remaining" and "current / duration" under the bar, at the right.
class _Durations extends StatelessWidget {
  const _Durations({required this.player, required this.scrub, required this.showBuffer});

  final NativePlayer player;
  final ValueNotifier<int?> scrub;
  final bool showBuffer;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([player.progress, scrub]),
      builder: (context, _) {
        final PlayerProgress progress = player.progress.value;
        if (!progress.hasDuration) {
          return const Text('- / -', style: TextStyle(fontSize: 16, color: _onVideo));
        }
        final int position = scrub.value ?? progress.position;
        final int ahead = progress.buffered - position;
        final String current = showBuffer && scrub.value == null && ahead > 0
            ? '${formatDuration(position)}+${formatDuration(ahead)}'
            : formatDuration(position);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              t('Remaining: {{remaining}}', {'remaining': formatDuration(progress.duration - position)}),
              style: const TextStyle(fontSize: 16, color: _onVideo),
            ),
            const SizedBox(height: 2),
            Text(
              '$current / ${formatDuration(progress.duration)}',
              style: const TextStyle(fontSize: 16, color: _onVideo),
            ),
          ],
        );
      },
    );
  }
}

/// What is rendered, the clock, and (a setting) when the film will end.
class _TopRightInfo extends StatefulWidget {
  const _TopRightInfo({
    required this.player,
    required this.scrub,
    required this.quality,
    required this.speed,
    required this.showEndTime,
  });

  final NativePlayer player;
  final ValueNotifier<int?> scrub;
  final String quality;
  final double speed;
  final bool showEndTime;

  @override
  State<_TopRightInfo> createState() => _TopRightInfoState();
}

class _TopRightInfoState extends State<_TopRightInfo> {
  late Timer _clock;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 10), (_) => setState(() => _now = DateTime.now()));
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const TextStyle style = TextStyle(fontSize: 16, color: _onVideo);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        ValueListenableBuilder<Size?>(
          valueListenable: widget.player.videoSize,
          builder: (context, size, _) {
            return Text(renderedQuality(widget.quality, size), style: style);
          },
        ),
        const SizedBox(height: 2),
        Text(formatClockDate(_now), style: style),
        if (widget.showEndTime)
          ListenableBuilder(
            listenable: Listenable.merge([widget.player.progress, widget.scrub]),
            builder: (context, _) {
              final PlayerProgress progress = widget.player.progress.value;
              final int position = widget.scrub.value ?? progress.position;
              final String end = progress.hasDuration
                  ? formatClock(_now.add(Duration(
                      milliseconds: ((progress.duration - position) / widget.speed).round(),
                    )))
                  : '-';
              return Text('${t('Duration end in ')}$end', style: style);
            },
          ),
      ],
    );
  }
}
