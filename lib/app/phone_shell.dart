import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_reload.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/notifications.dart';
import '../core/ordering.dart';
import '../core/session.dart';
import '../screens/bookmarks_screen.dart';
import '../screens/home_screen.dart';
import '../screens/notifications_screen.dart';
import '../screens/phone_account_screen.dart';
import '../screens/recent_screen.dart';
import '../screens/search_screen.dart';
import '../screens/settings/reorder_dialog.dart' show ReorderItem;
import '../screens/settings_screen.dart';
import '../theme.dart';
import '../widgets/offline_gate.dart';
import '../widgets/poster_image.dart';
import '../widgets/press_ripple.dart';
import '../widgets/tv_dialog.dart';
import 'routes.dart';
import 'shell_common.dart';

/// The tabs of the bottom bar, in their default order (RN NavigationBar on phones). The names
/// are the values of the "Initial route" and "Navigation order" settings.
enum _Tab {
  home('Home', LucideIcons.house),
  search('Search', LucideIcons.search),
  bookmarks('Bookmarks', LucideIcons.folderHeart),
  recent('Recent', LucideIcons.history),
  account('Account', LucideIcons.circleUserRound);

  const _Tab(this.route, this.icon);

  final String route;
  final IconData icon;
}

/// What the bottom bar holds, for its order to be changed in the settings.
List<ReorderItem> get phoneNavigationItems =>
    [for (final _Tab tab in _Tab.values) (id: tab.route, label: t(tab.route), icon: tab.icon)];

/// Set once the user turned the TV version down (see [_PhoneShellState._onKey]).
const String _tvOfferDeclined = 'tvVersionOfferDeclined';

/// Root phone layout: the page of the selected tab with a bar of icons below it.
///
/// Every tab has its own navigation stack, kept while other tabs are visited. Tapping the
/// open tab goes back to its first page. Back closes the page on top; on a tab's first
/// page it asks for a second press and then exits.
class PhoneShell extends ConsumerStatefulWidget {
  const PhoneShell({super.key});

  @override
  ConsumerState<PhoneShell> createState() => _PhoneShellState();
}

class _PhoneShellState extends ConsumerState<PhoneShell> with ShellActions {
  final Map<_Tab, GlobalKey<NavigatorState>> _navigatorKeys = {
    for (final _Tab tab in _Tab.values) tab: GlobalKey(debugLabel: 'nav:${tab.route}'),
  };
  final GlobalKey<SearchScreenState> _searchKey = GlobalKey(debugLabel: 'search');

  late _Tab _selected;

  /// Tabs that have been opened. The others are not built, so they load nothing yet.
  late final Set<_Tab> _visited = {_selected};

  /// Built once: a change in the bar leaves the pages alone.
  late final Map<_Tab, Widget> _pages = {
    for (final _Tab tab in _Tab.values)
      tab: _offlineGated(tab, PageNavigator(navigatorKey: _navigatorKeys[tab]!, root: _rootOf(tab))),
  };

  /// The account tab leads to settings and downloads, which work without a connection.
  static Widget _offlineGated(_Tab tab, Widget page) =>
      tab == _Tab.account ? page : OfflineGate(child: page);

  Widget _rootOf(_Tab tab) => switch (tab) {
        // Films scroll behind the status bar.
        _Tab.home || _Tab.bookmarks || _Tab.recent => _screenOf(tab),
        _ => BelowStatusBar(child: _screenOf(tab)),
      };

  Widget _screenOf(_Tab tab) => switch (tab) {
        _Tab.home => const HomeScreen(),
        _Tab.search => SearchScreen(key: _searchKey),
        _Tab.bookmarks => const BookmarksScreen(),
        _Tab.recent => const RecentScreen(),
        _Tab.account => const PhoneAccountScreen(),
      };

