import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../app/routes.dart';
import '../core/config.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/links.dart';
import '../core/local_library.dart';
import '../core/messages.dart';
import '../core/network.dart';
import '../core/session.dart';
import '../downloads/download_models.dart';
import '../downloads/downloads.dart';
import '../player/player_storage.dart';
import '../player/time_share.dart';
import '../player/video_selector.dart';
import '../theme.dart';
import '../tv/tv_focus_region.dart';
import '../tv/tv_focusable.dart';
import '../tv/tv_scroll.dart';
import '../widgets/bookmarks_dialog.dart';
import '../widgets/comments/comments_panel.dart';
import '../widgets/comments/phone_comments.dart';
import '../widgets/film_card_tile.dart';
import '../widgets/film_pager.dart' show isFilmHidden;
import '../widgets/login_form.dart';
import '../widgets/lumen_icons.dart';
import '../widgets/poster_image.dart';
import '../widgets/skeleton.dart';
import '../widgets/tv_button.dart';
import '../widgets/tv_dialog.dart';
import '../widgets/tv_picker.dart';
import 'actor_screen.dart';
import 'category_screen.dart';
import 'film_sections.dart';
import 'phone_film_view.dart';
import 'player_screen.dart';
import 'trailer_screen.dart';

const double _hPadding = 24;
const double _sectionRadius = 16;
const double _relatedCardWidth = 120;

/// Film details, TV layout of the RN FilmScreen: an action row on top, the poster next
/// to an info card, then the actors, the franchise, the episode schedule, the lists the
/// film is in and related films.
///
/// A placeholder layout is shown until the film page has loaded; everything on the
/// page (the poster included) comes from that page.
class FilmScreen extends ConsumerStatefulWidget {
  const FilmScreen({super.key, required this.card});

  final FilmCard card;

  @override
  ConsumerState<FilmScreen> createState() => _FilmScreenState();
}

class _FilmScreenState extends ConsumerState<FilmScreen> {
  Film? _film;
  Object? _error;

  /// The page's blocks, top to bottom. Up/Down at a block's edge move to the next one
  /// that has something to focus, instead of to whatever is geometrically below: the
  /// info card's chips sit right of the poster, so a plain search from the Watch button
  /// would skip them for the actors row.
  final GlobalKey<TvFocusRegionState> _actionsKey = GlobalKey(debugLabel: 'film-actions');
  final GlobalKey<TvFocusRegionState> _infoKey = GlobalKey(debugLabel: 'film-info');
  final GlobalKey<TvFocusRegionState> _actorsKey = GlobalKey(debugLabel: 'film-actors');
  final GlobalKey<TvFocusRegionState> _franchiseKey = GlobalKey(debugLabel: 'film-franchise');
  final GlobalKey<TvFocusRegionState> _scheduleKey = GlobalKey(debugLabel: 'film-schedule');
  final GlobalKey<TvFocusRegionState> _listsKey = GlobalKey(debugLabel: 'film-lists');
  final GlobalKey<TvFocusRegionState> _relatedKey = GlobalKey(debugLabel: 'film-related');
  late final List<GlobalKey<TvFocusRegionState>> _blocks = [
    _actionsKey,
    _infoKey,
    _actorsKey,
    _franchiseKey,
    _scheduleKey,
    _listsKey,
    _relatedKey,
  ];

