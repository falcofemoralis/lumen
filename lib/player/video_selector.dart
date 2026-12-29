import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/messages.dart';
import '../core/network.dart';
import '../core/session.dart';
import '../downloads/download_models.dart';
import '../theme.dart';
import '../tv/tv_focus_region.dart';
import '../tv/tv_focusable.dart';
import '../widgets/phone_text_scale.dart';
import '../widgets/premium_icon.dart';
import '../widgets/tv_button.dart';
import '../widgets/tv_picker.dart';
import '../widgets/voice_ratings.dart';
import 'player_storage.dart';
import 'time_share.dart';
import 'watch_log.dart';
import 'player_utils.dart';

/// What to play: the streams of one voice (and episode), and the quality to start at when
/// the user was asked for one.
class PlaySelection {
  const PlaySelection({required this.video, required this.voice, this.quality});

  final FilmVideo video;
  final FilmVoice voice;
  final String? quality;
}

/// Asks which voice / season / episode to play and resolves its streams - the RN
/// PlayerVideoSelector. A film with neither voices nor seasons plays its only video right
/// away. Null when the user backed out or nothing could be played. [offline]: the videos of
/// the voices and episodes are used as they are, without asking the site for any.
Future<PlaySelection?> showVideoSelector(
  BuildContext context,
  WidgetRef ref, {
  required Film film,
  FilmVoice? voice,
  bool offline = false,
}) async {
  if (film.voices.isEmpty) {
    Messages.show(t('No video available'));
    return null;
  }

  if (!film.hasVoices && !film.hasSeasons) {
    final FilmVoice only = film.voices.first;
    final FilmVideo? video = only.video;
    if (video == null || video.streams.isEmpty) {
      Messages.show(t('No video streams available'));
      return null;
    }
    return _finish(context, ref, film, video, only, offline: offline);
  }

  return _showSelector<PlaySelection>(
    context,
    _VideoSelector(
      film: film,
      initialVoice: voice,
      mode: offline ? _Mode.offline : _Mode.play,
    ),
  );
}

/// Asks what of [film] to download and in which quality: one video of a film, any number
/// of a season's episodes. Null when the user backed out.
Future<List<DownloadLink>?> showDownloadSelector(
  BuildContext context,
  WidgetRef ref, {
  required Film film,
}) async {
  if (film.voices.isEmpty) {
    Messages.show(t('No video available'));
    return null;
  }
  if (!film.hasVoices && !film.hasSeasons) {
    final FilmVoice only = film.voices.first;
    final FilmVideo? video = only.video;
    if (video == null) {
      Messages.show(t('No video streams available'));
      return null;
    }
    return _pickDownloads(context, [(only, video)]);
  }
  return _showSelector<List<DownloadLink>>(
    context,
    _VideoSelector(film: film, mode: _Mode.download),
  );
}

/// Asks for a quality that all of [videos] have.
Future<List<DownloadLink>?> _pickDownloads(
  BuildContext context,
  List<(FilmVoice, FilmVideo)> videos,
) async {
  final Iterable<String> qualities = videos.first.$2.streams
      .map((s) => s.quality)
      .where((q) => videos.every((v) => streamFor(v.$2, q) != null));
  if (qualities.isEmpty) {
    Messages.show(t('No video streams available'));
    return null;
  }
  final String? quality = await showTvPicker<String>(
    context,
    title: t('Quality'),
    options: [for (final String q in qualities.toList().reversed) TvPickerOption(q, q)],
  );
  if (quality == null) return null;
  return [
    for (final (FilmVoice voice, FilmVideo video) in videos)
      DownloadLink(
        stream: streamFor(video, quality)!,
        voice: voice,
        subtitles: video.subtitles,
        seasonId: voice.lastSeasonId,
        episodeId: voice.lastEpisodeId,
      ),
  ];
}

Future<T?> _showSelector<T>(BuildContext context, Widget selector) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: t('Search voice'),
    barrierColor: const Color(0x99000000),
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (context, animation, secondaryAnimation) => selector,
    transitionBuilder: (context, animation, secondaryAnimation, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}

