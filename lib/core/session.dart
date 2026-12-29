import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../api/providers.dart';
import 'config.dart';
import 'messages.dart';
import 'providers.dart';

/// Misc storage keys of the RN ServiceContext.
const String kCredentialsKey = 'CREDENTIALS_STORAGE';
const String kSecondaryCredentialsKey = 'SECONDARY_CREDENTIALS_STORAGE';
const String kNotificationsKey = 'NOTIFICATIONS_STORAGE';
const String kHiddenUpdatesKey = 'hiddenUpdates';
const String kUserDataCacheKey = 'USER_DATA_STORAGE_CACHE';

/// What the account watched and neither the site (WatchLog) nor its other devices
/// (TimeShare) have been told yet.
const String kPendingWatchesKey = 'pendingWatches';
const String kPendingPositionsKey = 'pendingPositions';

/// Whether the main account is signed in (RN ServiceContext.isSignedIn). The session
/// itself lives in the cookie jar; this only tells widgets when it changes.
class SessionNotifier extends Notifier<bool> {
  @override
  bool build() => ref.read(apiProvider).isSignedIn;

  Future<void> login(String name, String password) async {
    await ref.read(apiProvider).login(name.trim(), password.trim());
    // Kept to sign in again when the provider changes, like the RN app.
    final misc = ref.read(storageProvider).misc;
    // Not what another account watched.
    if (misc.loadMap(kCredentialsKey)?['name'] case final Object last when last != name) {
      _forgetPending();
    }
    misc.save(kCredentialsKey, {'name': name, 'password': password});
    // Fetched signed out (the local mode) or as another account: without this one's updates.
    misc.remove(kUserDataCacheKey);
    state = ref.read(apiProvider).isSignedIn;
    // Also when already signed in (a re-login on another provider): the profile is
    // fetched again. Not an invalidate: the profile depends on this provider.
    ref.read(_profileRevisionProvider.notifier).bump();
    // Pages kept alive in the shell do not see a logout + login made while they were
    // hidden (Riverpod pauses them, and the session reads `true` again), so the
    // account's lists are marked changed for when they are shown next.
    ref.read(recentRevisionProvider.notifier).bump();
    ref.read(bookmarksRevisionProvider.notifier).bump();
  }

  /// The profile is only fetched at login, but the premium in it runs out and is renewed
  /// (RN updateProfile).
  void updatePremium(int? days) {
    if (state && ref.read(apiProvider).updateProfilePremium(days)) {
      ref.read(_profileRevisionProvider.notifier).bump();
    }
  }

  /// Signs in again with the stored credentials, after the provider changed (cookies
  /// are kept per host). Throws when the new provider refuses them.
  Future<void> reLogin() async {
    final Map<String, Object?>? credentials = ref.read(storageProvider).misc.loadMap(kCredentialsKey);
    await ref.read(apiProvider).logout();
    final Object? name = credentials?['name'];
    final Object? password = credentials?['password'];
    if (name is String && name.isNotEmpty && password is String && password.isNotEmpty) {
      await login(name, password);
    } else {
      state = false;
    }
  }

  Future<void> logout() async {
    await ref.read(apiProvider).logout();
    final misc = ref.read(storageProvider).misc;
    misc.remove(kCredentialsKey);
    misc.remove(kNotificationsKey);
    misc.remove(kHiddenUpdatesKey);
    misc.remove(kUserDataCacheKey);
    _forgetPending();
    state = false;
  }

  void _forgetPending() => ref.read(storageProvider).misc
    ..remove(kPendingWatchesKey)
    ..remove(kPendingPositionsKey);
}

final NotifierProvider<SessionNotifier, bool> sessionProvider =
    NotifierProvider<SessionNotifier, bool>(SessionNotifier.new);

/// The second account videos are requested as (RN ServiceContext.secondaryAccount): its
/// name when signed in ('' if the name was not kept), null when not.
class SecondaryAccountNotifier extends Notifier<String?> {
  @override
  String? build() {
    if (!ref.read(apiProvider).isSecondarySignedIn) return null;
    final Object? name = ref.read(storageProvider).misc.loadMap(kSecondaryCredentialsKey)?['name'];
    return name is String ? name : '';
  }

  Future<void> login(String name, String password) async {
    await ref.read(apiProvider).loginSecondary(name, password);
    ref.read(storageProvider).misc.save(kSecondaryCredentialsKey, {'name': name, 'password': password});
    state = name;
  }

  void logout() {
    ref.read(apiProvider).logoutSecondary();
    ref.read(storageProvider).misc.remove(kSecondaryCredentialsKey);
    state = null;
  }

  /// Signs in again after the provider changed. A refusal only leaves the videos to the
  /// main account, so it is reported and the credentials are kept for the next time.
  Future<void> reLogin() async {
    final Map<String, Object?>? credentials =
        ref.read(storageProvider).misc.loadMap(kSecondaryCredentialsKey);
    final Object? name = credentials?['name'];
    final Object? password = credentials?['password'];
    if (name is! String || name.isEmpty || password is! String || password.isEmpty) return;
    ref.read(apiProvider).logoutSecondary();
    try {
      await ref.read(apiProvider).loginSecondary(name, password);
      state = name;
    } catch (error) {
      state = null;
      Messages.error(error);
    }
  }
}

final NotifierProvider<SecondaryAccountNotifier, String?> secondaryAccountProvider =
    NotifierProvider<SecondaryAccountNotifier, String?>(SecondaryAccountNotifier.new);

/// A counter bumped when some data changed elsewhere, so screens kept alive in the
/// shell (Recent, Bookmarks) know to load it again.
class Revision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

/// The site's watch history changed (something was played).
final NotifierProvider<Revision, int> recentRevisionProvider =
    NotifierProvider<Revision, int>(Revision.new);

/// A film was added to or removed from a bookmark category.
final NotifierProvider<Revision, int> bookmarksRevisionProvider =
    NotifierProvider<Revision, int>(Revision.new);

/// The signed-in account's profile (name, avatar, premium); null when signed out.
final NotifierProvider<Revision, int> _profileRevisionProvider =
    NotifierProvider<Revision, int>(Revision.new);

final FutureProvider<Profile?> profileProvider = FutureProvider<Profile?>((ref) async {
  ref.watch(_profileRevisionProvider);
  if (!ref.watch(sessionProvider)) return null;
  return ref.read(apiProvider).getProfile();
});

/// The second account's days of premium; null without one or without an account.
final FutureProvider<int?> secondaryPremiumProvider = FutureProvider<int?>((ref) async {
  if (ref.watch(secondaryAccountProvider) == null) return null;
  return ref.read(apiProvider).getSecondaryPremiumDays();
});

/// Whether the voices that need premium are marked: only for those who have it on neither
/// account. While that is not known (loading, offline) they are not: better a missing mark
/// than one shown to somebody with premium. Without an account there is no premium at all.
final Provider<bool> markPremiumVoicesProvider = Provider<bool>((ref) {
  if (ref.watch(configProvider.select((c) => c.flag('videosWithoutAccount')))) return true;
  bool lacksPremium(AsyncValue<int?> days) => days.hasValue && (days.value ?? 0) <= 0;
  final AsyncValue<int?> main = ref.watch(profileProvider).whenData((p) => p?.premiumDays);
  return lacksPremium(main) && lacksPremium(ref.watch(secondaryPremiumProvider));
});