  bool _onBlockEdge(GlobalKey<TvFocusRegionState> from, TraversalDirection direction) {
    final int step = switch (direction) {
      TraversalDirection.down => 1,
      TraversalDirection.up => -1,
      _ => 0,
    };
    if (step == 0) return false;
    for (int i = _blocks.indexOf(from) + step; i >= 0 && i < _blocks.length; i += step) {
      // Coming from below lands on the block's last item (e.g. the country chip).
      if (_blocks[i].currentState?.requestEntry(fromEnd: step < 0) ?? false) return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  bool _backdropAsked = false;

  /// The poster of the list the film was opened from is most likely here already: on a phone
  /// it is behind the page from the first moment on.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_backdropAsked || widget.card.poster.isEmpty || ref.read(isTvProvider)) return;
    _backdropAsked = true;
    precacheImage(backdropImage(widget.card.poster), context, onError: (_, _) {});
  }

  Future<void> _load() async {
    if (_error != null) setState(() => _error = null);
    try {
      Film film = await ref.read(apiProvider).getFilm(widget.card.link);
      if (ref.read(configProvider).isLocalLibrary) {
        film = ref.read(localScheduleMarksProvider).apply(film);
      }
      // a signed-in account tracks what was watched on the site, the page says so already;
      // unless it was requested as the second account or a guest, whose progress is not the
      // user's
      final api = ref.read(apiProvider);
      if (!api.isFilmPageOwn || ref.read(configProvider).isLocalLibrary) {
        film = await _withSavedVoice(film);
      }
      if (mounted) setState(() => _film = film);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  /// Marks the voice (and episode) last watched on this device as the active one, so Watch
  /// opens where playback left off (RN updateFilmVoiceData).
  Future<Film> _withSavedVoice(Film film) async {
    final last = ref.read(playerStorageProvider).lastWatched(film.id);
    if (last == null || !film.voices.any((v) => v.id == last.voiceId)) return film;

    final List<FilmVoice> voices = [
      for (final FilmVoice voice in film.voices)
        voice.id == last.voiceId
            ? voice.copyWith(
                isActive: true,
                lastSeasonId: last.seasonId,
                lastEpisodeId: last.episodeId,
              )
            : voice.copyWith(isActive: false),
    ];

    final int active = voices.indexWhere((v) => v.isActive);
    if (film.hasSeasons && voices[active].seasons.isEmpty) {
      try {
        final FilmVoice loaded = await ref.read(apiProvider).getFilmSeasons(film, voices[active]);
        voices[active] = loaded.copyWith(
          isActive: true,
          lastSeasonId: last.seasonId,
          lastEpisodeId: last.episodeId,
        );
      } catch (_) {
        // the selector loads the seasons itself when they are missing
      }
    }
    return film.withVoices(voices);
  }

  Future<void> _openBookmarks() async {
    final Film? film = _film;
    if (film == null) return;
    if (!ref.read(configProvider).isLocalLibrary &&
        !ref.read(sessionProvider) &&
        !await showLoginDialog(context)) {
      return;
    }
    if (!mounted) return;
    await showBookmarksDialog(
      context,
      film: film,
      onChanged: (bookmarks) => _onBookmarksChanged(film.id, bookmarks),
    );
  }

  void _onBookmarksChanged(String filmId, List<Bookmark> bookmarks) {
    // In the local mode they are read from the library as the page is built.
    if (ref.read(configProvider).isLocalLibrary) return;
    if (mounted && _film?.id == filmId) setState(() => _film = _film!.withBookmarks(bookmarks));
  }

  /// The voice played last from this screen, so the selector opens on it again.
  FilmVoice? _lastVoice;

  void _onVoiceChanged(FilmVoice voice) {
    final Film? film = _film;
    if (film == null || !mounted) return;
    setState(() {
      _lastVoice = voice;
      _film = film.withVoices([
        for (final FilmVoice v in film.voices)
          v.identifier == voice.identifier ? voice.copyWith(isActive: true) : v.copyWith(isActive: false),
      ]);
    });
  }

  Future<void> _watch() async {
    final Film? film = _film;
    if (film == null) return;
    final PlaySelection? selection =
        await showVideoSelector(context, ref, film: film, voice: _lastVoice);
    if (!mounted) return;
    if (selection != null) return _play(film, selection);
    // It may have fetched positions from other devices: there is something to continue then.
    setState(() {});
  }

  /// Null when there is nothing to reset (or the setting is off).
  VoidCallback? _onReset(Film film) =>
      ref.watch(configProvider.select((c) => c.flag('isResetProgressBtnEnabled'))) &&
              ref.read(playerStorageProvider).hasProgress(film.id)
          ? _resetProgress
          : null;

  /// Every episode plays from its start again, for watching a series a second time.
  Future<void> _resetProgress() async {
    final Film? film = _film;
    if (film == null) return;
    final bool confirmed = await showTvConfirm(
      context,
      title: t('Reset timecodes?'),
      message: film.hasSeasons
          ? t('All episodes will start from the beginning. Saved positions cannot be restored.')
          : t('It will start from the beginning. The saved position cannot be restored.'),
      confirmLabel: t('Reset'),
    );
    if (!confirmed || !mounted) return;
    final DateTime now = DateTime.now();
    ref.read(playerStorageProvider).reset(film.id, now);
    ref.read(timeShareProvider).reset(film.id, now);
    setState(() {});
    Messages.show(t('Timecodes are reset'));
    if (!ref.read(isTvProvider)) return;
    // The button that was pressed is gone.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _actionsKey.currentState?.requestEntry();
    });
  }

  /// True while Continue Watching fetches its streams.
  bool _resuming = false;

  /// Plays on from where it was left, without asking for a voice or an episode.
  Future<void> _continueWatching() async {
    final Film? film = _film;
    if (film == null || _resuming) return;
    if (!canResume(ref, film)) return _watch();
    setState(() => _resuming = true);
    PlaySelection? selection;
    try {
      selection = await resumeSelection(context, ref, film: film);
    } catch (error) {
      Messages.error(error);
    } finally {
      if (mounted) setState(() => _resuming = false);
    }
    if (selection != null && mounted) await _play(film, selection);
  }

  Future<void> _play(Film film, PlaySelection selection) async {
    _onVoiceChanged(selection.voice);
    // over the whole shell (drawer included): the player is full screen
    await Navigator.of(context, rootNavigator: true).push(tvRoute<void>(PlayerScreen(
      film: _film ?? film,
      video: selection.video,
      voice: selection.voice,
      quality: selection.quality,
      onVoiceChanged: _onVoiceChanged,
      onBookmarksChanged: (bookmarks) => _onBookmarksChanged(film.id, bookmarks),
    ), safeArea: false));
    // Something was watched: Continue Watching may have become possible.
    if (mounted) setState(() {});
  }

  Future<void> _download() async {
    final Film? film = _film;
    if (film == null) return;
    final DownloadsNotifier downloads = ref.read(downloadsProvider.notifier);
    final List<DownloadLink>? links = await showDownloadSelector(context, ref, film: film);
    if (links == null || links.isEmpty) return;
    try {
      await downloads.download(film, links);
    } catch (error) {
      Messages.error(error);
    }
  }

  void _openComments() {
    final Film? film = _film;
    if (film == null) return;
    if (ref.read(isTvProvider)) {
      showCommentsDialog(context, film: film);
    } else {
      showPhoneComments(context, film: film);
    }
  }

  void _share() {
    final Film? film = _film;
    if (film == null) return;
    shareFilm(ref.read(apiProvider), film);
  }

  void _openSchedule() {
    final show = ref.read(isTvProvider) ? showScheduleDialog : showScheduleSheet;
    show(context, schedule: () => _film!.schedule, onToggle: _toggleSchedule);
  }

  void _openTrailer() {
    final Film? film = _film;
    if (film == null) return;
    Navigator.of(context, rootNavigator: true).push(tvRoute<void>(TrailerScreen(film: film)));
  }

  Future<void> _rate() async {
    final Film? film = _film;
    if (film == null) return;
    final int? rating = await showTvPicker<int>(
      context,
      title: t('Rate'),
      options: [for (int i = 10; i >= 1; i--) TvPickerOption('$i', i)],
    );
    if (rating == null || !mounted) return;
    try {
      final RatingResult result = await ref.read(apiProvider).postRating(film.id, rating);
      if (!mounted) return;
      setState(() => _film = _film!.copyWith(
            isRatingPosted: true,
            mainRating: Rating(
              text: '${result.num} (${result.votes})',
              name: 'Rezka',
              rating: result.num,
              votes: result.votes,
            ),
          ));
    } catch (error) {
      Messages.error(error);
    }
  }

  void _setScheduleWatched(String id, bool watched) {
    setState(() => _film = _film!.copyWith(schedule: [
          for (final Schedule season in _film!.schedule)
            Schedule(name: season.name, items: [
              for (final ScheduleItem item in season.items)
                item.id == id ? item.withWatched(watched) : item,
            ]),
        ]));
  }

  Future<bool> _toggleSchedule(ScheduleItem item) async {
    if (ref.read(configProvider).isLocalLibrary) {
      ref.read(localScheduleMarksProvider).set(_film!.id, item.id, !item.isWatched);
      _setScheduleWatched(item.id, !item.isWatched);
      return true;
    }
    if (!ref.read(sessionProvider)) {
      Messages.show(t('Sign In to an Account'));
      return false;
    }
    try {
      await ref.read(apiProvider).saveScheduleWatch(item.id);
    } catch (error) {
      Messages.error(error);
      return false;
    }
    if (mounted) _setScheduleWatched(item.id, !item.isWatched);
    return true;
  }

  void _openFranchise(FranchiseItem item) => _openFilm(FilmCard(
        id: '',
        link: item.link,
        type: FilmType.film,
        poster: '',
        title: item.name,
        subtitle: '',
      ));

  void _openFilm(FilmCard card) {
    Navigator.of(context).push(tvRoute<void>(FilmScreen(card: card), safeArea: false));
  }

  void _openPerson(ActorCard person) {
    final String? link = person.link;
    if (link == null || link.isEmpty) return;
    Navigator.of(context).push(tvRoute<void>(ActorScreen(link: link), safeArea: false));
  }

  void _openCategory(String link) {
    if (link.isEmpty) return;
    Navigator.of(context).push(tvRoute<void>(CategoryScreen(link: link), safeArea: false));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(reconnectProvider, (_, _) {
      if (_error != null) _load();
    });
    // Whether it can be watched, and in which voices, depends on who asked for the page.
    ref.listen(configProvider.select((c) => c.flag('videosWithoutAccount')), (_, _) {
      _lastVoice = null;
      _load();
    });
    if (!ref.watch(isTvProvider)) return Scaffold(body: _buildPhone());
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final double posterWidth = (constraints.maxWidth * 0.27).clamp(160, 320);
          final Film? film = _film;
          final Object? error = _error;
          if (film != null) return _buildFilm(film, posterWidth);
          if (error != null) return _ErrorView(error: error, onRetry: _load);
          return _FilmSkeleton(posterWidth: posterWidth);
        },
      ),
    );
  }

  /// In the local mode the page's own bookmarks are the account's, not the user's.
  Film _watchBookmarks(Film loaded) => ref.watch(configProvider.select((c) => c.isLocalLibrary))
      ? loaded.withBookmarks(ref.watch(localBookmarksProvider).forFilm(loaded.id))
      : loaded;

  Widget _buildPhone() {
    final Film? loaded = _film;
    if (loaded == null) {
      final Object? error = _error;
      return PhoneFilmPlaceholder(
        error: error == null ? null : _ErrorView(error: error, onRetry: _load),
      );
    }
    final Film film = _watchBookmarks(loaded);
    final bool showContinue =
        ref.watch(configProvider.select((c) => c.flag('isContinueBtnEnabled')));
    final String listPoster = widget.card.poster;
    return PhoneFilmView(
      film: film,
      backdrop: listPoster.isEmpty ? film.poster : listPoster,
      showVotes: ref.watch(configProvider.select((c) => c.showVotesCount)),
      showAge: ref.watch(configProvider.select((c) => c.showAgeRating)),
      showRelated: ref.watch(configProvider.select((c) => c.showRecommendations)),
      hiddenCountries: ref.watch(configProvider).hiddenCountries,
      actions: FilmActions(
        onWatch: _watch,
        onContinue: showContinue && canResume(ref, film) ? _continueWatching : null,
        resuming: _resuming,
        onReset: _onReset(film),
        onRate: ref.watch(sessionProvider) ? _rate : null,
        onTrailer: _openTrailer,
        onComments: _openComments,
        onBookmark: _openBookmarks,
        onDownload: _download,
        onShare: _share,
        onCategory: _openCategory,
        onPerson: _openPerson,
        onFilm: _openFilm,
        onFranchise: _openFranchise,
        onToggleSchedule: _toggleSchedule,
        onShowSchedule: _openSchedule,
      ),
    );
  }

  Widget _buildFilm(Film loaded, double posterWidth) {
    final Film film = _watchBookmarks(loaded);
    final bool showVotes = ref.watch(configProvider.select((c) => c.showVotesCount));
    final bool showRelated = ref.watch(configProvider.select((c) => c.showRecommendations));
    final bool showAge = ref.watch(configProvider.select((c) => c.showAgeRating));
    final bool showContinue =
        ref.watch(configProvider.select((c) => c.flag('isContinueBtnEnabled')));
    final bool signedIn = ref.watch(sessionProvider);
    final Set<String> hidden = ref.watch(configProvider).hiddenCountries;
    final List<ActorCard> people = [...film.directors, ...film.actors];
    return TvFocusRegion(
      debugLabel: 'film',
      child: CustomScrollView(
        scrollCacheExtent: const ScrollCacheExtent.pixels(400),
        slivers: [
          SliverToBoxAdapter(
            // Focus anywhere in the header (actions, chips) shows the page top instead
            // of pulling the focused widget up to the focus position; a chip low in a
            // long info card still scrolls up just enough to be seen.
            child: TvScrollAnchor(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Actions(
                    regionKey: _actionsKey,
                    onEdge: (direction) => _onBlockEdge(_actionsKey, direction),
                    film: film,
                    onContinue: showContinue && canResume(ref, film) ? _continueWatching : null,
                    onWatch: _watch,
                    onReset: _onReset(film),
                    onComments: _openComments,
                    onTrailer: _openTrailer,
                    onBookmark: _openBookmarks,
                    onDownload: _download,
                    onRate: signedIn ? _rate : null,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(_hPadding, 8, _hPadding, 0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 24,
                      children: [
                        PosterImage(
                          url: film.poster,
                          width: posterWidth,
                          height: posterWidth / kPosterAspect,
                          borderRadius: const BorderRadius.all(Radius.circular(12)),
                        ),
                        Expanded(
                          child: _InfoCard(
                            regionKey: _infoKey,
                            onEdge: (direction) => _onBlockEdge(_infoKey, direction),
                            film: film,
                            showVotes: showVotes,
                            showAge: showAge,
                            onCategory: _openCategory,
                            onPerson: _openPerson,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (people.isNotEmpty)
            SliverToBoxAdapter(
              child: _Section(
                title: t('Actors'),
                child: _HorizontalRow(
                  regionKey: _actorsKey,
                  onEdge: (direction) => _onBlockEdge(_actorsKey, direction),
                  debugLabel: 'actors',
                  height: _ActorTile.height,
                  itemCount: people.length,
                  itemBuilder: (context, index) => _ActorTile(
                    actor: people[index],
                    onSelect: () => _openPerson(people[index]),
                  ),
                ),
              ),
            ),
          if (film.franchise.isNotEmpty)
            SliverToBoxAdapter(
              child: _Section(
                title: t('Franchise'),
                child: _Block(
                  regionKey: _franchiseKey,
                  onEdge: (direction) => _onBlockEdge(_franchiseKey, direction),
                  child: FranchiseList(items: film.franchise, onOpen: _openFranchise),
                ),
              ),
            ),
          if (film.schedule.isNotEmpty)
            SliverToBoxAdapter(
              child: _Section(
                title: t('Schedule'),
                child: _Block(
                  regionKey: _scheduleKey,
                  onEdge: (direction) => _onBlockEdge(_scheduleKey, direction),
                  child: ScheduleSection(
                    schedule: film.schedule,
                    onToggle: _toggleSchedule,
                    onShowAll: _openSchedule,
                  ),
                ),
              ),
            ),
          if (film.includedIn.isNotEmpty || film.fromCollections.isNotEmpty)
            SliverToBoxAdapter(
              child: _Section(
                title: t('Included in'),
                child: _Block(
                  regionKey: _listsKey,
                  onEdge: (direction) => _onBlockEdge(_listsKey, direction),
                  child: IncludedInSection(
                    film: film,
                    onOpen: (item) => _openCategory(item.link),
                  ),
                ),
              ),
            ),
          if (showRelated && film.related.isNotEmpty)
            SliverToBoxAdapter(
              child: _Section(
                title: t('Related'),
                child: _HorizontalRow(
                  regionKey: _relatedKey,
                  onEdge: (direction) => _onBlockEdge(_relatedKey, direction),
                  debugLabel: 'related',
                  height: filmCardHeight(_relatedCardWidth),
                  itemCount: film.related.length,
                  itemBuilder: (context, index) {
                    final FilmCard card = film.related[index];
                    return FilmCardTile(
                      card: card,
                      width: _relatedCardWidth,
                      hidden: isFilmHidden(card, hidden),
                      onSelect: () => _openFilm(card),
                    );
                  },
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
    );
  }
}

/// RN FilmScreen.thumbnail.atv: the action row, the poster and the info card as
/// placeholder boxes.
class _FilmSkeleton extends StatelessWidget {
  const _FilmSkeleton({required this.posterWidth});

  final double posterWidth;

  @override
  Widget build(BuildContext context) {
    final double posterHeight = posterWidth / kPosterAspect;
    return Skeleton(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(_hPadding, 12, _hPadding, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 12,
              children: [
                for (int i = 0; i < 5; i++) const SkeletonBox(width: 110, height: 38, radius: 19),
              ],
            ),
            Row(
              spacing: 24,
              children: [
                SkeletonBox(width: posterWidth, height: posterHeight, radius: 16),
                Expanded(child: SkeletonBox(height: posterHeight, radius: 16)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return TvFocusRegion(
      debugLabel: 'film-error',
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 16,
            children: [
              Text(
                describeError(error),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, color: AppColors.textSecondary),
              ),
              TvButton(label: t('Retry'), icon: LucideIcons.refreshCw, autofocus: true, onPressed: onRetry),
            ],
          ),
        ),
      ),
    );
  }
}

/// The row of actions above the page (Watch, Comments, Trailer...): plain icon + text,
/// a light pill when focused.
class _Actions extends StatelessWidget {
  const _Actions({
    required this.regionKey,
    required this.onEdge,
    required this.film,
    required this.onContinue,
    required this.onWatch,
    required this.onReset,
    required this.onComments,
    required this.onTrailer,
    required this.onBookmark,
    required this.onDownload,
    required this.onRate,
  });

  final Key regionKey;
  final bool Function(TraversalDirection direction) onEdge;
  final Film film;

  /// Null when there is nothing to continue (or the setting is off).
  final VoidCallback? onContinue;
  final VoidCallback onWatch;

  /// Null when there is nothing to reset (or the setting is off).
  final VoidCallback? onReset;
  final VoidCallback onComments;
  final VoidCallback onTrailer;
  final VoidCallback onBookmark;
  final VoidCallback onDownload;

  /// Null when signed out: only an account can rate.
  final VoidCallback? onRate;

  @override
  Widget build(BuildContext context) {
    final bool bookmarked = film.bookmarks?.any((b) => b.isBookmarked ?? false) ?? false;
    return TvFocusRegion(
      key: regionKey,
      debugLabel: 'film-actions',
      onEdge: onEdge,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(_hPadding, 12, _hPadding, 12),
          child: ConstrainedBox(
            // In the middle, for as long as they fit.
            constraints: BoxConstraints(minWidth: constraints.maxWidth - _hPadding * 2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 8,
              children: [
                if (onContinue != null)
                  _ActionButton(
                    icon: LucideIcons.arrowRight,
                    label: t('Continue Watching'),
                    autofocus: true,
                    onPressed: onContinue!,
                  ),
                if (film.isPendingRelease)
                  _ActionButton(
                    icon: LucideIcons.clock,
                    label: t('Coming Soon'),
                    autofocus: onContinue == null,
                    onPressed: () =>
                        Messages.show(t('We are waiting for the film in the good quality')),
                  )
                else if (film.isRestricted)
                  _ActionButton(
                    icon: LucideIcons.shieldOff,
                    label: t('Not available'),
                    autofocus: onContinue == null,
                    onPressed: () => Messages.show(
                      t('Unfortunately, this video is not available in your region'),
                    ),
                  )
                else
                  _ActionButton(
                    icon: LucideIcons.play,
                    label: t('Watch Now'),
                    autofocus: onContinue == null,
                    onPressed: onWatch,
                  ),
                if (onReset != null)
                  _ActionButton(
                    // Or the button after it would inherit the focus when this one goes away.
                    key: const ValueKey('reset'),
                    icon: LucideIcons.rotateCcw,
                    label: t('Reset timecodes'),
                    onPressed: onReset!,
                  ),
                _ActionButton(
                  icon: LucideIcons.messageSquareText,
                  label: t('Comments'),
                  onPressed: onComments,
                ),
                _ActionButton(
                  icon: LucideIcons.clapperboard,
                  label: t('Trailer'),
                  onPressed: onTrailer,
                ),
                _ActionButton(
                  icon: bookmarked ? LucideIcons.bookmarkCheck : LucideIcons.bookmark,
                  label: t('Bookmark'),
                  onPressed: onBookmark,
                ),
                _ActionButton(
                  icon: LucideIcons.download,
                  label: t('Download'),
                  onPressed: onDownload,
                ),
                if (onRate != null)
                  _ActionButton(
                    icon: LucideIcons.star,
                    label: t('Rate'),
                    enabled: !film.isRatingPosted,
                    onPressed: onRate!,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.autofocus = false,
    this.enabled = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool autofocus;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      autofocus: autofocus,
      onSelect: enabled ? onPressed : null,
      builder: (context, focused) {
        final Color color = focused
            ? AppColors.textFocused
            : enabled
                ? AppColors.text
                : AppColors.textSecondary.withValues(alpha: 0.5);
        return AnimatedContainer(
          duration: kFocusAnimation,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: focused ? AppColors.focused : const Color(0x00000000),
            borderRadius: const BorderRadius.all(Radius.circular(24)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              Icon(icon, size: 18, color: color),
              Text(label, style: TextStyle(fontSize: 14, color: color)),
            ],
          ),
        );
      },
    );
  }
}

/// Title, chips, dates, ratings, people and description, on a rounded dark card. Genre,
/// country and director chips are focusable links.
class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.regionKey,
    required this.onEdge,
    required this.film,
    required this.showVotes,
    required this.showAge,
    required this.onCategory,
    required this.onPerson,
  });

  final Key regionKey;
  final bool Function(TraversalDirection direction) onEdge;
  final Film film;
  final bool showVotes;
  final bool showAge;
  final ValueChanged<String> onCategory;
  final ValueChanged<ActorCard> onPerson;

  @override
  Widget build(BuildContext context) {
    final List<Rating> ratings = [...film.ratings, ?film.mainRating];
    final Widget card = Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.backgroundLight,
        border: Border.all(color: AppColors.darkBorder),
        borderRadius: const BorderRadius.all(Radius.circular(_sectionRadius)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Text(
            film.title,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, height: 1.2),
          ),
          if (film.originalTitle case final String original when original.isNotEmpty)
            Text(original, style: TextStyle(fontSize: 16, color: AppColors.textSecondary)),
          if (film.genres.isNotEmpty)
            _Chips(
              children: [
                for (final g in film.genres) _LinkChip(text: g.name, onSelect: () => onCategory(g.link)),
              ],
            ),
          _DateLine(film: film, showAge: showAge),
          if (ratings.isNotEmpty) _RatingsLine(ratings: ratings, showVotes: showVotes),
          if (film.directors.isNotEmpty)
            _Chips(
              label: t('Director'),
              children: [
                for (final d in film.directors) _LinkChip(text: d.name, onSelect: () => onPerson(d)),
              ],
            ),
          if (film.countries.isNotEmpty)
            _Chips(
              label: t('Country'),
              children: [
                for (final c in film.countries)
                  _LinkChip(text: c.name, onSelect: () => onCategory(c.link)),
              ],
            ),
          if (film.description case final String description when description.isNotEmpty)
            _Description(description),
        ],
      ),
    );
    return TvFocusRegion(
      key: regionKey,
      debugLabel: 'film-info',
      onEdge: onEdge,
      rowNavigation: true,
      child: card,
    );
  }
}

/// The description, with a button to read it on its own when it goes on below the screen:
/// there would be nothing to move to down there otherwise.
class _Description extends StatefulWidget {
  const _Description(this.text);

  final String text;

  @override
  State<_Description> createState() => _DescriptionState();
}

class _DescriptionState extends State<_Description> {
  bool _long = false;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  @override
  void didUpdateWidget(_Description oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _measure();
  }

  void _measure() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final RenderObject? text = mounted ? context.findRenderObject() : null;
    final RenderAbstractViewport? page = RenderAbstractViewport.maybeOf(text);
    if (text == null || page == null) return;
    // How far the page has to scroll to show the last line.
    final bool long = page.getOffsetToReveal(text, 1, axis: Axis.vertical).offset > 0;
    if (long != _long) setState(() => _long = long);
  });

  void _open() => showTvDialog<void>(
    context,
    label: t('Read more'),
    maxWidth: MediaQuery.sizeOf(context).width * 0.8,
    builder: (context) => _DescriptionDialog(widget.text),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 10,
    children: [
      Text(
        widget.text,
        textAlign: TextAlign.justify,
        style: TextStyle(fontSize: 14, height: 1.55, color: AppColors.text),
      ),
      if (_long) TvButton(label: t('Read more'), onPressed: _open),
    ],
  );
}

/// The whole description in larger letters; Up and Down scroll it, OK and Back close it.
class _DescriptionDialog extends StatefulWidget {
  const _DescriptionDialog(this.text);

  final String text;

  @override
  State<_DescriptionDialog> createState() => _DescriptionDialogState();
}

class _DescriptionDialogState extends State<_DescriptionDialog> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final int direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      _ => 0,
    };
    if (direction == 0 || event is KeyUpEvent) return KeyEventResult.ignored;
    final ScrollPosition position = _scroll.position;
    _scroll.animateTo(
      (position.pixels + direction * position.viewportDimension / 3).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
      duration: kTvScrollDuration,
      curve: kTvScrollCurve,
    );
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    onKeyEvent: _onKey,
    child: Actions(
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => Navigator.of(context).pop(),
        ),
      },
      child: SingleChildScrollView(
        controller: _scroll,
        padding: const EdgeInsets.all(24),
        child: Text(widget.text, style: const TextStyle(fontSize: 16, height: 1.5)),
      ),
    ),
  );
}

class _DateLine extends StatelessWidget {
  const _DateLine({required this.film, required this.showAge});

  final Film film;
  final bool showAge;

  @override
  Widget build(BuildContext context) {
    TextStyle style = TextStyle(fontSize: 14, color: AppColors.textSecondary);
    final Rating? main = film.mainRating;
    return Wrap(
      spacing: 20,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (film.releaseDate case final String date when date.isNotEmpty) Text(date, style: style),
        if (film.duration case final String duration when duration.isNotEmpty)
          Text(duration, style: style),
        if (film.age case final String age when showAge && age.isNotEmpty)
          Text('${t('Age')}: $age', style: style),
        if (main != null && main.rating > 0) _Stars(rating: main.rating),
      ],
    );
  }
}