/// Whether [film] was watched here far enough to go on with (RN
/// shouldDisplayContinueWatching).
bool canResume(WidgetRef ref, Film film) {
  if (film.isPendingRelease || film.isRestricted) return false;
  final PlayerStorage storage = ref.read(playerStorageProvider);
  final last = storage.lastWatched(film.id);
  return last != null &&
      storage.hasProgress(film.id) &&
      film.voices.any((v) => v.id == last.voiceId);
}

/// The voice (and episode) watched last, ready to play (RN continueWatching). Null when
/// it is not known which episode that was.
Future<PlaySelection?> resumeSelection(
  BuildContext context,
  WidgetRef ref, {
  required Film film,
}) async {
  final api = ref.read(apiProvider);
  final last = ref.read(playerStorageProvider).lastWatched(film.id);
  if (last == null) return null;
  FilmVoice voice = film.voices.firstWhere((v) => v.id == last.voiceId);

  final FilmVideo video;
  if (!film.hasSeasons) {
    video = await api.getFilmStreamsByVoice(film, voice);
  } else {
    // An account keeps the episode on the site, and may have moved on elsewhere; the page
    // only says so for the active voice.
    final bool account = api.isSignedIn && !ref.read(configProvider).isLocalLibrary;
    final bool known = account &&
        // Not told yet what was watched here (a download, without a connection).
        !ref.read(watchLogProvider).isPending(film.id) &&
        (voice.lastSeasonId?.isNotEmpty ?? false) &&
        (voice.lastEpisodeId?.isNotEmpty ?? false);
    final String? seasonId = known ? voice.lastSeasonId : last.seasonId;
    final String? episodeId = known ? voice.lastEpisodeId : last.episodeId;
    if (seasonId == null || seasonId.isEmpty || episodeId == null || episodeId.isEmpty) {
      Messages.show(t('Current season or episode not saved.'));
      return null;
    }
    // The player needs the seasons for its next/previous episode buttons.
    if (voice.seasons.isEmpty) voice = await api.getFilmSeasons(film, voice);
    voice = voice.copyWith(lastSeasonId: seasonId, lastEpisodeId: episodeId);
    video = await api.getFilmStreamsByEpisodeId(film, voice, seasonId, episodeId);
  }
  if (!context.mounted) return null;
  return _finish(context, ref, film, video, voice);
}

/// The last step of a selection: tell the site what is being watched, and ask for the
/// quality when the settings say so.
Future<PlaySelection?> _finish(
  BuildContext context,
  WidgetRef ref,
  Film film,
  FilmVideo video,
  FilmVoice voice, {
  bool offline = false,
}) async {
  if (video.streams.isEmpty) {
    Messages.show(t('No video streams available'));
    return null;
  }

  final DeviceConfig config = ref.read(configProvider);
  ref.read(watchLogProvider).report(film, voice);

  if (!config.flag('playerAskQuality') || (offline && video.streams.length == 1)) {
    return PlaySelection(video: video, voice: voice);
  }

  final String? quality = await showTvPicker<String>(
    context,
    title: t('Quality'),
    options: [
      for (final FilmStream stream in video.streams.reversed)
        TvPickerOption(stream.quality, stream.quality),
    ],
  );
  if (quality == null) return null;
  return PlaySelection(video: video, voice: voice, quality: quality);
}

enum _Mode { play, offline, download }

class _VideoSelector extends ConsumerStatefulWidget {
  const _VideoSelector({required this.film, this.initialVoice, required this.mode});

  final Film film;
  final FilmVoice? initialVoice;
  final _Mode mode;

  @override
  ConsumerState<_VideoSelector> createState() => _VideoSelectorState();
}

class _VideoSelectorState extends ConsumerState<_VideoSelector> {
  late FilmVoice _voice;
  String? _seasonId;
  String? _episodeId;
  bool _loading = false;
  bool _markPremium = false;
  bool _hidePremium = false;
  Map<String, Object?>? _savedTime;