  @override
  void initState() {
    super.initState();
    // The page handed over by an app reload, else the "Initial route" setting.
    final String route = ref.read(appReloadProvider.notifier).takePage() ??
        ref.read(configProvider).string('initialRoute') ??
        _Tab.home.route;
    // These two are no tabs here but pages opened from the account.
    final Widget? page = switch (route) {
      'Settings' => const SettingsScreen(),
      'Notifications' => const NotificationsScreen(),
      _ => null,
    };
    _selected = page != null
        ? _Tab.account
        : _Tab.values.firstWhere((tab) => tab.route == route, orElse: () => _Tab.home);
    if (page != null) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => currentNavigator
              ?.push(tvRoute<void>(page, safeArea: page is! NotificationsScreen)));
    }
    listenToLaunchRequests();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  @override
  NavigatorState? get currentNavigator => _navigatorKeys[_selected]!.currentState;

  @override
  void openSearch(String query) {
    _navigatorKeys[_Tab.search]!.currentState?.popUntil((route) => route.isFirst);
    _show(_Tab.search);
    // In the next frame, when the page is there.
    WidgetsBinding.instance.addPostFrameCallback((_) => _searchKey.currentState?.open(query));
  }

  bool _tvOffered = false;

  /// TV boxes with plain Android do not say they are a TV, so theirs may be set up as a
  /// phone, and nothing here is made for a remote: its first press offers the TV version.
  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent || _tvOffered || !_remoteKeys.contains(event.logicalKey)) {
      return false;
    }
    // Keyboards on the screen move the caret with arrow keys.
    final BuildContext? focused = FocusManager.instance.primaryFocus?.context;
    if (focused?.findAncestorWidgetOfExactType<EditableText>() != null) return false;
    if (ref.read(configProvider).flag(_tvOfferDeclined)) return false;
    _tvOffered = true;
    _offerTvVersion();
    return true;
  }

  Future<void> _offerTvVersion() async {
    final bool accepted = await showTvConfirm(
      context,
      title: t('Are you using a TV remote?'),
      message: t('The TV version is made for it. Do you want to switch to it?'),
      confirmLabel: t('TV Version'),
    );
    if (!mounted) return;
    if (accepted) closeOverlays();
    ref.read(configProvider.notifier).set(accepted ? 'isTV' : _tvOfferDeclined, true);
  }

  void _onBack(bool didPop, Object? result) {
    if (didPop) return;
    final NavigatorState? page = currentNavigator;
    if (page?.canPop() ?? false) {
      page!.maybePop();
    } else {
      exitOnSecondPress();
    }
  }

  void _show(_Tab tab) => setState(() {
        _visited.add(tab);
        _selected = tab;
      });

  void _onTab(_Tab tab) {
    if (tab == _selected) {
      currentNavigator?.popUntil((route) => route.isFirst);
    } else {
      FocusManager.instance.primaryFocus?.unfocus();
      _show(tab);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(configProvider.select((c) => c.isLocalLibrary), (_, _) {
      // What was opened from the account page goes with it, but for the settings, where
      // this is switched.
      if (_selected == _Tab.account) return;
      _navigatorKeys[_Tab.account]!.currentState?.popUntil((route) => route.isFirst);
    });
    final bool local = ref.watch(configProvider.select((c) => c.isLocalLibrary));
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: _onBack,
      child: Scaffold(
        // Pages keep clear of the status bar themselves: a film's poster goes under it.
        body: SafeArea(
          top: false,
          bottom: false,
          child: IndexedStack(
            index: _selected.index,
            sizing: StackFit.expand,
            children: [
              for (final _Tab tab in _Tab.values)
                if (_visited.contains(tab))
                  ExcludeFocus(
                    key: ValueKey(tab),
                    excluding: tab != _selected,
                    child: TickerMode(enabled: tab == _selected, child: _pages[tab]!),
                  )
                else
                  SizedBox.shrink(key: ValueKey((tab, 'unopened'))),
            ],
          ),
        ),
        bottomNavigationBar: _BottomBar(
          tabs: inOrder(
            _Tab.values,
            ref.watch(configProvider.select((c) => c.strings('mobileNavigationOrder').join(','))).split(','),
            (tab) => tab.route,
          ),
          selected: _selected,
          badge: ref.watch(notificationsProvider),
          avatar: local ? null : ref.watch(profileProvider).value?.avatar,
          onTab: _onTab,
        ),
      ),
    );
  }
}

final Set<LogicalKeyboardKey> _remoteKeys = {
  LogicalKeyboardKey.select,
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowRight,
};

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.tabs,
    required this.selected,
    required this.badge,
    required this.avatar,
    required this.onTab,
  });

  static const double _overlap = 10;

  final List<_Tab> tabs;
  final _Tab selected;

  /// New tracked series episodes, shown on the account.
  final int badge;

  /// The signed-in account's picture, instead of the icon.
  final String? avatar;
  final ValueChanged<_Tab> onTab;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.background,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 50,
          child: ClipRect(
            child: Row(
              children: [
                for (final _Tab tab in tabs)
                  Expanded(
                    child: Semantics(
                      label: t(tab.route),
                      button: true,
                      selected: tab == selected,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          // Larger than the tab, so that only its round sides are seen.
                          Positioned.fill(
                            left: -_overlap,
                            top: -_overlap,
                            right: -_overlap,
                            bottom: -_overlap,
                            child: PressRipple(
                              borderRadius: const BorderRadius.all(Radius.circular(99)),
                              onTap: () => onTab(tab),
                              child: AnimatedOpacity(
                                opacity: tab == selected || (tab == _Tab.account && avatar != null)
                                    ? 1
                                    : 0.7,
                                duration: const Duration(milliseconds: 150),
                                child: Center(
                                  child: tab == _Tab.account ? _account() : _icon(tab),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _icon(_Tab tab) => Icon(tab.icon, size: 26, color: AppColors.text);

  Widget _account() {
    final String? avatar = this.avatar;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (avatar == null)
          _icon(_Tab.account)
        else
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: selected == _Tab.account ? AppColors.focused : const Color(0x00000000),
            ),
            child: avatar.isEmpty
                ? ClipOval(child: Image.asset('assets/images/no_avatar.png', width: 22, height: 22))
                : PosterImage(url: avatar, width: 22, height: 22, circle: true),
          ),
        if (badge > 0) Positioned(right: -8, top: -6, child: CountBadge(count: badge)),
      ],
    );
  }
}

/// A number in a small red pill.
class CountBadge extends StatelessWidget {
  const CountBadge({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 16),
      height: 16,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.alert,
        borderRadius: const BorderRadius.all(Radius.circular(8)),
      ),
      child: Text(
        '$count',
        textScaler: TextScaler.noScaling,
        style: const TextStyle(
          fontSize: 11,
          height: 1,
          fontWeight: FontWeight.w700,
          color: Color(0xFFFFFFFF),
        ),
      ),
    );
  }
}
