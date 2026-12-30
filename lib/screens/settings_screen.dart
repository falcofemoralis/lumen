import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../api/rezka/rezka_api.dart';
import '../app/phone_shell.dart' show kPhoneLockedTab, phoneNavigationItems;
import '../app/tv_shell.dart' show tvNavigationItems;
import '../core/app_reload.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/links.dart';
import '../core/local_library.dart';
import '../core/messages.dart';
import '../core/ordering.dart';
import '../core/providers.dart';
import '../core/renderer.dart';
import '../core/session.dart';
import '../downloads/downloads.dart';
import '../integrations/tv_channels.dart';
import '../net/http.dart' show HttpException;
import '../player/native_player.dart' show playerCapabilitiesProvider;
import '../player/player_storage.dart';
import '../player/player_utils.dart';
import '../player/subtitle_style.dart';
import '../theme.dart';
import '../tv/tv_focus_region.dart';
import '../widgets/find_downloads.dart';
import '../widgets/login_form.dart';
import '../widgets/lumen_icons.dart';
import '../widgets/phone_header.dart';
import '../widgets/tv_dialog.dart';
import '../widgets/tv_picker.dart';
import 'settings/backup_settings.dart';
import 'settings/film_countries.dart';
import 'settings/reorder_dialog.dart';
import 'settings/setting_tiles.dart';

const String _githubLink = 'https://github.com/falcofemoralis/lumen';
const String _telegramLink = 'https://t.me/lumen_app';

enum _Group {
  appearance('Appearance', LucideIcons.palette),
  network('Network', LucideIcons.globe),
  downloads('Downloads', LucideIcons.download),
  player('Player', LucideIcons.tvMinimalPlay),
  backup('Import/Export', LucideIcons.databaseBackup),
  about('About', LucideIcons.info);

  const _Group(this.labelKey, this.icon);

  final String labelKey;
  final IconData icon;
}

final FutureProvider<String> _appVersionProvider = FutureProvider<String>(
  (ref) async => (await PackageInfo.fromPlatform()).version,
);

/// How soon taps on the app version have to follow each other to count (RN useTripleTap).
const Duration _tapWindow = Duration(seconds: 1);