  /// The episodes marked for download, as (season, episode).
  final Set<(String, String)> _marked = {};

  Film get _film => widget.film;
  bool get _offline => widget.mode == _Mode.offline;
  bool get _downloading => widget.mode == _Mode.download;

  /// Seasons/episodes are only shown for series; movies get a plain list of voices.
  bool get _isSeries => _film.hasSeasons;

  @override
  void initState() {
    super.initState();
    _markPremium = ref.read(markPremiumVoicesProvider);
    _hidePremium = ref.read(configProvider).flag('hidePremiumVoices');
    final List<FilmVoice> voices = _visibleVoices.isEmpty ? _film.voices : _visibleVoices;
    _voice = widget.initialVoice ??
        voices.firstWhere((v) => v.isActive, orElse: () => voices.first);
    _seasonId = _voice.lastSeasonId;
    _episodeId = _voice.lastEpisodeId;
    _savedTime = ref.read(playerStorageProvider).load(_film.id);
    if (!_offline || ref.read(isConnectedProvider)) unawaited(_pullSavedTime());

    if (_offline) _selectLastWatched();

    if (_isSeries && _voice.seasons.isEmpty && _visibleVoices.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadSeasons(_voice));
    }
  }

  /// The episodes' progress made on other devices.
  Future<void> _pullSavedTime() async {
    if (!await ref.read(timeShareProvider).pull(_film.id) || !mounted) return;
    setState(() => _savedTime = ref.read(playerStorageProvider).load(_film.id));
  }

  /// Of what is downloaded; its first episode when that is not there.
  void _selectLastWatched() {
    final last = ref.read(playerStorageProvider).lastWatched(_film.id);
    if (last != null && widget.initialVoice == null) {
      _voice = _film.voices.firstWhere((v) => v.id == last.voiceId, orElse: () => _voice);
      _seasonId = last.seasonId;
      _episodeId = last.episodeId;
    }
    if (!(_season?.episodes.any((e) => e.episodeId == _episodeId) ?? false)) _selectFirstEpisode();
  }

  void _selectFirstEpisode() {
    final Season? first = _voice.seasons.firstOrNull;
    _seasonId = first?.seasonId;
    _episodeId = first?.episodes.firstOrNull?.episodeId;
  }

  /// The film's voices without the ones the settings hide; not without the one playing.
  List<FilmVoice> get _visibleVoices => !_hidePremium
      ? _film.voices
      : [
          for (final FilmVoice v in _film.voices)
            if (!_isMarkedPremium(v) || v.identifier == widget.initialVoice?.identifier) v,
        ];

  /// Whether an account has premium may be found out with the list open already.
  void _onMarkPremium(bool? previous, bool markPremium) {
    _markPremium = markPremium;
    final List<FilmVoice> voices = _visibleVoices;
    if (voices.isEmpty || voices.any((v) => v.identifier == _voice.identifier)) return;
    if (_isSeries) {
      _loadSeasons(voices.first);
    } else {
      setState(() => _voice = voices.first);
    }
  }

  List<FilmVoice> get _sortedVoices {
    final List<FilmVoice> voices = _visibleVoices;
    final List<VoiceRating> ratings = _film.voiceRating;
    if (!ref.read(configProvider).flag('sortVoicesByRating') || ratings.isEmpty) return voices;

    double rating(FilmVoice voice) {
      for (final VoiceRating r in ratings) {
        if (r.title == voice.title) return r.rating;
      }
      return 0;
    }

    return [...voices]..sort((a, b) => rating(b).compareTo(rating(a)));
  }

  Season? get _season {
    for (final Season season in _voice.seasons) {
      if (season.seasonId == _seasonId) return season;
    }
    return null;
  }

  Future<T?> _busy<T>(Future<T> Function() task) async {
    if (_loading) return null;
    setState(() => _loading = true);
    try {
      return await task();
    } catch (error) {
      Messages.error(error);
      return null;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadSeasons(FilmVoice voice) async {
    final FilmVoice? updated =
        await _busy(() => ref.read(apiProvider).getFilmSeasons(_film, voice));
    if (updated == null || !mounted) return;
    setState(() {
      // The other voice may not have the same episodes.
      _marked.clear();
      _voice = updated;
      final Season? first = updated.seasons.isEmpty ? null : updated.seasons.first;
      final bool keep = updated.seasons.any((s) => s.seasonId == updated.lastSeasonId);
      _seasonId = keep ? updated.lastSeasonId : first?.seasonId;
      _episodeId = keep
          ? updated.lastEpisodeId
          : (first == null || first.episodes.isEmpty ? null : first.episodes.first.episodeId);
    });
  }

  Future<void> _selectVoice(FilmVoice voice) async {
    if (_offline) {
      setState(() {
        _voice = voice;
        if (_season == null) _selectFirstEpisode();
      });
      if (!_isSeries && voice.video != null) await _complete(voice.video!, voice);
      return;
    }
    if (_isSeries) {
      await _loadSeasons(voice);
      return;
    }
    setState(() => _voice = voice);
    final FilmVideo? video =
        await _busy(() => ref.read(apiProvider).getFilmStreamsByVoice(_film, voice));
    if (video != null) await _complete(video, voice);
  }

  Future<void> _selectEpisode(Episode episode) async {
    final String seasonId = _seasonId ?? '1';
    if (_downloading) {
      final (String, String) key = (seasonId, episode.episodeId);
      setState(() => _marked.contains(key) ? _marked.remove(key) : _marked.add(key));
      return;
    }
    setState(() => _episodeId = episode.episodeId);
    final FilmVideo? video = _offline
        ? episode.video
        : await _busy(
            () => ref
                .read(apiProvider)
                .getFilmStreamsByEpisodeId(_film, _voice, seasonId, episode.episodeId),
          );
    if (video == null) return;
    await _complete(video, _voice.copyWith(lastSeasonId: seasonId, lastEpisodeId: episode.episodeId));
  }

  Future<void> _complete(FilmVideo video, FilmVoice voice) async {
    if (!mounted) return;
    if (_downloading) return _completeDownload([(voice, video)]);
    final PlaySelection? selection =
        await _finish(context, ref, _film, video, voice, offline: _offline);
    if (selection != null && mounted) Navigator.of(context).pop(selection);
  }

  Future<void> _completeDownload(List<(FilmVoice, FilmVideo)> videos) async {
    final List<DownloadLink>? links = await _pickDownloads(context, videos);
    if (links != null && mounted) Navigator.of(context).pop(links);
  }

  /// One request after another, like a user would: the site limits how often it is asked.
  Future<void> _downloadMarked() async {
    if (_marked.isEmpty) {
      Messages.show(t('No episodes selected'));
      return;
    }
    final FilmVoice voice = _voice;
    // In the order they are listed, not the one they were marked in.
    final List<(String, String)> episodes = [
      for (final Season season in voice.seasons)
        for (final Episode episode in season.episodes)
          if (_marked.contains((season.seasonId, episode.episodeId)))
            (season.seasonId, episode.episodeId),
    ];
    final List<(FilmVoice, FilmVideo)>? videos = await _busy(() async {
      final api = ref.read(apiProvider);
      return [
        for (final (String seasonId, String episodeId) in episodes)
          if (mounted)
            (
              voice.copyWith(lastSeasonId: seasonId, lastEpisodeId: episodeId),
              await api.getFilmStreamsByEpisodeId(_film, voice, seasonId, episodeId),
            ),
      ];
    });
    if (videos != null && videos.isNotEmpty && mounted) await _completeDownload(videos);
  }

  Future<void> _pickVoice() async {
    final FilmVoice? voice = await showTvPicker<FilmVoice>(
      context,
      title: t('Search voice'),
      options: [for (final v in _sortedVoices) _voiceOption(v, v)],
      selected: _film.voices.firstWhere(
        (v) => v.identifier == _voice.identifier,
        orElse: () => _voice,
      ),
    );
    if (voice != null && voice.identifier != _voice.identifier) await _selectVoice(voice);
  }

  /// A downloaded voice plays without premium.
  bool _isMarkedPremium(FilmVoice voice) => voice.isPremium && !_offline && _markPremium;

  /// RN calculateProgressThreshold: a sliver watched is nothing, nearly all of it is all.
  static double _threshold(double progress) {
    if (progress < 3) return 0;
    if (100 - progress < 3) return 100;
    return progress;
  }

  double _episodeProgress(String seasonId, String episodeId) => _threshold(
        ref.read(playerStorageProvider).progress(
              _voice.copyWith(lastSeasonId: seasonId, lastEpisodeId: episodeId),
              _savedTime,
            ),
      );

  double _seasonProgress(Season season) {
    if (season.episodes.isEmpty) return 0;
    double total = 0;
    for (final Episode e in season.episodes) {
      total += _episodeProgress(season.seasonId, e.episodeId);
    }
    return total / season.episodes.length;
  }

  /// RN sizes on a phone, which grow a little with its width (moderateScale).
  double _phoneScale = 1;
  bool _isTV = true;

  @override
  Widget build(BuildContext context) {
    ref.listen(markPremiumVoicesProvider, _onMarkPremium);
    _markPremium = ref.watch(markPremiumVoicesProvider);
    _isTV = ref.watch(isTvProvider);
    if (_isTV) return _buildTv();
    _phoneScale = phoneScaleOf(context);
    return PhonePanel(
      cover: _loading ? const _Busy() : null,
      // Four episodes fit next to each other.
      sideWidth: _isSeries ? 360 * _phoneScale : 320,
      child: _visibleVoices.isEmpty
          ? const _AllHidden()
          : _isSeries
          ? _buildSeries()
          : _buildVoices(),
    );
  }

  /// A small panel at the right (RN PlayerVideoSelector on TV): as wide as four episodes, and
  /// of one height, so that it stays put while another voice loads.
  Widget _buildTv() {
    return TvSidePanel(
      cover: _loading ? const _Busy() : null,
      child: _visibleVoices.isEmpty
          ? const _AllHidden()
          : _isSeries
          ? SizedBox(
              height: 284,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 288, maxWidth: 420),
                child: IntrinsicWidth(child: _buildSeries()),
              ),
            )
          : _buildVoices(),
    );
  }

  Widget _buildVoices() => TvOptionList<String>(
    title: t('Search voice'),
    options: [for (final FilmVoice v in _sortedVoices) _voiceOption(v, v.identifier)],
    selected: _voice.identifier,
    phone: !_isTV,
    onSelect: (id) => _selectVoice(_film.voices.firstWhere((v) => v.identifier == id)),
    action: _ratingsButton(size: _isTV ? 28 : 36),
  );

  Widget _buildSeries() {
    final List<Season> seasons = _voice.seasons;
    final bool showSeasons = !(seasons.length == 1 && seasons.first.isOnlyEpisodes);
    final Season? season = _season;
    return TvFocusRegion(
      debugLabel: 'series',
      rowNavigation: true,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_downloading && seasons.isNotEmpty) ...[
              Align(alignment: Alignment.centerLeft, child: _downloadButton()),
              const SizedBox(height: 10),
            ],
            if (_film.voices.length > 1) ...[
              Row(
                spacing: 4,
                children: [
                  // All the room there is, without a long name making the panel wider.
                  Expanded(
                    child: SizedBox(
                      width: 0,
                      child: _VoiceButton(
                        voice: _voice,
                        premium: _isMarkedPremium(_voice),
                        phoneScale: _isTV ? null : _phoneScale,
                        onSelect: _pickVoice,
                      ),
                    ),
                  ),
                  ?_ratingsButton(),
                ],
              ),
              const SizedBox(height: 10),
            ],
            if (showSeasons) ..._rowsOfFour([
              for (final Season s in seasons) (s.name, _seasonButton(s)),
            ]),
            if (season != null) ...[
              if (showSeasons)
                Padding(
                  padding: EdgeInsets.only(top: _isTV ? 0 : 4, bottom: 10),
                  child: Divider(height: 2, thickness: 2, color: AppColors.border),
                ),
              ..._rowsOfFour([
                for (final Episode e in season.episodes) (e.name, _episodeButton(season, e)),
              ]),
            ],
          ],
        ),
      ),
    );
  }

  Iterable<Widget> _rowsOfFour(List<(String, Widget)> buttons) sync* {
    final double gap = _isTV ? 10 : 5;
    for (int i = 0; i < buttons.length; i += 4) {
      final List<(String, Widget)> row = buttons.sublist(i, math.min(i + 4, buttons.length));
      // The gaps are in the children, as a Wrap leaves its own out of the width it asks for.
      final List<Widget> children = [
        for (final (int index, (_, Widget button)) in row.indexed)
          Padding(
            padding: EdgeInsets.only(right: _isTV || index < 3 ? gap : 0),
            child: button,
          ),
      ];
      // "Серия 100" on a narrow phone gets a little smaller rather than going to the next
      // line; longer names do need the room.
      final bool short = row.every((b) => b.$1.length <= 10);
      yield Padding(
        padding: EdgeInsets.only(bottom: gap),
        child: !_isTV && short
            ? FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(mainAxisSize: MainAxisSize.min, children: children),
              )
            : Wrap(runSpacing: gap, children: children),
      );
    }
  }

  TvPickerOption<T> _voiceOption<T>(FilmVoice voice, T value) => TvPickerOption(
    voice.title,
    value,
    leading: _isMarkedPremium(voice) ? const PremiumIcon() : null,
    trailing: _VoiceFlag.of(voice),
  );

  Widget _downloadButton() => TvButton(
    label: _marked.isEmpty ? t('Download') : '${t('Download')} (${_marked.length})',
    icon: LucideIcons.arrowDownToLine,
    onPressed: _downloadMarked,
  );

  Widget _seasonButton(Season season) => _ProgressButton(
    label: season.name,
    selected: season.seasonId == _seasonId,
    progress: _seasonProgress(season),
    phoneScale: _isTV ? null : _phoneScale,
    onSelect: () => setState(() => _seasonId = season.seasonId),
  );

  Widget _episodeButton(Season season, Episode episode) {
    final bool marked = _marked.contains((season.seasonId, episode.episodeId));
    return _ProgressButton(
      label: episode.name,
      marked: marked,
      selected: _downloading ? marked : episode.episodeId == _episodeId,
      autofocus: episode.episodeId == _episodeId,
      progress: _episodeProgress(season.seasonId, episode.episodeId),
      phoneScale: _isTV ? null : _phoneScale,
      onSelect: () => _selectEpisode(episode),
    );
  }

  /// Opens how popular the voices are, when the site says so.
  Widget? _ratingsButton({double size = 40}) => _film.voiceRating.isEmpty
      ? null
      : TvRoundButton(
          icon: LucideIcons.circleQuestionMark,
          size: size,
          onPressed: () => showVoiceRatings(context, _film),
        );
}