/// Ten stars, filled up to the site rating (0..10).
class _Stars extends StatelessWidget {
  const _Stars({required this.rating});

  final double rating;

  @override
  Widget build(BuildContext context) {
    final int filled = rating.round().clamp(0, 10);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        for (int i = 0; i < 10; i++)
          Icon(
            LumenIcons.starFilled,
            size: 16,
            color: i < filled ? AppColors.star : AppColors.textSecondary.withValues(alpha: 0.6),
          ),
      ],
    );
  }
}

class _RatingsLine extends StatelessWidget {
  const _RatingsLine({required this.ratings, required this.showVotes});

  final List<Rating> ratings;
  final bool showVotes;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          for (final (int i, Rating rating) in ratings.indexed) ...[
            if (i > 0) const TextSpan(text: '   '),
            TextSpan(
              text: '${rating.name}: ',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            TextSpan(
              text: showVotes && rating.votes > 0
                  ? '${formatRating(rating.rating)} (${rating.votes})'
                  : formatRating(rating.rating),
            ),
          ],
        ],
      ),
      style: TextStyle(fontSize: 15, color: AppColors.text),
    );
  }
}

/// A wrapping row of chips, optionally led by a bold label.
class _Chips extends StatelessWidget {
  const _Chips({required this.children, this.label});