/// The settings page (RN SettingsScreen). On a TV: the groups on the left, the focused
/// group's settings on the right. On a phone: the groups, each opening its settings.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final GlobalKey<TvFocusRegionState> _groupsKey = GlobalKey(debugLabel: 'settings:groups');

  /// One per group: a new panel starts on its first row, not where the last one was.
  final Map<_Group, GlobalKey<TvFocusRegionState>> _panelKeys = {
    for (final _Group g in _Group.values) g: GlobalKey(debugLabel: 'settings:${g.name}'),
  };
  final Map<_Group, FocusNode> _groupNodes = {
    for (final _Group g in _Group.values) g: FocusNode(debugLabel: 'settings-group:${g.name}'),
  };

  /// Opened again where it was after the app reloads (language, provider).
  late _Group _group;

  /// The group open on a phone; null: the list of groups. Known only after a reload, which
  /// is done from one of the groups.
  _Group? _openGroup;

  /// Taps on the app version in a row, on a phone.
  int _versionTaps = 0;
  DateTime _versionTappedAt = DateTime(0);

  /// Rows whose change is still being applied.
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    final Object? handedOver = ref.read(appReloadProvider.notifier).takeState();
    _openGroup = handedOver is _Group ? handedOver : null;
    _group = _openGroup ?? _Group.appearance;
  }

  @override
  void dispose() {
    for (final FocusNode node in _groupNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  RezkaApi get _api => ref.read(apiProvider);
  ConfigNotifier get _config => ref.read(configProvider.notifier);

  void _reloadApp() =>
      ref.read(appReloadProvider.notifier).reload(
        page: 'Settings',
        state: ref.read(isTvProvider) ? _group : _openGroup,
      );

  /// Runs a change with a spinner on its row; a row that is busy ignores OK.
  Future<void> _run(String id, Future<void> Function() action) async {
    if (_busy.contains(id)) return;
    setState(() => _busy.add(id));
    try {
      await action();
    } catch (error) {
      Messages.error(error);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  List<Widget> _rowsOf(_Group group) => switch (group) {
        _Group.appearance => _appearance(),
        _Group.network => _network(),
        _Group.downloads => _downloads(),
        _Group.player => _player(),
        _Group.backup => [BackupSettings(onSettingsImported: _reloadApp)],
        _Group.about => _about(),
      };

  Widget _buildPhone() {
    final _Group? open = _openGroup;
    return PopScope(
      canPop: open == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _openGroup = null);
      },
      child: Column(
        children: [
          PhoneHeader(title: t(open?.labelKey ?? 'Settings')),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 150),
              child: ListView(
                key: ValueKey(open),
                padding: const EdgeInsets.only(bottom: 24),
                children: open != null
                    ? _rowsOf(open)
                    : [
                        for (final _Group g in _Group.values)
                          SettingTile(
                            title: t(g.labelKey),
                            icon: g.icon,
                            onSelect: () => setState(() => _openGroup = g),
                          ),
                      ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(isTvProvider)) return _buildPhone();
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 24,
        children: [
          Expanded(
            child: TvFocusRegion(
              key: _groupsKey,
              debugLabel: 'settings:groups',
              entryFocus: () => _groupNodes[_group],
              onEdge: (direction) =>
                  direction == TraversalDirection.right &&
                  (_panelKeys[_group]!.currentState?.requestEntry() ?? false),
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  for (final _Group g in _Group.values)
                    SettingTile(
                      title: t(g.labelKey),
                      icon: g.icon,
                      focusNode: _groupNodes[g],
                      autofocus: g == _group,
                      selected: g == _group,
                      onFocus: () {
                        if (_group != g) setState(() => _group = g);
                      },
                      onSelect: () {
                        if (_group == g) {
                          _panelKeys[g]!.currentState?.requestEntry();
                        } else {
                          // Tapped: with the remote, focus has already opened it.
                          setState(() => _group = g);
                        }
                      },
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: TvFocusRegion(
              key: _panelKeys[_group],
              debugLabel: 'settings:${_group.name}',
              onEdge: (direction) =>
                  direction == TraversalDirection.left &&
                  (_groupsKey.currentState?.requestEntry() ?? false),
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: _rowsOf(_group),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------------ row kinds

  Widget _switch({
    required String title,
    String? subtitle,
    required IconData icon,
    required bool value,
    required ValueChanged<bool> onChange,
    bool enabled = true,
  }) {
    return SettingTile(
      title: title,
      subtitle: subtitle,
      icon: icon,
      enabled: enabled,
      trailing: (focused) => SettingToggle(value: value, focused: focused),
      onSelect: () => onChange(!value),
    );
  }

  /// A switch over a config flag.
  Widget _flag(String key, String title, IconData icon, {String? subtitle, bool enabled = true}) {
    return _switch(
      title: title,
      subtitle: subtitle,
      icon: icon,
      value: ref.watch(configProvider.select((c) => c.flag(key))),
      enabled: enabled,
      onChange: (value) => _config.set(key, value),
    );
  }

  /// A pick from [options]; the row shows the picked one's label (or [subtitle] if
  /// [value] is not among them).
  Widget _select<T extends Object>({
    required String title,
    String? subtitle,
    required IconData icon,
    required T? value,
    required List<TvPickerOption<T>> options,
    required ValueChanged<T> onChange,
    bool enabled = true,
    Widget? trailing,
  }) {
    final String? label = options.where((o) => o.value == value).firstOrNull?.label;
    return SettingTile(
      title: title,
      subtitle: label ?? subtitle,
      icon: icon,
      enabled: enabled,
      trailing: trailing == null ? null : (_) => trailing,
      onSelect: () async {
        final T? picked = await showTvPicker<T>(
          context,
          title: title,
          options: options,
          selected: value,
        );
        if (picked != null && picked != value) onChange(picked);
      },
    );
  }

  /// A pick over a config value.
  Widget _configSelect<T extends Object>(
    String key,
    String title,
    IconData icon,
    List<TvPickerOption<T>> options, {
    String? subtitle,
    bool enabled = true,
  }) {
    final Object? value = ref.watch(configProvider.select((c) => c[key]));
    return _select<T>(
      title: title,
      subtitle: subtitle,
      icon: icon,
      value: value is T ? value : null,
      options: options,
      enabled: enabled,
      onChange: (picked) => _config.set(key, picked),
    );
  }

  /// A value typed in or picked from presets, applied by [onChange] behind a spinner.
  Widget _value({
    required String id,
    required String title,
    required IconData icon,
    required String value,
    List<String> presets = const [],
    required Future<void> Function(String value) onChange,
    bool enabled = true,
  }) {
    final bool busy = _busy.contains(id);
    return SettingTile(
      title: title,
      subtitle: value,
      icon: icon,
      enabled: enabled && !busy,
      trailing: busy ? (focused) => SettingSpinner(focused: focused) : null,
      onSelect: () async {
        final String? picked = await showSettingValueDialog(
          context,
          title: title,
          value: value,
          presets: presets,
        );
        if (picked == null || picked == value) return;
        await _run(id, () => onChange(picked));
      },
    );
  }

  static List<TvPickerOption<int>> _seconds(Iterable<int> values) => [
        for (final int s in values) TvPickerOption(t('{{seconds}} seconds', {'seconds': s}), s),
      ];

  // ----------------------------------------------------------------------- appearance

  List<Widget> _appearance() {
    final DeviceConfig config = ref.watch(configProvider);
    final AccentColor accent = AccentColor.of(config.string('accentColor'));
    final String navigationKey = config.isTV ? 'tvNavigationOrder' : 'mobileNavigationOrder';
    final String tabsOffKey = config.isTV ? 'tvNavigationHidden' : 'mobileNavigationHidden';
    final List<ReorderItem> tabs = config.isTV ? tvNavigationItems : phoneNavigationItems;
    final List<String> tabsOff = config.strings(tabsOffKey);
    final List<String> hidden = config.strings('hiddenCountries');
    return [
      _select<String>(
        title: t('Theme scheme'),
        icon: LucideIcons.brush,
        // Never picked, a TV is dark.
        value: config.string('themeScheme') ?? (config.isTV ? 'dark' : 'system'),
        options: [
          TvPickerOption(t('System default'), 'system'),
          TvPickerOption(t('Dark'), 'dark'),
          TvPickerOption(t('Light'), 'light'),
        ],
        onChange: (value) => _config.set('themeScheme', value),
      ),
      _select<String>(
        title: t('Accent color'),
        icon: LucideIcons.palette,
        value: accent.id,
        options: [
          for (final AccentColor a in AccentColor.values)
            TvPickerOption(t(a.labelKey), a.id, leading: AccentDot(a)),
        ],
        trailing: AccentDot(accent),
        onChange: (value) => _config.set('accentColor', value),
      ),
      _select<String>(
        title: t('Interface language'),
        icon: LucideIcons.globe,
        value: I18n.language,
        options: const [
          TvPickerOption('Українська', 'uk'),
          TvPickerOption('English', 'en'),
          TvPickerOption('Русский', 'ru'),
          TvPickerOption('Español', 'es'),
        ],
        onChange: (language) async {
          await I18n.setLanguage(ref.read(storageProvider), language);
          _reloadApp();
        },
      ),
      _select<String>(
        title: t('Initial route'),
        icon: LucideIcons.route,
        value: startRoute(
          config.string('initialRoute') ?? 'Home',
          [for (final tab in tabs) tab.id],
          config.strings(navigationKey),
          tabsOff,
        ),
        options: [
          // The first item of the TV's drawer, and a tab of a phone.
          if (config.isTV) TvPickerOption(t('Account'), 'Account'),
          for (final tab in tabs)
            if (!tabsOff.contains(tab.id)) TvPickerOption(tab.label, tab.id),
        ],
        onChange: (route) => _config.set('initialRoute', route),
      ),
      SettingTile(
        title: t('Home tabs order'),
        subtitle: t('The first one opens on start.'),
        icon: LucideIcons.house,
        onSelect: () => showSettingReorder(
          context,
          title: t('Home tabs order'),
          items: [for (final MenuItem m in _api.homeMenu) (id: m.id, label: m.title, icon: null)],
          order: config.strings('homeTabOrder'),
          onChanged: (order) => _config.set('homeTabOrder', order),
        ),
      ),
      SettingTile(
        title: t('Navigation tabs'),
        subtitle: t('Choose which tabs the navigation bar has, and their order.'),
        icon: LucideIcons.listOrdered,
        onSelect: () => showSettingReorder(
          context,
          title: t('Navigation tabs'),
          items: tabs,
          order: config.strings(navigationKey),
          onChanged: (order) => _config.set(navigationKey, order),
          hidden: tabsOff,
          hiddenByDefault: (DeviceConfig.defaults[tabsOffKey]! as List).cast<String>(),
          locked: config.isTV ? const {} : const {kPhoneLockedTab},
          onHiddenChanged: (hidden) => _config.set(tabsOffKey, hidden),
        ),
      ),
      if (!config.isTV)
        _configSelect<String>('tabPosition', t('Tab position'), LucideIcons.panelTop, [
          TvPickerOption(t('Top'), 'top'),
          TvPickerOption(t('Bottom'), 'bottom'),
        ]),
      _configSelect<int>(config.isTV ? 'numberOfColumnsTV' : 'numberOfColumnsMobile', t('Columns in list'), LucideIcons.grid3x2, [
        for (int n = config.isTV ? 2 : 1; n <= 12; n++) TvPickerOption('$n', n),
      ]),
      SettingTile(
        title: t('Hidden countries'),
        subtitle: hidden.isEmpty
            ? t('Cover up films from the selected countries in the lists.')
            : hidden.join(', '),
        icon: LucideIcons.eyeOff,
        onSelect: () => showSettingMultiSelect(
          context,
          title: t('Hidden countries'),
          options: kFilmCountries,
          selected: hidden.toSet(),
          onChanged: (values) => _config.set(
            'hiddenCountries',
            [for (final String c in kFilmCountries) if (values.contains(c)) c],
          ),
        ),
      ),
      if (config.isTV)
        _flag('recentTwoColumnsTV', t('Two columns in recent'), LucideIcons.columns2,
            subtitle: t('Show recent items in two columns.')),
      _flag('accountPattern', t('Account page pattern'), LucideIcons.popcorn,
          subtitle: t('A colored ring and icons around the avatar: orange, or purple with premium.')),
      _switch(
        title: t('Local mode'),
        subtitle: t('Store bookmarks and watch history on this device only.'),
        icon: LucideIcons.cloudOff,
        value: config.isLocalLibrary,
        onChange: (value) {
          if (value) ref.read(localBookmarksProvider.notifier).ensureDefaultCategory();
          _config.set('isLocalLibrary', value);
        },
      ),
      if (config.isTV)
        _flag('isTVAwake', t('TV awake'), LucideIcons.monitorPlay, subtitle: t('Toggle TV awake.')),
      _flag('sortVoicesByRating', t('Sort voices by rating'), LucideIcons.arrowDown10,
          subtitle: t('Toggle sorting voices by rating.')),
      _flag('showVotesCount', t('Show votes count'), LucideIcons.users,
          subtitle: t('Show how many votes a rating is made of, next to it.')),
      _flag('showRecommendations', t('Recommendations'), LucideIcons.sparkles,
          subtitle: t('Show similar films at the bottom of a film page.')),
      _flag('showAgeRating', t('Show age rating'), LucideIcons.shieldAlert,
          subtitle: t('Show the age a film is rated for on its page.')),
      _flag('isContinueBtnEnabled', t('Continue button enabled'), LucideIcons.arrowRight,
          subtitle: t('Toggle continue button.')),
      _flag('isResetProgressBtnEnabled', t('Reset timecodes button'), LucideIcons.rotateCcw,
          subtitle: t('Adds a button to the film page that makes every episode start from the beginning.')),
      _flag(config.isTV ? 'commentPostingTV' : 'commentPostingMobile', t('Enable ability to add comments'), LucideIcons.messageSquarePlus,
          subtitle: t('Toggle writing comments and replies.')),
      if (config.isTV && ref.read(tvChannelsProvider).isSupported) ...[
        _flag('tvChannelsEnabled', t('Recommendations channels'), LucideIcons.rows3,
            subtitle: t('Show a row per home tab on the Android TV home screen.')),
        SettingTile(
          title: t('Add channels to the home screen'),
          subtitle: t('Android asks for each row separately.'),
          icon: LucideIcons.monitorUp,
          enabled: config.flag('tvChannelsEnabled') && !_busy.contains('channels'),
          trailing: _busy.contains('channels') ? (focused) => SettingSpinner(focused: focused) : null,
          onSelect: () => _run('channels', () async {
            final int added = await ref.read(tvChannelsProvider).addToHome();
            Messages.show(t(added > 0 ? 'Added to the home screen' : 'No channels were added'));
          }),
        ),
      ],
      if (config.isTV && ref.read(deviceProvider).isTvHardware)
        _flag('tvSearchEnabled', t('Search from the TV home screen'), LucideIcons.search,
            subtitle: t('Show films from the app in the Android TV search.')),
      if (ref.watch(compatibleRendererProvider).value case final bool compatible)
        _switch(
          title: t('Compatibility mode'),
          subtitle: t('Draws the interface the old way. Turn it on if pictures are missing or look wrong.'),
          icon: LucideIcons.monitorCog,
          value: compatible,
          onChange: (value) async {
            if (await showTvConfirm(context, title: t('Are you sure?'), message: t('The app will restart.'))) {
              await setCompatibleRenderer(value);
            }
          },
        ),
    ];
  }

  // -------------------------------------------------------------------------- network

  List<Widget> _network() {
    // The API keeps its config outside Riverpod; rows are rebuilt after every change
    // by the busy state around it.
    final RezkaApi api = _api;
    final bool official = api.isOfficialMode;
    final bool autoCdn = api.config.autoCdn;
    final String? secondary = ref.watch(secondaryAccountProvider);
    final bool guest = ref.watch(configProvider.select((c) => c.flag('videosWithoutAccount')));
    return [
      _switch(
        title: t('Official mode'),
        subtitle: t('Links will be used as in the official application.'),
        icon: LucideIcons.shieldCheck,
        value: official,
        enabled: !_busy.contains('official'),
        onChange: (value) async {
          final bool confirmed = await showTvConfirm(
            context,
            title: t('Are you sure?'),
            message: t("Log in to use official mode, otherwise, films won't load. Please wait a bit after enabling."),
          );
          if (confirmed) await _run('official', () => _setOfficialMode(value));
        },
      ),
      _value(
        id: 'provider',
        title: t('Provider'),
        icon: LucideIcons.cloudCog,
        value: api.configuredProvider,
        presets: RezkaApi.defaultProviders,
        onChange: _setProvider,
      ),
      _switch(
        title: t('Automatic CDN'),
        subtitle: t('Toggle automatic CDN usage.'),
        icon: LucideIcons.folderLock,
        value: autoCdn,
        onChange: (value) async {
          if (!await showTvConfirm(context, title: t('Are you sure?'))) return;
          setState(() => api.setConfig('autoCdn', value));
        },
      ),
      _value(
        id: 'cdn',
        title: t('CDN'),
        icon: LucideIcons.folderCog,
        value: api.cdn,
        presets: RezkaApi.defaultCDNs,
        enabled: !autoCdn,
        onChange: _setCdn,
      ),
      _switch(
        title: t('Images from the provider'),
        subtitle: t('Takes images right from the address of the current provider. Useful if they take long to appear.'),
        icon: LucideIcons.image,
        value: ref.watch(configProvider.select((c) => c.flag('imagesFromMirror'))),
        onChange: (value) {
          _config.set('imagesFromMirror', value);
          // The ones that failed try again.
          _reloadApp();
        },
      ),
      _value(
        id: 'shareLink',
        title: t('Official mode share link'),
        icon: LucideIcons.externalLink,
        value: api.config.officialModeShareLink,
        presets: RezkaApi.defaultProviders,
        enabled: official,
        onChange: (value) async => api.setConfig('officialModeShareLink', trimUrl(value)),
      ),
      _value(
        id: 'userAgent',
        title: t('Useragent'),
        icon: LucideIcons.userCog,
        value: api.config.userAgent,
        onChange: (value) async => api.setConfig('userAgentNew', value),
      ),
      _flag('strictConnectionCheck', t('Strict connection check'), LucideIcons.globeLock,
          subtitle: t('Toggle strict connection check.')),
      SettingTile(
        title: t('Reset the site check'),
        subtitle: t('If the site does not open: passes its robot check anew. You stay logged in.'),
        icon: LucideIcons.botOff,
        enabled: !_busy.contains('botChecks'),
        trailing: _busy.contains('botChecks') ? (focused) => SettingSpinner(focused: focused) : null,
        onSelect: () => _run('botChecks', () async {
          await _api.resetBotChecks();
          Messages.show(t('The site check is reset'));
          // Pages that failed to load try again.
          _reloadApp();
        }),
      ),
      _switch(
        title: t('Videos without an account'),
        subtitle: [
          t('Videos are requested as if you were not logged in, everything else stays with your account. Useful if it plays nothing without premium.'),
          if (official) t('In the official mode they are taken from the provider above.'),
        ].join(' '),
        icon: LucideIcons.userRoundX,
        value: guest,
        enabled: !_busy.contains('guest'),
        onChange: (value) => _run('guest', () => _setGuest(value)),
      ),
      SettingTile(
        title: t('Second account'),
        subtitle: guest
            ? t('Not used while videos are requested without an account.')
            : secondary == null
                ? t('Videos are requested as this account, everything else stays with the main one.')
                : secondary.isEmpty
                    ? t('Logged in')
                    : secondary,
        icon: LucideIcons.userRoundPlus,
        onSelect: () async {
          final SecondaryAccountNotifier account = ref.read(secondaryAccountProvider.notifier);
          if (secondary == null) {
            await showLoginDialog(context, title: t('Second account'), onLogin: account.login);
          } else if (await showTvConfirm(context, title: t('Log out of this account?'))) {
            account.logout();
          }
        },
      ),
    ];
  }

  /// A guest cannot use the official mirror, so the provider has to answer first.
  Future<void> _setGuest(bool value) async {
    if (value) {
      try {
        await _api.validateGuest();
      } catch (_) {
        throw HttpException(t(
          'Pick a working provider first: {{provider}} does not answer',
          {'provider': _api.guestProvider},
        ));
      }
    }
    _config.set('videosWithoutAccount', value);
  }

  /// RN onOfficialModeChange: switch, then sign in again against the new host; when
  /// that fails, switch back.
  Future<void> _setOfficialMode(bool value) async {
    final RezkaApi api = _api;
    api.materializeProviderOverride();
    api.setConfig('officialMode', value ? '1' : '');
    try {
      await ref.read(sessionProvider.notifier).reLogin();
      await ref.read(secondaryAccountProvider.notifier).reLogin();
    } catch (error) {
      Messages.error(value
          ? error
          : t('Provider is not available. Update the provider before disabling official mode.'));
      api.setConfig('officialMode', value ? '' : '1');
      try {
        await ref.read(sessionProvider.notifier).reLogin();
      } catch (_) {}
      return;
    }
    _reloadApp();
  }

  /// RN onProviderChange: the mirror has to answer first; in the unofficial mode the
  /// accounts are then signed in there again.
  Future<void> _setProvider(String input) async {
    final String value = trimUrl(input);
    final RezkaApi api = _api;
    api.materializeProviderOverride();
    final String previous = api.config.provider;
    final Object? officialMode = api.config.officialMode;
    final bool wasOfficial = api.config.isOfficialMode;
    // Checked as itself, not through the official mirror.
    api.setConfig('officialMode', '');
    try {
      await api.validateUrl(value);
      api.setConfig('provider', value);
      if (!wasOfficial) {
        await ref.read(sessionProvider.notifier).reLogin();
        await ref.read(secondaryAccountProvider.notifier).reLogin();
      }
    } catch (error) {
      api.setConfig('provider', previous);
      api.setConfig('officialMode', officialMode);
      if (!wasOfficial) {
        try {
          await ref.read(sessionProvider.notifier).reLogin();
        } catch (_) {}
      }
      rethrow;
    }
    api.setConfig('officialMode', officialMode);
    if (!wasOfficial) _reloadApp();
  }

  /// RN onCDNChange: a film's first stream has to load from the new CDN.
  Future<void> _setCdn(String input) async {
    final String value = trimUrl(input);
    final RezkaApi api = _api;
    final String previous = api.config.cdn;
    api.setConfig('cdn', value);
    try {
      await api.validateCdn();
    } catch (_) {
      api.setConfig('cdn', previous);
      rethrow;
    }
  }

  // --------------------------------------------------------------------------- player

  // ------------------------------------------------------------------------ downloads

  List<Widget> _downloads() {
    final List<DownloadDirectory> directories =
        ref.watch(downloadDirectoriesProvider).value ?? const [];
    final String? stored = ref.watch(configProvider.select((c) => c.string('downloadsPath')));
    final String? path = stored ?? directories.where((d) => d.primary).firstOrNull?.path;
    return [
      SettingTile(
        title: t('Downloads path'),
        subtitle: path ?? '',
        icon: LucideIcons.folderDown,
        onSelect: () async {
          final String? picked = await showTvPicker<String>(
            context,
            title: t('Downloads path'),
            options: [for (final d in directories) TvPickerOption(d.label, d.path)],
            selected: path,
          );
          if (picked != null && picked != path) _config.set('downloadsPath', picked);
        },
      ),
      _flag('downloadsSaveSubtitles', t('Download subtitles'), LucideIcons.captions,
          subtitle: t('Toggle download subtitles.')),
      _flag('downloadsSavePoster', t('Download poster'), LucideIcons.bookImage,
          subtitle: t('Toggle download poster.')),
      _configSelect<int>(
        'downloadsMaxParallel',
        t('Parallel downloads'),
        LucideIcons.arrowDownUp,
        [for (final int n in kMaxParallelDownloads) TvPickerOption('$n', n)],
      ),
      SettingTile(
        title: t('Find downloads'),
        subtitle: t(
          'Puts films downloaded earlier back on the list, for example after the app was reinstalled.',
        ),
        icon: LucideIcons.folderSearch,
        enabled: !_busy.contains('findDownloads'),
        trailing:
            _busy.contains('findDownloads') ? (focused) => SettingSpinner(focused: focused) : null,
        onSelect: () => _run('findDownloads', () => findLostDownloads(context, ref)),
      ),
    ];
  }

  List<Widget> _player() {
    final DeviceConfig config = ref.watch(configProvider);
    final PlayerStorage storage = ref.read(playerStorageProvider);
    final bool hasPip = ref.watch(playerCapabilitiesProvider).value?.pip ?? false;
    final bool isTV = ref.watch(isTvProvider);
    return [
      _select<String>(
        title: t('Player video quality'),
        icon: LucideIcons.settings2,
        value: storage.quality,
        options: [
          for (final String q in [kMaxQuality, '4K', '2K', '1080p Ultra', '1080p', '720p', '480p', '360p'])
            TvPickerOption(qualityLabel(q), q),
        ],
        onChange: (quality) => setState(() => storage.quality = quality),
      ),
      _flag('playerSaveQuality', t('Save player video quality'), LucideIcons.pin,
          subtitle: t('Toggle save quality.')),
      _flag('playerAskQuality', t('Ask quality'), LucideIcons.circleQuestionMark,
          subtitle: t('Toggle ask quality.')),
      _configSelect<int>('playerRewindSeconds', t('Player forward rewind seconds'),
          LucideIcons.fastForward, _seconds([for (int i = 1; i <= 12; i++) i * 5])),
      _configSelect<int>('playerBackwardRewindSeconds', t('Player backward rewind seconds'),
          LucideIcons.rewind, _seconds([for (int i = 1; i <= 12; i++) i * 5])),
      _flag('playerStoryboard', t('Preview frames'), LucideIcons.film,
          subtitle: t('Show a frame of the video at the position being sought to.')),
      _flag('playerStoryboardAdjacentFrames', t('Adjacent preview frames'), LucideIcons.images,
          subtitle: t('Show the previous and the next preview frame beside the current one while seeking.'),
          enabled: config.flag('playerStoryboard')),
      _select<String>(
        title: t('Player default aspect ratio'),
        icon: LucideIcons.maximize2,
        value: normalizeAspectRatio(config.string('playerDefaultAspectRatio')),
        options: [for (final String a in kAspectRatios) TvPickerOption(aspectRatioLabel(a), a)],
        onChange: (value) => _config.set('playerDefaultAspectRatio', value),
      ),
      _flag('playerAutoNextEpisode', t('Auto next episode'), LucideIcons.stepForward,
          subtitle: t('Toggle auto next episode.')),
      _flag('playerKeepTimeOnVoiceChange', t('Keep time on voice change'), LucideIcons.timer,
          subtitle: t('Switching the voice keeps the current position instead of the one saved for it.')),
      _flag('hidePremiumVoices', t('Hide paid voices'), LucideIcons.micOff,
          subtitle: t('Leave out voices that need premium, unless one of your accounts has it.')),
      if (!isTV) ..._gestures(config),
      _select<double>(
        title: t('Player default speed'),
        icon: LucideIcons.gauge,
        value: config.number('playerDefaultSpeed'),
        options: [for (final double s in kSpeeds) TvPickerOption(formatSpeed(s), s)],
        onChange: (value) => _config.set('playerDefaultSpeed', value),
      ),
      if (isTV) ...[
        _flag('playerStopPlayOnButtonTV', t('Stop play on button TV'), LucideIcons.circleArrowRight,
            subtitle: t('Toggle stop play on button TV.')),
        _flag('playerStopPlayShowInterfaceTV', t('Stop play show interface on button TV'),
            LucideIcons.dock,
            subtitle: t('Toggle stop play show interface on button TV.'),
            enabled: config.flag('playerStopPlayOnButtonTV')),
      ],
      _flag('playerTrackKeysEpisodesTV', t('Next and Previous switch episodes'), LucideIcons.skipForward,
          subtitle: isTV
              ? t('These buttons of the remote go to another episode of a series instead of winding.')
              : t('In the notification shade, on the lock screen and on headphones, these buttons go to another episode of a series.')),
      _flag('playerShowBufferTime', t('Show buffer time'), LucideIcons.loaderCircle,
          subtitle: t('Toggle buffer time display.')),
      _flag('playerShowEndTime', t('Show end time'), LucideIcons.moveRight,
          subtitle: t('Toggle end time display.')),
      _flag('playerShowEpisodeName', t('Show episode name'), LucideIcons.tag,
          subtitle: t('Show the name the schedule gives the episode under the title in the player.')),
      _flag('playerShowEpisodeDate', t('Show episode date'), LucideIcons.calendarDays,
          subtitle: t('Append the air date to the episode name, as "name (date)".'),
          enabled: config.flag('playerShowEpisodeName')),
      _select<int>(
        title: t('Player buffer time settings'),
        icon: LucideIcons.loader,
        // 0 stands for "auto", which is stored as no value.
        value: (config['playerBufferTimeSetting'] as num?)?.toInt() ?? 0,
        options: [
          TvPickerOption(t('Auto'), 0),
          ..._seconds([for (int i = 1; i <= 12; i++) i * 15]),
        ],
        onChange: (value) => _config.set('playerBufferTimeSetting', value == 0 ? null : value),
      ),
      _configSelect<int>(
        'playerBackBufferTimeSetting',
        t('Player rewind buffer'),
        LucideIcons.rewind,
        [TvPickerOption(t('Off'), 0), ..._seconds([for (int i = 1; i <= 12; i++) i * 15])],
        subtitle: t('How much played video is kept in memory so rewinding does not reload it.'),
      ),
      if (isTV)
        _flag('playerAutoFrameRateEnabled', t('Frame rate matching (AFR)'), LucideIcons.monitorCog,
            subtitle: t('Adds a button to the player that matches the TV refresh rate to the video.')),
      if (isTV)
        _flag('playerPictureInPictureTV', t('Picture in picture'), LucideIcons.pictureInPicture2,
            subtitle: hasPip
                ? t('Adds a button to the player that shrinks the video to a small window over other apps.')
                : t('Not supported by this device.'),
            enabled: hasPip),
      _flag('playerVolumeNormalizationEnabled', t('Volume normalization'), LucideIcons.audioLines,
          subtitle: t('Adds a button to the player that makes loud scenes quieter and quiet dialogue louder.')),
      _configSelect<String>(
        'playerVolumeNormalizationStrength',
        t('Normalization strength'),
        LucideIcons.gauge,
        [
          TvPickerOption(t('Gentle'), 'light'),
          TvPickerOption(t('Moderate'), 'medium'),
          TvPickerOption(t('Strong'), 'strong'),
        ],
        enabled: config.flag('playerVolumeNormalizationEnabled'),
      ),
      _flag('playerSubtitlesCustomStyle', t('Custom subtitles style'), LucideIcons.captions,
          subtitle: t('Style the subtitles here instead of following the system captioning settings.')),
      for (final SubtitleStyleSetting setting in subtitleStyleSettings())
        _select<Object>(
          title: setting.label,
          subtitle: setting.subtitle,
          icon: setting.icon,
          value: config[setting.key],
          options: setting.options,
          enabled: config.flag('playerSubtitlesCustomStyle'),
          onChange: (value) => _config.set(setting.key, value),
        ),
      _flag('playerDualSubtitles', t('Two subtitles at once'), LucideIcons.languages,
          subtitle: t(
              'The list of subtitles in the player gets a second one. The languages picked are remembered.')),
      if (config.flag('playerDualSubtitles'))
        for (final SubtitleStyleSetting setting in secondSubtitleStyleSettings())
          _select<Object>(
            title: '${t('Second subtitles')}: ${setting.label.toLowerCase()}',
            subtitle: setting.subtitle,
            icon: setting.icon,
            value: config[setting.key],
            options: setting.options,
            onChange: (value) => _config.set(setting.key, value),
          ),
    ];
  }

  /// What fingers do in the player, so phones only.
  List<Widget> _gestures(DeviceConfig config) {
    final bool volume = config.flag('playerVolumeGesture');
    final bool brightness = config.flag('playerBrightnessGesture');
    return [
      _select<double>(
        title: t('Player long press speed'),
        icon: LucideIcons.circleGauge,
        value: config.number('playerLongPressSpeed'),
        options: [
          for (int i = 1; i <= 12; i++) TvPickerOption(formatSpeed(i * 0.25), i * 0.25),
        ],
        onChange: (value) => _config.set('playerLongPressSpeed', value),
      ),
      _flag('playerVolumeGesture', t('Volume gesture'), LucideIcons.volume2,
          subtitle: t('Slide up and down on the right half of the player to change the volume.')),
      _flag('playerBrightnessGesture', t('Brightness gesture'), LucideIcons.sun,
          subtitle: t('Slide up and down on the left half of the player to change the screen brightness.')),
      // One gesture alone owns the whole width: there are no sides to swap.
      _flag('playerSwapGestureSides', t('Swap gesture sides'), LucideIcons.arrowLeftRight,
          subtitle: t('Put the volume on the left half of the player and the brightness on the right.'),
          enabled: volume && brightness),
      _select<double>(
        title: t('Gesture step'),
        icon: LucideIcons.moveVertical,
        value: config.number('playerGestureStep'),
        options: [
          for (final double s in const [0.5, 0.75, 1.0, 1.5, 2.0, 2.5, 3.0])
            TvPickerOption(formatSpeed(s), s),
        ],
        enabled: volume || brightness,
        onChange: (value) => _config.set('playerGestureStep', value),
      ),
      _flag('playerSaveBrightness', t('Remember brightness'), LucideIcons.pin,
          subtitle: t('Open the player at the brightness it was last left at.'),
          enabled: brightness),
    ];
  }

  // ---------------------------------------------------------------------------- about

  /// A TV rarely has a browser: it shows a code for a phone to scan.
  Future<void> _openLink({
    required String title,
    required String link,
    required String openLabel,
    required String image,
  }) =>
      ref.read(isTvProvider)
          ? showSettingQr(context, title: title, link: link, openLabel: openLabel, image: image)
          : openLinkInBrowser(link);

  /// A phone is touched by accident more easily, so it takes three taps.
  void _onVersion() {
    if (!ref.read(isTvProvider)) {
      final DateTime now = DateTime.now();
      _versionTaps = now.difference(_versionTappedAt) < _tapWindow ? _versionTaps + 1 : 1;
      _versionTappedAt = now;
      if (_versionTaps < 3) return;
      _versionTaps = 0;
    }
    _config.set('securedSettings', true);
  }

  List<Widget> _about() {
    return [
      SettingTile(
        title: 'Telegram',
        subtitle: t('Go to Telegram'),
        icon: LumenIcons.telegram,
        onSelect: () => _openLink(
          title: 'Telegram',
          link: _telegramLink,
          openLabel: t('Go to Telegram'),
          image: 'assets/images/telegram-qr.png',
        ),
      ),
      SettingTile(
        title: 'Github',
        subtitle: t('Go to GitHub'),
        icon: LumenIcons.github,
        onSelect: () => _openLink(
          title: 'Github',
          link: _githubLink,
          openLabel: t('Go to GitHub'),
          image: 'assets/images/github-qr.png',
        ),
      ),
      SettingTile(
        title: t('App version'),
        subtitle: ref.watch(_appVersionProvider).value ?? '',
        icon: LucideIcons.info,
        // The way to the time share switch for those who know it (RN securedSettings).
        onSelect: _onVersion,
      ),
      _flag('checkForUpdates', t('Check for updates'), LucideIcons.refreshCw,
          subtitle: t('Toggle check for updates.')),
      if (ref.watch(configProvider.select((c) => c.flag('securedSettings'))))
        _flag('isFirestore', t('Time share'), LucideIcons.cloud,
            subtitle: t('Toggle time share. It will consume more data.')),
    ];
  }
}