/// In place of the voices when all of them need premium, and such are hidden.
class _AllHidden extends StatelessWidget {
  const _AllHidden();

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(maxWidth: 300),
    padding: const EdgeInsets.all(12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        Text(
          t('No available voices'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        Text(
          t('Paid voices are hidden. You can show them in player settings.'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
        TvButton(label: t('OK'), autofocus: true, onPressed: () => Navigator.of(context).pop()),
      ],
    ),
  );
}

/// Covers the selector while something is fetched.
class _Busy extends StatelessWidget {
  const _Busy();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0x88000000),
    child: Center(child: CircularProgressIndicator(color: AppColors.secondary)),
  );
}

/// The language of a voice, for the ones the site marks with a flag.
class _VoiceFlag extends StatelessWidget {
  const _VoiceFlag(this.url);

  static Widget? of(FilmVoice voice) => switch (voice.img) {
        final String url when url.isNotEmpty => _VoiceFlag(url),
        _ => null,
      };

  final String url;

  @override
  Widget build(BuildContext context) => Image(
    image: CachedNetworkImageProvider(url),
    width: 20,
    errorBuilder: (context, error, stack) => const SizedBox.shrink(),
  );
}

/// The current voice of a series; opens the voice picker.
class _VoiceButton extends StatelessWidget {
  const _VoiceButton({
    required this.voice,
    required this.premium,
    required this.phoneScale,
    required this.onSelect,
  });

