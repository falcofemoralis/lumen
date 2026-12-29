import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config.dart';
import '../core/providers.dart';
import '../net/cloudflare.dart';
import '../net/cookies.dart';
import '../net/http.dart';
import 'rezka/rezka_api.dart';

/// The signed-in account's cookies (and every bot check clearance).
final Provider<CookieJar> mainJarProvider =
    Provider<CookieJar>((ref) => CookieJar(ref.watch(storageProvider).cookies));

/// The second account's session cookies.
final Provider<CookieJar> secondaryJarProvider =
    Provider<CookieJar>((ref) => CookieJar(ref.watch(storageProvider).secondaryCookies));

final Provider<Cloudflare> cloudflareProvider = Provider<Cloudflare>(
  (ref) => Cloudflare(jar: ref.watch(mainJarProvider), misc: ref.watch(storageProvider).misc),
);

final Provider<LumenHttp> httpProvider = Provider<LumenHttp>(
  (ref) => LumenHttp(mainJar: ref.watch(mainJarProvider), cloudflare: ref.watch(cloudflareProvider)),
);

final Provider<RezkaApi> apiProvider = Provider<RezkaApi>((ref) {
  final storage = ref.watch(storageProvider);
  return RezkaApi(
    http: ref.watch(httpProvider),
    secondaryJar: ref.watch(secondaryJarProvider),
    configBox: storage.config,
    misc: storage.misc,
    device: ref.watch(deviceProvider),
    videosWithoutAccount: () => ref.read(configProvider).flag('videosWithoutAccount'),
  );
});