  final List<Widget> children;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (label != null)
          Text(label!, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        ...children,
      ],
    );
  }
}

class _LinkChip extends StatelessWidget {
  const _LinkChip({required this.text, required this.onSelect});

  final String text;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      onSelect: onSelect,
      ripple: const BorderRadius.all(Radius.circular(8)),
      builder: (context, focused) => AnimatedContainer(
        duration: kFocusAnimation,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: focused ? AppColors.focused : AppColors.chip,
          borderRadius: const BorderRadius.all(Radius.circular(8)),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13,
            color: focused ? AppColors.textFocused : AppColors.text,
          ),
        ),
      ),
    );
  }
}

/// A titled block on a rounded dark card (Actors, Related...).
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(_hPadding, 20, _hPadding, 0),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          color: AppColors.backgroundLight,
          border: Border.all(color: AppColors.darkBorder),
          borderRadius: const BorderRadius.all(Radius.circular(_sectionRadius)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                title,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );
  }
}

/// A vertical block that is its own focus region: Up/Down at its ends go to [onEdge].
class _Block extends StatelessWidget {
  const _Block({required this.regionKey, required this.onEdge, required this.child});

  final Key regionKey;
  final bool Function(TraversalDirection direction) onEdge;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TvFocusRegion(
      key: regionKey,
      onEdge: onEdge,
      // Entered at the end it is reached from, not where focus was before.
      restoreFocus: false,
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: child),
    );
  }
}