  final FilmVoice voice;
  final bool premium;

  /// Null on a TV.
  final double? phoneScale;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final double? scale = phoneScale;
    final BorderRadius radius = BorderRadius.circular(scale == null ? 12 : 9);
    return TvFocusable(
      onSelect: onSelect,
      ripple: radius,
      builder: (context, focused) {
        final Color color = focused ? AppColors.textFocused : AppColors.text;
        return Container(
          height: 40,
          padding: EdgeInsets.symmetric(horizontal: scale == null ? 16 : 9),
          decoration: BoxDecoration(
            color: focused
                ? AppColors.focused
                : scale == null
                ? AppColors.surfaceHigh
                : AppColors.chip,
            borderRadius: radius,
          ),
          child: Row(
            spacing: 8,
            children: [
              Icon(LucideIcons.plus, size: 20, color: color),
              if (premium) const PremiumIcon(),
              Flexible(
                child: Text(
                  voice.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: color),
                ),
              ),
              ?_VoiceFlag.of(voice),
            ],
          ),
        );
      },
    );
  }
}

/// A season or episode pill. What was watched is drawn as a blue outline running around
/// the pill from the left, like the RN app's timeline: the rest of the outline is covered
/// by a mask in the pill's own colour.
class _ProgressButton extends StatelessWidget {
  const _ProgressButton({
    required this.label,
    required this.selected,
    required this.progress,
    required this.onSelect,
    required this.phoneScale,
    this.autofocus = false,
    this.marked = false,
  });

