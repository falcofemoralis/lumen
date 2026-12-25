import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../api/rezka/rezka_api.dart';
import '../core/config.dart';
import '../core/i18n.dart';
import '../core/messages.dart';
import '../core/session.dart';
import '../theme.dart';
import '../tv/tv_focus_region.dart';
import '../tv/tv_focusable.dart';
import '../widgets/login_form.dart';
import '../widgets/lumen_icons.dart';
import '../widgets/poster_image.dart';
import '../widgets/tv_button.dart';
import '../widgets/tv_dialog.dart';
import 'settings/setting_tiles.dart';

enum _Slide {
  welcome(
    'Welcome to {{name}}',
    'Your gateway to unlimited movies. Let’s set things up!',
    LucideIcons.clapperboard,
  ),
  device(
    'Personalize Your Experience',
    'Choose your device type for a tailored movie-watching journey.',
    LucideIcons.monitorCog,
  ),
  provider(
    'Select Your Content Provider',
    'Connect with streaming services for the best selection.',
    LucideIcons.cloudCog,
  ),
  login(
    'Sign In to an Account',
    'Log in to sync your content and enjoy a seamless experience.',
    LucideIcons.userCog,
  ),
  cdn(
    'Optimize Streaming Performance',
    'Choose a content delivery network (CDN) for faster streaming.',
    LucideIcons.folderCog,
  ),
  complete(
    'Setup Complete!',
    'You’re all set. Grab some popcorn and start watching!',
    LucideIcons.circleCheck,
  );

  const _Slide(this.titleKey, this.subtitleKey, this.icon);

  final String titleKey;
  final String subtitleKey;
  final IconData icon;
}

/// The outcome of a slide's Validate button.
enum _Check { idle, running, valid, invalid }