/// A horizontal row that is its own focus region: Left/Right stop at its ends, Up/Down
/// go to [onEdge], and coming back into it returns to the item that was focused before.
class _HorizontalRow extends StatelessWidget {
  const _HorizontalRow({
    required this.regionKey,
    required this.onEdge,
    required this.debugLabel,
    required this.height,
    required this.itemCount,
    required this.itemBuilder,
  });

  final Key regionKey;
  final bool Function(TraversalDirection direction) onEdge;
  final String debugLabel;
  final double height;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  /// Room for a focused item's zoom.
  static const double _zoomRoom = 14;

  @override
  Widget build(BuildContext context) {
    return TvFocusRegion(
      key: regionKey,
      debugLabel: debugLabel,
      onEdge: onEdge,
      child: SizedBox(
        height: height + _zoomRoom * 2,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: _zoomRoom),
          itemCount: itemCount,
          separatorBuilder: (context, index) => const SizedBox(width: 12),
          itemBuilder: itemBuilder,
        ),
      ),
    );
  }
}

/// Portrait photo with the name and job below; directors carry a star badge. Focused:
/// a light box around it all.
class _ActorTile extends StatelessWidget {
  const _ActorTile({required this.actor, required this.onSelect});

  static const double width = 112;
  static const double _photoHeight = 150;
  static const double height = _photoHeight + 62;