  final String label;
  final bool selected;
  final bool autofocus;

  /// Picked for download.
  final bool marked;

  /// 0..100.
  final double progress;

  /// Null on a TV.
  final double? phoneScale;
  final VoidCallback onSelect;

  static const BorderRadius _radius = BorderRadius.all(Radius.circular(18));

  @override
  Widget build(BuildContext context) {
    final double? scale = phoneScale;
    final bool phone = scale != null;
    return TvFocusable(
      autofocus: autofocus,
      onSelect: onSelect,
      ripple: _radius,
      builder: (context, focused) {
        final Color background = focused
            ? AppColors.focused
            : marked && phone
                ? AppColors.secondary
                : selected
                    ? AppColors.primary
                    : phone
                        ? AppColors.chip
                        : AppColors.surfaceHigh;
        final Color color = focused
            ? AppColors.textFocused
            : phone && marked
                ? AppColors.textOnContrast
                : phone && selected
                    ? AppColors.textOnTertiary
                    : AppColors.text;
        return ClipRRect(
          borderRadius: _radius,
          child: Stack(
            children: [
              if (progress > 0) ...[
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: background,
                      borderRadius: _radius,
                      border: Border.all(color: AppColors.progress, width: 2),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: FractionallySizedBox(
                    alignment: Alignment.centerRight,
                    widthFactor: (100 - progress) / 100,
                    child: ColoredBox(color: background),
                  ),
                ),
              ],
              Container(
                constraints: const BoxConstraints(minWidth: 56),
                padding: scale == null
                    ? const EdgeInsets.symmetric(horizontal: 16, vertical: 9)
                    : EdgeInsets.all(8 * scale),
                decoration: progress > 0
                    ? null
                    : BoxDecoration(color: background, borderRadius: _radius),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 6,
                  children: [
                    if (marked)
                      Icon(
                        LucideIcons.circleCheck,
                        size: 16,
                        color: color,
                      ),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, color: color),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
