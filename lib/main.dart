import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'api/providers.dart';
import 'app/phone_shell.dart';
import 'app/tv_shell.dart';
import 'core/app_reload.dart';
import 'core/config.dart';
import 'core/device.dart';
import 'core/i18n.dart';
import 'core/messages.dart';
import 'core/providers.dart';
import 'core/storage.dart';
import 'core/system_bars.dart';
import 'downloads/downloads.dart';
import 'integrations/background.dart';
import 'integrations/integrations.dart';
import 'integrations/launch_requests.dart';
import 'net/site_images.dart';
import 'screens/welcome_screen.dart';
import 'theme.dart';
import 'tv/tv_focus_region.dart';
import 'tv/tv_focusable.dart';
import 'tv/tv_scale.dart';
import 'widgets/cloudflare_solver.dart';
import 'widgets/phone_text_scale.dart';

/// Start with `--dart-define=PERF_OVERLAY=true` to show Flutter's frame-time graphs.
/// The overlay can also be toggled on the device with the remote's Menu / Info key.
const bool _perfOverlayOnStart = bool.fromEnvironment('PERF_OVERLAY');

/// Where BackgroundDart.kt starts Dart while the app is closed.
@pragma('vm:entry-point')
Future<void> backgroundMain() => runBackground();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Keeps only the icons in use in the APK, also of the package's fonts the app does not use.
  LucideIcons.forceCompileTimeTreeShaking();
  // Bound decoded-image memory for low-RAM TV boxes (posters are decoded at display size).
  PaintingBinding.instance.imageCache.maximumSizeBytes = 64 << 20;

  final (AppStorage storage, DeviceInfo device) = await (AppStorage.init(), DeviceInfo.load()).wait;
  await I18n.init(storage);

  final ProviderContainer container = ProviderContainer(
    overrides: [
      storageProvider.overrideWithValue(storage),
      deviceProvider.overrideWithValue(device),
    ],
  );
  SiteImageCache.install(container.read(siteImagesProvider));
  // Takes note of what finished while the app was closed, and goes on with the rest.
  container.read(downloadsProvider);
  registerCloudflareSolver(container.read(cloudflareProvider));
  serveBackgroundTasks(container);
  // Not awaited: the shell opens it whenever it comes.
  unawaited(container.read(launchRequestsProvider.notifier).init());

  runApp(UncontrolledProviderScope(container: container, child: const LumenApp()));
}

/// A TV that comes back after this long was walked away from, not paused (RN useAwake).
const Duration _reloadAfterAway = Duration(hours: 4);

class LumenApp extends ConsumerStatefulWidget {
  const LumenApp({super.key});

  @override
  ConsumerState<LumenApp> createState() => _LumenAppState();
}

class _LumenAppState extends ConsumerState<LumenApp> with WidgetsBindingObserver {
  bool _perfOverlay = _perfOverlayOnStart;
  late final AppLifecycleListener _lifecycle;
  late final Integrations _integrations;
  DateTime? _hiddenAt;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    WidgetsBinding.instance.addObserver(this);
    AppColors.palette = _palette;
    _applyMode(ref.read(isTvProvider));
    _integrations = Integrations(ref);
    _lifecycle = AppLifecycleListener(
      onHide: () => _hiddenAt = DateTime.now(),
      onShow: _onShow,
    );
  }

  void _applyMode(bool isTV) {
    tvFocusVisible.value = isTV;
    touchRipples = !isTV;
    showSystemBars(isTV: isTV);
  }

  AppPalette get _palette {
    final DeviceConfig config = ref.read(configProvider);
    final bool isDark = isDarkTheme(
      config.string('themeScheme'),
      isTV: config.isTV,
      system: WidgetsBinding.instance.platformDispatcher.platformBrightness,
    );
    return (isDark ? AppPalette.dark : AppPalette.light)
        .withAccent(AccentColor.of(config.string('accentColor')));
  }

  @override
  void didChangePlatformBrightness() => applyPalette(_palette);

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lifecycle.dispose();
    _integrations.dispose();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  /// "TV awake": a TV box never kills a backgrounded app, so after hours away it comes
  /// back with stale listings and sessions; starting the screens over is the way out.
  void _onShow() {
    _integrations.onShow();
    final DateTime? hiddenAt = _hiddenAt;
    _hiddenAt = null;
    final DeviceConfig config = ref.read(configProvider);
    if (hiddenAt == null || !config.isTV || !config.flag('isTVAwake')) return;
    if (DateTime.now().difference(hiddenAt) > _reloadAfterAway) {
      ref.read(appReloadProvider.notifier).reload();
    }
  }

  void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent && !ref.read(isTvProvider)) tvFocusVisible.value = false;
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (_navigationKeys.contains(event.logicalKey)) tvFocusVisible.value = true;
    if (event.logicalKey == LogicalKeyboardKey.contextMenu ||
        event.logicalKey == LogicalKeyboardKey.info) {
      setState(() => _perfOverlay = !_perfOverlay);
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(configProvider.select((c) => (c['themeScheme'], c['accentColor'], c.isTV)),
        (_, _) => applyPalette(_palette));
    ref.listen(isTvProvider, (_, isTV) => _applyMode(isTV));
    final bool isTV = ref.watch(isTvProvider);
    final bool isConfigured = ref.watch(configProvider.select((c) => c.isConfigured));
    final ValueKey<int> reloads = ValueKey(ref.watch(appReloadProvider));
    return MaterialApp(
      title: 'Lumen',
      debugShowCheckedModeBanner: false,
      showPerformanceOverlay: _perfOverlay,
      theme: buildAppTheme(),
      navigatorKey: Messages.navigatorKey,
      shortcuts: _tvShortcuts,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: systemBarsStyle(),
        child: TvScale(
          // A TV box with plain Android is taken for a phone until the mode is picked.
          enabled: isTV || !isConfigured,
          child: PhoneTextScale(
            enabled: !isTV && isConfigured,
            child: FocusTraversalGroup(policy: tvTraversalPolicy, child: child!),
          ),
        ),
      ),
      home: !isConfigured
          ? const WelcomeScreen()
          : isTV
              ? TvShell(key: reloads)
              : PhoneShell(key: reloads),
    );
  }
}

final Set<LogicalKeyboardKey> _navigationKeys = {
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowRight,
  LogicalKeyboardKey.select,
  LogicalKeyboardKey.tab,
};

final Set<LogicalKeyboardKey> _activationKeys = {
  LogicalKeyboardKey.select, // D-pad center on Android TV remotes
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.gameButtonA,
  LogicalKeyboardKey.space,
};

/// Flutter's default shortcuts already map the D-pad arrows to focus traversal and the
/// center button (`select`) to activation. The only change: activation ignores key repeat,
/// so holding OK does not open the same film several times.
final Map<ShortcutActivator, Intent> _tvShortcuts = {
  for (final MapEntry<ShortcutActivator, Intent> entry
      in WidgetsApp.defaultShortcuts.entries)
    if (!(entry.key is SingleActivator &&
        _activationKeys.contains((entry.key as SingleActivator).trigger)))
      entry.key: entry.value,
  for (final LogicalKeyboardKey key in _activationKeys)
    SingleActivator(key, includeRepeats: false): const ActivateIntent(),
};