  final ActorCard actor;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final Widget photo = Stack(
      children: [
        if (actor.photo.isEmpty)
          SizedBox(
            width: width,
            height: _photoHeight,
            child: Center(
              child: Text('?', style: TextStyle(fontSize: 40, color: AppColors.text)),
            ),
          )
        else
          PosterImage(
            url: actor.photo,
            width: width,
            height: _photoHeight,
            borderRadius: BorderRadius.zero,
          ),
        if (actor.isDirector)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: ColoredBox(
              color: const Color(0xCC000000),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 4,
                  children: [
                    const Icon(LucideIcons.star, size: 14, color: Color(0xFFFFEB3B)),
                    Flexible(
                      child: Text(
                        t('Director'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, color: AppColors.textOnContrast),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
    return TvFocusable(
      onSelect: onSelect,
      builder: (context, focused) {
        final Color color = focused ? AppColors.textFocused : AppColors.text;
        return AnimatedScale(
          scale: focused ? kCardFocusScale : 1,
          duration: kFocusAnimation,
          child: Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              color: focused ? AppColors.focused : const Color(0x00000000),
              borderRadius: const BorderRadius.all(Radius.circular(10)),
            ),
            child: Column(
              children: [
                // Joined to the light box below when focused.
                ClipRRect(
                  borderRadius: BorderRadius.vertical(
                    top: const Radius.circular(10),
                    bottom: Radius.circular(focused ? 0 : 10),
                  ),
                  // The site's picture for no photo is see-through.
                  child: ColoredBox(color: AppColors.backgroundLight, child: photo),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
                  child: Text(
                    [actor.name, ?actor.job].join('\n'),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, height: 1.4, color: color),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
