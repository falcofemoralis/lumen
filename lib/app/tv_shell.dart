import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_reload.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/notifications.dart';
import '../core/ordering.dart';
import '../core/session.dart';
import '../screens/account_screen.dart';
import '../screens/bookmarks_screen.dart';
import '../screens/downloads_screen.dart';
import '../screens/home_screen.dart';
import '../screens/notifications_screen.dart';
import '../screens/placeholder_screen.dart';
import '../screens/recent_screen.dart';
import '../screens/search_screen.dart';
import '../screens/settings/reorder_dialog.dart' show ReorderItem;
import '../screens/settings_screen.dart';
import '../theme.dart';
import '../tv/tv_focus_region.dart';
import '../tv/tv_focusable.dart';
import '../widgets/offline_gate.dart';
import '../widgets/poster_image.dart';
import 'shell_common.dart';

const double kRailWidth = 72;
const double kDrawerExpandedWidth = 240;

/// Drawer item: a margin and a padding on each side.
const double _itemMargin = 12;
const double _itemPadding = 12;
const double _itemWidth = kDrawerExpandedWidth - _itemMargin * 2;

enum _Slot { top, middle, bottom }

class _Destination {
  const _Destination(this.labelKey, this.icon, this.slot);

  final String labelKey;
  final IconData icon;
  final _Slot slot;

  String get label => t(labelKey);
}

/// Takes the place of the account in the local mode, which has no use for one (RN).
const _Destination _localDestination =
    _Destination('Downloads', LucideIcons.download, _Slot.top);

/// Same order as the RN TV navigation bar: the account on top, settings at the bottom.
const List<_Destination> _destinations = [
  _Destination('You', LucideIcons.circleUserRound, _Slot.top),
  _Destination('Notifications', LucideIcons.bell, _Slot.middle),
  _Destination('Home', LucideIcons.house, _Slot.middle),
  _Destination('Recent', LucideIcons.history, _Slot.middle),
  _Destination('Search', LucideIcons.search, _Slot.middle),
  _Destination('Bookmarks', LucideIcons.folderHeart, _Slot.middle),
  _Destination('Downloads', LucideIcons.download, _Slot.middle),
  _Destination('Settings', LucideIcons.settings, _Slot.bottom),
];

/// What the drawer can hold between the account and the settings, to be arranged in the
/// settings.
List<ReorderItem> get tvNavigationItems => [
      for (final d in _destinations)
        if (d.slot == _Slot.middle) (id: d.labelKey, label: d.label, icon: d.icon),
    ];

const int _accountIndex = 0;
const int _homeIndex = 2;
final int _downloadsIndex =
    _destinations.indexWhere((d) => d.slot == _Slot.middle && d.labelKey == 'Downloads');
final int _searchIndex = _destinations.indexWhere((d) => d.labelKey == 'Search');

/// Root TV layout: a collapsed icon rail on the left that expands over the content while
/// it has focus (Google TV style), and the selected page next to it.
///
/// Every page has its own navigation stack (like the RN app's per-tab FilmNavigator), so
/// screens opened from a page (film, actor...) stay inside the content area and the
/// drawer remains reachable.
///
/// Focus flow:
/// * Moving through the drawer switches pages right away; OK loads the page anew and jumps
///   into it.
/// * Left at the content's left edge -> drawer, on the selected item.
/// * Right in the drawer -> back to the exact widget that was focused in the content.
/// * Back: pops the page's stack first; in the drawer it returns to an opened screen; at
///   a page root (drawer or content) it asks for a second press within two seconds
///   and only then exits, like the RN app's exit routes.
class TvShell extends ConsumerStatefulWidget {
  const TvShell({super.key});

  @override
  ConsumerState<TvShell> createState() => _TvShellState();
}

class _TvShellState extends ConsumerState<TvShell> with ShellActions {
  final GlobalKey<TvFocusRegionState> _drawerKey = GlobalKey(
    debugLabel: 'drawer',
  );
  final GlobalKey<TvFocusRegionState> _contentKey = GlobalKey(
    debugLabel: 'content',
  );
  late final List<FocusNode> _itemNodes = [
    for (final d in _destinations) FocusNode(debugLabel: 'drawer:${d.labelKey}'),
  ];