/// First-start setup (RN WelcomeScreen), shown until `isConfigured`: device type,
/// provider, account and CDN, one per slide. Everything has a working default, so
/// pressing Next all the way through is enough. Back goes to the previous slide.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  _Slide _slide = _Slide.welcome;
  final FocusNode _nextNode = FocusNode(debugLabel: 'welcome:next');

  _Check _check = _Check.idle;

  /// Bumped whenever the value being checked changes, so a late answer is dropped.
  int _checkId = 0;

  RezkaApi get _api => ref.read(apiProvider);

  @override
  void dispose() {
    _nextNode.dispose();
    super.dispose();
  }

  void _show(_Slide slide) {
    setState(() {
      _slide = slide;
      _resetCheck();
    });
    // Slides differ in what is focusable; the Next button is on all of them.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nextNode.requestFocus();
    });
  }

  void _resetCheck() {
    _checkId++;
    _check = _Check.idle;
  }

  void _back() {
    if (_slide.index == 0) {
      SystemNavigator.pop();
    } else {
      _show(_Slide.values[_slide.index - 1]);
    }
  }

  Future<void> _next() async {
    if (_slide == _Slide.complete) {
      Messages.show(t('Welcome to the app!'));
      ref.read(configProvider.notifier).set('isConfigured', true);
      return;
    }
    if (_slide == _Slide.login && _api.isOfficialMode && !ref.read(sessionProvider)) {
      await _explainOfficialMode();
      return;
    }
    _show(_Slide.values[_slide.index + 1]);
  }

  /// The official mirror serves nothing without an account.
  Future<void> _explainOfficialMode() => showTvDialog<void>(
        context,
        label: t('Official mode requires sign-in'),
        builder: (context) => Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 16,
            children: [
              InfoBlock(
                title: t('Official mode requires sign-in'),
                subtitle: t(
                  'You are currently in official mode but not signed in. Please sign in to continue.',
                ),
              ),
              TvButton(
                label: t('OK'),
                autofocus: true,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      );

  // --------------------------------------------------------------------------- changes

  /// The session belongs to a mirror (RN logs out on this slide as well).
  Future<void> _changeSite(void Function() change) async {
    _api.materializeProviderOverride();
    change();
    setState(_resetCheck);
    await ref.read(sessionProvider.notifier).logout();
  }

  Future<void> _pickProvider() async {
    final String? picked = await showSettingValueDialog(
      context,
      title: t('Provider'),
      value: _api.configuredProvider,
      presets: RezkaApi.defaultProviders,
    );
    if (picked == null || !mounted) return;
    final String value = trimUrl(picked);
    if (value == _api.configuredProvider) return;
    await _changeSite(() => _api.setConfig('provider', value));
  }

  Future<void> _pickCdn() async {
    final String? picked = await showSettingValueDialog(
      context,
      title: t('CDN'),
      value: _api.cdn,
      presets: RezkaApi.defaultCDNs,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _api.setConfig('cdn', trimUrl(picked));
      _resetCheck();
    });
  }

  Future<void> _validate(Future<void> Function() check, String failure) async {
    if (_check == _Check.running) return;
    final int id = ++_checkId;
    setState(() => _check = _Check.running);
    _Check result = _Check.valid;
    try {
      await check();
    } catch (_) {
      result = _Check.invalid;
    }
    if (!mounted || id != _checkId) return;
    if (result == _Check.invalid) Messages.error(failure);
    setState(() => _check = result);
  }

  Future<void> _login() async {
    final bool signedIn = await showLoginDialog(context);
    if (signedIn && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _nextNode.requestFocus();
      });
    }
  }

  // ---------------------------------------------------------------------------- layout

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        body: TvFocusRegion(
          debugLabel: 'welcome',
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: SafeArea(
                minimum: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(
                          clipBehavior: Clip.none,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            // The slide on its way out must not catch focus.
                            layoutBuilder: (current, previous) => Stack(
                              alignment: Alignment.center,
                              children: [
                                for (final Widget child in previous) ExcludeFocus(child: child),
                                ?current,
                              ],
                            ),
                            child: KeyedSubtree(key: ValueKey(_slide), child: _buildSlide()),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _buildNavigation(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavigation() {
    return SizedBox(
      height: 48,
      child: Row(
        spacing: 16,
        children: [
          if (_slide.index > 0)
            TvFocusable(
              onSelect: _back,
              ripple: const BorderRadius.all(Radius.circular(24)),
              builder: (context, focused) => Container(
                width: 48,
                decoration: BoxDecoration(
                  color: focused ? AppColors.focused : const Color(0x00000000),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  LucideIcons.chevronLeft,
                  size: 28,
                  color: focused ? AppColors.textFocused : AppColors.text,
                ),
              ),
            ),
          Expanded(
            child: TvFocusable(
              focusNode: _nextNode,
              autofocus: true,
              onSelect: _next,
              ripple: const BorderRadius.all(Radius.circular(16)),
              builder: (context, focused) => Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: focused ? AppColors.focused : AppColors.button,
                  borderRadius: const BorderRadius.all(Radius.circular(16)),
                ),
                child: Text(
                  _slide == _Slide.complete ? t('Complete') : t('Next'),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: focused ? AppColors.textFocused : AppColors.text,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSlide() {
    final Profile? profile =
        _slide == _Slide.login ? ref.watch(profileProvider).value : null;
    final Widget? body = switch (_slide) {
      _Slide.welcome || _Slide.complete => null,
      _Slide.device => _buildDevice(),
      _Slide.provider => _buildProvider(),
      _Slide.login => _buildLogin(),
      _Slide.cdn => _buildCdn(),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        if (_slide == _Slide.welcome)
          Image.asset('assets/images/app-icon-all.png', width: 72, height: 72)
        else if (profile != null && profile.avatar.isNotEmpty)
          PosterImage(url: profile.avatar, width: 54, height: 54, circle: true)
        else
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(color: AppColors.button, shape: BoxShape.circle),
            child: Icon(_slide.icon, size: 28, color: AppColors.text),
          ),
        Text(
          profile != null
              ? t('Welcome back, {{user}}!', {'user': profile.name})
              : t(_slide.titleKey, {'name': 'Lumen'}).replaceAll('\n ', '\n'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
        ),
        Text(
          profile != null ? profile.email : t(_slide.subtitleKey),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, color: AppColors.textSecondary),
        ),
        if (body != null) Padding(padding: const EdgeInsets.only(top: 8), child: body),
      ],
    );
  }

  Widget _buildDevice() {
    final bool isTv = ref.watch(isTvProvider);
    return Column(
      spacing: 8,
      children: [
        for (final (bool tv, String title, String subtitle, IconData icon) in [
          (true, 'TV Version', 'Suits for TV', LumenIcons.tv),
          (false, 'Mobile Version', 'Suits for mobile', LumenIcons.phone),
        ])
          _DeviceTile(
            title: t(title),
            subtitle: t(subtitle),
            icon: icon,
            selected: tv == isTv,
            onSelect: () => ref.read(configProvider.notifier).set('isTV', tv),
          ),
      ],
    );
  }

  Widget _buildProvider() {
    final bool official = _api.isOfficialMode;
    return Column(
      spacing: 4,
      children: [
        SettingTile(
          rounded: true,
          title: t('Provider'),
          subtitle: _api.configuredProvider,
          icon: LucideIcons.cloudCog,
          enabled: !official,
          onSelect: _pickProvider,
        ),
        SettingTile(
          rounded: true,
          title: t('Official mode'),
          icon: LucideIcons.shieldCheck,
          trailing: (focused) => SettingToggle(value: official, focused: focused),
          onSelect: () => _changeSite(() => _api.setConfig('officialMode', official ? '' : '1')),
        ),
        _buildValidate(() => _api.validateUrl(_api.provider), t('Invalid provider')),
      ],
    );
  }

  Widget _buildLogin() {
    // Signed in: the slide's heading shows who.
    if (ref.watch(sessionProvider)) return const SizedBox.shrink();
    return TvButton(label: t('Sign in'), icon: LucideIcons.logIn, onPressed: _login);
  }

  Widget _buildCdn() {
    final bool automatic = _api.config.autoCdn;
    return Column(
      spacing: 4,
      children: [
        SettingTile(
          rounded: true,
          title: t('CDN'),
          subtitle: _api.cdn,
          icon: LucideIcons.folderCog,
          enabled: !automatic,
          onSelect: _pickCdn,
        ),
        SettingTile(
          rounded: true,
          title: t('Automatic'),
          icon: LucideIcons.folderLock,
          trailing: (focused) => SettingToggle(value: automatic, focused: focused),
          onSelect: () => setState(() {
            _api.setConfig('autoCdn', !automatic);
            _resetCheck();
          }),
        ),
        _buildValidate(_api.validateCdn, t('Invalid CDN')),
      ],
    );
  }

  Widget _buildValidate(Future<void> Function() check, String failure) {
    final (IconData icon, Color? color) = switch (_check) {
      _Check.idle || _Check.running => (LucideIcons.refreshCw, null),
      _Check.valid => (LucideIcons.check, const Color(0xFF2E9E44)),
      _Check.invalid => (LucideIcons.circleAlert, AppColors.secondary),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Opacity(
        opacity: _check == _Check.running ? 0.5 : 1,
        child: TvButton(
          label: t('Validate'),
          icon: icon,
          iconColor: color,
          onPressed: () => _validate(check, failure),
        ),
      ),
    );
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onSelect,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      onSelect: onSelect,
      ripple: const BorderRadius.all(Radius.circular(16)),
      builder: (context, focused) {
        final Color color = focused ? AppColors.textFocused : AppColors.text;
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: focused
                ? AppColors.focused
                : selected
                    ? AppColors.primary
                    : AppColors.button,
            borderRadius: const BorderRadius.all(Radius.circular(16)),
          ),
          child: Row(
            spacing: 16,
            children: [
              Icon(icon, size: 36, color: color),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: color),
                    ),
                    Text(subtitle, style: TextStyle(fontSize: 14, color: color)),
                  ],
                ),
              ),
              // The blue of the picked one is covered by focus, so it is ticked too.
              if (selected) Icon(LucideIcons.check, size: 24, color: color),
            ],
          ),
        );
      },
    );
  }
}
