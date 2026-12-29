import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../api/providers.dart';
import '../core/config.dart';
import '../core/device.dart';
import '../core/i18n.dart';
import '../core/messages.dart';
import '../core/providers.dart';
import '../core/storage.dart';
import '../net/site_images.dart';
import 'deep_links.dart';
import 'tv_channels.dart';

const MethodChannel _channel = MethodChannel('lumen/background');

/// More than a search box shows; the app's own search has the rest.
const int _maxSearchResults = 20;

/// The app without its screens, started by BackgroundDart.kt while the app is closed.
Future<void> runBackground() async {
  WidgetsFlutterBinding.ensureInitialized();
  Messages.silent = true;
  final (AppStorage storage, DeviceInfo device) = await (AppStorage.init(), DeviceInfo.load()).wait;
  await I18n.init(storage);
  serveBackgroundTasks(
    ProviderContainer(
      overrides: [
        storageProvider.overrideWithValue(storage),
        deviceProvider.overrideWithValue(device),
      ],
    ),
  );
}

/// Takes the tasks Android has for the app (BackgroundDart.kt): from its own `main` as well,
/// since an open app does them itself.
void serveBackgroundTasks(ProviderContainer container) {
  _channel.setMethodCallHandler((call) async {
    final bool wasSilent = Messages.silent;
    // Nobody is looking at the app: a toast about its trouble would come out of nowhere.
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) Messages.silent = true;
    try {
      return switch (call.method) {
        'syncChannels' => await _syncChannels(container),
        'search' => await _search(container, call.arguments as String),
        _ => throw MissingPluginException(),
      };
    } finally {
      Messages.silent = wasSilent;
    }
  });
  _channel.invokeMethod<void>('ready');
}

Future<void> _syncChannels(ProviderContainer container) async {
  final TvChannels channels = container.read(tvChannelsProvider);
  // The job runs as often as they are refreshed, so it does not ask whether it is time.
  if (channels.isEnabled) await channels.sync();
}

/// Null when the app has no say in the TV's search: switched off, or not set up yet.
Future<List<Map<String, Object?>>?> _search(ProviderContainer container, String query) async {
  final DeviceConfig config = container.read(configProvider);
  if (!config.isTV || !config.isConfigured || !config.flag('tvSearchEnabled')) return null;
  final FilmList found = await container.read(apiProvider).search(query, 1);
  return searchRowsOf(found.films, container.read(siteImagesProvider));
}

final RegExp _year = RegExp(r'\b(?:19|20)\d{2}\b');

@visibleForTesting
List<Map<String, Object?>> searchRowsOf(List<FilmCard> films, SiteImages images) => [
      for (final FilmCard film in films.where((f) => f.link.isNotEmpty).take(_maxSearchResults))
        {
          'title': film.title,
          'subtitle': film.subtitle.isEmpty ? null : film.subtitle,
          'poster': film.poster.isEmpty ? null : images.resolve(film.poster),
          'link': filmDeepLink(film.link),
          'year': int.tryParse(_year.firstMatch(film.subtitle)?.group(0) ?? ''),
        },
    ];