  // New ones are made for a page that starts over: a key holds on to what is under it.
  final List<GlobalKey<NavigatorState>> _navigatorKeys = [
    for (final d in _destinations) GlobalKey(debugLabel: 'nav:${d.labelKey}'),
  ];
  final List<GlobalKey<TvFocusRegionState>> _pageKeys = [
    for (final d in _destinations) GlobalKey(debugLabel: 'page:${d.labelKey}'),
  ];
  GlobalKey<SearchScreenState> _searchKey = GlobalKey(debugLabel: 'search');

  /// Built once: rebuilding the shell (e.g. when the drawer opens) leaves the pages alone.
  /// Each page is its own focus region, so it remembers its last focused widget while
  /// you visit other pages through the drawer.
  late final List<Widget> _pages = [for (int i = 0; i < _destinations.length; i++) _buildPage(i)];

  Widget _buildPage(int index) => TvFocusRegion(
    key: _pageKeys[index],
    debugLabel: 'page:${_destinations[index].labelKey}',
    child: _offlineGated(
      index,
      PageNavigator(navigatorKey: _navigatorKeys[index], root: _rootOf(index)),
    ),
  );

  /// Starts the page over (RN onReload): what was opened from it is closed and its content
  /// fetched again.
  void _reloadPage(int index) {
    setState(() {
      _navigatorKeys[index] = GlobalKey(debugLabel: 'nav:${_destinations[index].labelKey}');
      _pageKeys[index] = GlobalKey(debugLabel: 'page:${_destinations[index].labelKey}');
      if (index == _searchIndex) _searchKey = GlobalKey(debugLabel: 'search');
      _pages[index] = _buildPage(index);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || index != _selected) return;
      final TvFocusRegionState? page = _pageKeys[index].currentState;
      // Focus waits for the content, as on the start of the app. Home has its tabs up before.
      if (index == _homeIndex || !(page?.requestEntry() ?? false)) page?.requestEmptyFocus();
    });
  }

  /// Settings have to stay reachable without a connection (the connection check and the
  /// provider are set there), and so does the account page (downloads, own comments).
  static Widget _offlineGated(int index, Widget page) => switch (_destinations[index].labelKey) {
        'You' || 'Settings' || 'Downloads' => page,
        _ => OfflineGate(child: page),
      };

  Widget _rootOf(int index) => switch (_destinations[index].labelKey) {
        'You' => const _AccountOrDownloads(),
        'Notifications' => const NotificationsScreen(),
        'Home' => const HomeScreen(),
        'Recent' => const RecentScreen(),
        'Search' => SearchScreen(key: _searchKey),
        'Bookmarks' => const BookmarksScreen(),
        'Downloads' => const DownloadsScreen(),
        'Settings' => const SettingsScreen(),
        _ => PlaceholderScreen(
            title: _destinations[index].label,
            icon: _destinations[index].icon,
          ),
      };

  /// The page handed over by an app reload, else the "Initial route" setting (RN route
  /// names; the account page is 'Account' there).
  late int _selected = _initialIndex();

  int _initialIndex() {
    final DeviceConfig config = ref.read(configProvider);
    final String route = ref.read(appReloadProvider.notifier).takePage() ??
        startRoute(
          config.string('initialRoute') ?? 'Home',
          [for (final d in _destinations) if (d.slot == _Slot.middle) d.labelKey],
          config.strings('tvNavigationOrder'),
          _hiddenIn(config),
        );
    final String label = route == 'Account' ? 'You' : route;
    final int index = _destinations.indexWhere((d) => d.labelKey == label);
    return index < 0 ? _homeIndex : index;
  }

  /// The items turned off. In the local mode the downloads are on top already.
  static List<String> _hiddenIn(DeviceConfig config) => [
        ...config.strings('tvNavigationHidden'),
        if (config.isLocalLibrary) _destinations[_downloadsIndex].labelKey,
      ];

  bool _drawerOpen = false;

  @override
  void initState() {
    super.initState();
    listenToLaunchRequests();
  }

  @override
  NavigatorState? get currentNavigator => _navigatorKeys[_selected].currentState;

  @override
  void openSearch(String query) {
    _navigatorKeys[_searchIndex].currentState?.popUntil((route) => route.isFirst);
    _showPage(_searchIndex);
    // In the next frame, when the page can take the focus.
    WidgetsBinding.instance.addPostFrameCallback((_) => _searchKey.currentState?.open(query));
  }

  /// The new page takes the focus once the drawer lets go of it. Not taken from the
  /// content: the page under the film would forget what to give it back to.
  @override
  void onLinkOpened() {
    if (_drawerKey.currentState?.hasFocus ?? false) {
      FocusManager.instance.primaryFocus?.unfocus(disposition: UnfocusDisposition.scope);
    }
  }

  @override
  void dispose() {
    for (final node in _itemNodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _onBack(bool didPop, Object? result) {
    if (didPop) return;
    final NavigatorState? page = _navigatorKeys[_selected].currentState;
    final bool pageCanPop = page?.canPop() ?? false;
    if (_drawerKey.currentState?.hasFocus ?? false) {
      if (pageCanPop) {
        _contentKey.currentState?.requestEntry();
      } else {
        exitOnSecondPress();
      }
    } else if (pageCanPop) {
      page!.maybePop();
    } else {
      exitOnSecondPress();
    }
  }

  void _showPage(int index) {
    if (index != _selected) setState(() => _selected = index);
  }

  @override
  Widget build(BuildContext context) {
    final bool local = ref.watch(configProvider.select((c) => c.isLocalLibrary));
    ref.listen(
      configProvider.select((c) => (c.strings('tvNavigationOrder').join(','), _hiddenIn(c).join(','))),
      (_, _) => tvTraversalPolicy.forgetSteps(_itemNodes[_selected]),
    );
    ref.listen(configProvider.select((c) => c.isLocalLibrary), (_, _) {
      // What was opened from the account page goes with it.
      _navigatorKeys[_accountIndex].currentState?.popUntil((route) => route.isFirst);
    });
    final List<String> hidden =
        ref.watch(configProvider.select((c) => _hiddenIn(c).join(','))).split(',');
    // One that is turned off may still be opened by another app (a search).
    bool isShown(int i) => !hidden.contains(_destinations[i].labelKey) || i == _selected;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: _onBack,
      child: Scaffold(
        body: Stack(
          children: [
            Positioned.fill(
              left: kRailWidth,
              child: TvFocusRegion(
                key: _contentKey,
                debugLabel: 'content',
                onEdge: (direction) =>
                    direction == TraversalDirection.left &&
                    (_drawerKey.currentState?.requestEntry() ?? false),
                child: _buildPages(isShown),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: TvFocusRegion(
                key: _drawerKey,
                debugLabel: 'drawer',
                keepsFocus: true,
                entryFocus: () => _itemNodes[_selected],
                onFocusChange: (focused) =>
                    setState(() => _drawerOpen = focused),
                onEdge: (direction) =>
                    direction == TraversalDirection.right &&
                    (_contentKey.currentState?.requestEntry() ?? false),
                child: _Drawer(
                  open: _drawerOpen,
                  selected: _selected,
                  notificationsBadge: ref.watch(notificationsProvider),
                  local: local,
                  avatar: local ? null : ref.watch(profileProvider).value?.avatar,
                  itemNodes: _itemNodes,
                  order: ref.watch(configProvider.select((c) => c.strings('tvNavigationOrder').join(','))).split(','),
                  isShown: isShown,
                  onFocusItem: _showPage,
                  onSelect: (index) {
                    _showPage(index);
                    _reloadPage(index);
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Pages stay alive when switching (like tabs). Hidden pages are excluded from focus
  /// and their animations are paused. Those turned off are not built, so they load nothing.
  Widget _buildPages(bool Function(int index) isShown) {
    return IndexedStack(
      index: _selected,
      children: [
        for (int i = 0; i < _destinations.length; i++)
          if (isShown(i))
            ExcludeFocus(
              excluding: i != _selected,
              child: TickerMode(enabled: i == _selected, child: _pages[i]),
            )
          else
            const SizedBox.shrink(),
      ],
    );
  }
}

class _AccountOrDownloads extends ConsumerWidget {
  const _AccountOrDownloads();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(configProvider.select((c) => c.isLocalLibrary))
          ? const DownloadsScreen()
          : const AccountScreen();
}

class _Drawer extends StatelessWidget {
  const _Drawer({
    required this.open,
    required this.selected,
    required this.itemNodes,
    required this.order,
    required this.isShown,
    required this.onFocusItem,
    required this.onSelect,
    this.notificationsBadge = 0,
    this.local = false,
    this.avatar,
  });

  final bool open;

  /// The local mode: downloads in place of the account.
  final bool local;
  final int selected;

  /// New tracked series episodes, shown on the Notifications item.
  final int notificationsBadge;

  /// The signed-in account's picture, shown instead of the "You" icon.
  final String? avatar;
  final List<FocusNode> itemNodes;

  /// Label keys of the items in the middle, as the user arranged them.
  final List<String> order;
  final bool Function(int index) isShown;
  final ValueChanged<int> onFocusItem;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    // Only the drawer's own box is animated; it is drawn over the content, so the page
    // underneath is not laid out again while it opens.
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      width: open ? kDrawerExpandedWidth : kRailWidth,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: open
              ? [
                  // Black text showing through a light drawer is hard to read past.
                  AppColors.drawer.withAlpha(AppColors.isDark ? 0xF2 : 0xFF),
                  AppColors.drawer.withAlpha(AppColors.isDark ? 0xE6 : 0xFF),
                ]
              : [AppColors.background, AppColors.background],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          ..._items(_Slot.top),
          const Spacer(),
          ..._items(_Slot.middle),
          const Spacer(),
          ..._items(_Slot.bottom),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Iterable<Widget> _items(_Slot slot) sync* {
    final List<int> indexes = [
      for (int i = 0; i < _destinations.length; i++)
        if (_destinations[i].slot == slot && isShown(i)) i,
    ];
    for (final int i in inOrder(indexes, order, (i) => _destinations[i].labelKey)) {
      yield _DrawerItem(
        key: ValueKey(_destinations[i].labelKey),
        destination: local && i == _accountIndex ? _localDestination : _destinations[i],
        focusNode: itemNodes[i],
        open: open,
        selected: i == selected,
        badge: _destinations[i].labelKey == 'Notifications' ? notificationsBadge : 0,
        avatar: _destinations[i].labelKey == 'You' ? avatar : null,
        onFocus: () => onFocusItem(i),
        onSelect: () => onSelect(i),
      );
    }
  }
}

class _DrawerItem extends StatelessWidget {
  const _DrawerItem({
    super.key,
    required this.destination,
    required this.focusNode,
    required this.open,
    required this.selected,
    required this.onFocus,
    required this.onSelect,
    this.badge = 0,
    this.avatar,
  });

  final int badge;
  final String? avatar;
  final _Destination destination;
  final FocusNode focusNode;
  final bool open;
  final bool selected;
  final VoidCallback onFocus;
  final VoidCallback onSelect;

  Widget _icon(Color color) {
    final String? avatar = this.avatar;
    final Widget icon = avatar != null && avatar.isNotEmpty
        ? PosterImage(url: avatar, width: 22, height: 22, circle: true)
        : Icon(destination.icon, size: 22, color: color);
    if (badge <= 0) return icon;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        icon,
        Positioned(
          right: -8,
          top: -8,
          child: Container(
            constraints: const BoxConstraints(minWidth: 16),
            height: 16,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.alert,
              borderRadius: BorderRadius.all(Radius.circular(8)),
            ),
            child: Text(
              '$badge',
              style: const TextStyle(
                fontSize: 11,
                height: 1,
                fontWeight: FontWeight.w700,
                color: Color(0xFFFFFFFF),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      focusNode: focusNode,
      onFocus: onFocus,
      onSelect: onSelect,
      scrollOnFocus: false,
      builder: (context, focused) {
        final Color foreground = focused
            ? AppColors.textFocused
            : selected
            ? AppColors.textOnTertiary
            : AppColors.text;
        return Container(
          height: 44,
          margin: const EdgeInsets.symmetric(horizontal: _itemMargin, vertical: 4),
          decoration: BoxDecoration(
            color: focused
                ? AppColors.focused
                : selected
                ? AppColors.tertiary
                : const Color(0x00000000),
            borderRadius: const BorderRadius.all(Radius.circular(22)),
          ),
          // The row is always laid out at the open width and clipped by the animating
          // drawer, so nothing reflows (or overflows) during the open/close animation. The
          // padding is inside: the badge reaches into it.
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              minWidth: _itemWidth,
              maxWidth: _itemWidth,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: _itemPadding),
                child: Row(
                children: [
                  _icon(foreground),
                  const SizedBox(width: 14),
                  Expanded(
                    child: AnimatedOpacity(
                      opacity: open ? 1 : 0,
                      duration: const Duration(milliseconds: 160),
                      child: Text(
                        destination.label,
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: foreground,
                        ),
                      ),
                    ),
                  ),
                ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
