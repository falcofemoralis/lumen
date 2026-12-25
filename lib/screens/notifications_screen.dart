import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../app/routes.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/local_library.dart';
import '../core/messages.dart';
import '../core/network.dart';
import '../core/notifications.dart';
import '../core/session.dart';
import '../theme.dart';
import '../widgets/film_card_tile.dart';
import '../widgets/login_form.dart';
import '../widgets/phone_film_card.dart';
import '../widgets/phone_poster_row.dart';
import '../widgets/tv_button.dart';
import 'film_screen.dart';

const double _hPadding = 24;
const double _crossSpacing = 16;

/// Leaves room above and below a focused card for its zoom.
const double _mainSpacing = 28;

const double _phonePadding = 16;
const double _phoneSpacing = 8;

/// How long loaded notifications are shown again before being fetched anew (RN
/// STALE_TIME.MEDIUM): resolving each one into a film card takes a request per film.
const Duration _staleAfter = Duration(minutes: 5);

/// New episodes of the series the account tracks, grouped by day (RN
/// NotificationsScreen). Opening it clears the badge.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool signedIn = ref.watch(sessionProvider);
    final bool local = ref.watch(configProvider.select((c) => c.isLocalLibrary));
    final Widget page = !signedIn && !local
        ? const Center(child: LoginForm(autofocus: true))
        : _Notifications(key: ValueKey(local), local: local);
    return ref.watch(isTvProvider) ? page : PhonePage(child: page);
  }
}

class _Notifications extends ConsumerStatefulWidget {
  const _Notifications({super.key, required this.local});

  /// New episodes of the films in the library on this device, not of the account's.
  final bool local;

  @override
  ConsumerState<_Notifications> createState() => _NotificationsState();
}

class _NotificationsState extends ConsumerState<_Notifications> {
  List<NotificationGroup>? _groups;
  Object? _error;
  bool _loading = false;
  DateTime? _loadedAt;

  /// The library the list was made for (local mode): films added since then may have
  /// new episodes too.
  Set<String> _libraryLinks = const {};

  bool _visible = false;
  bool _scheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Pages are built up front and kept alive; only the shown one has its tickers on,
    // which is when this page loads.
    _visible = TickerMode.valuesOf(context).enabled;
    _maybeLoad();
  }

  /// Loads when shown and stale, or when the badge says there is something new (also
  /// after an account change: a hidden page does not see it, Riverpod pauses it).
  void _maybeLoad() {
    if (!_visible || _loading || _scheduled) return;
    final DateTime? loadedAt = _loadedAt;
    final bool stale = loadedAt == null || DateTime.now().difference(loadedAt) > _staleAfter;
    final bool libraryChanged = widget.local && !setEquals(_libraryLinks, _currentLibraryLinks());
    if (!stale && !libraryChanged && ref.read(notificationsProvider) == 0) return;
    // Not while the tree is building: loading changes the badge (a provider).
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) _load();
    });
  }

  Set<String> _currentLibraryLinks() =>
      localFilmLinks(ref.read(localBookmarksProvider), ref.read(localHistoryProvider));

  Future<void> _load() async {
    if (widget.local) _libraryLinks = _currentLibraryLinks();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final List<NotificationGroup> groups = await ref.read(notificationsProvider.notifier).load();
      if (!mounted) return;
      setState(() {
        _groups = [
          for (final NotificationGroup g in groups)
            if (g.items.any((i) => i.film != null)) g,
        ];
        _loadedAt = DateTime.now();
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openFilm(FilmCard card) {
    Navigator.of(context).push(tvRoute<void>(FilmScreen(card: card), safeArea: false));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(reconnectProvider, (_, _) {
      if (_error != null) _load();
    });
    ref.listen<int>(notificationsProvider, (previous, badge) {
      if (badge > 0) _maybeLoad();
    });
    final List<NotificationGroup>? groups = _groups;
    // Old results stay up while newer ones load.
    if (groups == null || groups.isEmpty) {
      if (_error != null) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              Text(
                describeError(_error!),
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary),
              ),
              TvButton(label: t('Retry'), icon: LucideIcons.refreshCw, autofocus: true, onPressed: _load),
            ],
          ),
        );
      }
      if (_loading || groups == null) {
        return Center(
          child: SizedBox.square(
            dimension: 32,
            child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.text),
          ),
        );
      }
      return Center(
        child: InfoBlock(title: t('No notifications'), subtitle: t('You have no notifications yet')),
      );
    }

    if (!ref.watch(isTvProvider)) return _buildPhone(groups);
    final int columns = ref.watch(configProvider.select((c) => c.numberOfColumnsTV)).clamp(3, 10);
    return LayoutBuilder(
      builder: (context, constraints) {
        final double available = constraints.maxWidth - _hPadding * 2;
        final double cardWidth = (available - _crossSpacing * (columns - 1)) / columns;
        final SliverGridDelegate grid = SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: _mainSpacing,
          crossAxisSpacing: _crossSpacing,
          mainAxisExtent: filmCardHeight(cardWidth),
        );
        final FilmCard? firstFilm = groups.expand((g) => g.items).map((i) => i.film).nonNulls.firstOrNull;
        // Only when nothing real has focus: the user may be in the drawer as it lands.
        final bool takeFocus = FocusManager.instance.primaryFocus is FocusScopeNode?;
        return CustomScrollView(
          slivers: [
            for (final NotificationGroup group in groups) ...[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(_hPadding, 20, _hPadding, 16),
                sliver: SliverToBoxAdapter(
                  child: Text(
                    group.date,
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: _hPadding),
                sliver: SliverGrid.list(
                  gridDelegate: grid,
                  children: [
                    for (final NotificationItem item in group.items)
                      if (item.film case final FilmCard film)
                        FilmCardTile(
                          card: film,
                          width: cardWidth,
                          autofocus: takeFocus && identical(film, firstFilm),
                          onSelect: () => _openFilm(film),
                        ),
                  ],
                ),
              ),
            ],
            // Room for the last row to scroll up to the focus position.
            const SliverToBoxAdapter(child: SizedBox(height: 240)),
          ],
        );
      },
    );
  }

  Widget _buildPhone(List<NotificationGroup> groups) {
    final int setting = ref.watch(configProvider.select((c) => c.numberOfColumnsMobile)).clamp(1, 10);
    return PhoneRefresh(
      onRefresh: _load,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final int columns =
              phoneGridColumns(context, columns: setting, width: constraints.maxWidth);
          final double cardWidth =
              (constraints.maxWidth - _phonePadding * 2 - _phoneSpacing * (columns - 1)) / columns;
          final SliverGridDelegate grid = SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: _phoneSpacing,
            crossAxisSpacing: _phoneSpacing,
            mainAxisExtent: phoneFilmCardHeight(context, cardWidth),
          );
          return CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).top)),
              for (final NotificationGroup group in groups)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: _phonePadding),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 16, bottom: 12),
                          child: Text(
                            group.date,
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      SliverGrid.list(
                        gridDelegate: grid,
                        children: [
                          for (final NotificationItem item in group.items)
                            if (item.film case final FilmCard film)
                              PhoneFilmCard(
                                card: film,
                                width: cardWidth,
                                onSelect: () => _openFilm(film),
                              ),
                        ],
                      ),
                    ],
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          );
        },
      ),
    );
  }
}
