import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/api/models.dart';
import 'package:lumen/api/rezka/parsers.dart';
import 'package:lumen/core/config.dart';
import 'package:lumen/core/providers.dart';
import 'package:lumen/core/session.dart';

import 'fakes.dart';

/// Whether premium voices are marked, given what is known of both accounts.
Future<bool> marked({
  required FutureOr<Profile?> Function() main,
  required FutureOr<int?> Function() second,
  bool guest = false,
}) async {
  final ProviderContainer container = ProviderContainer.test(
    retry: (_, _) => null,
    overrides: [
      storageProvider.overrideWithValue(MemoryStorage()),
      deviceProvider.overrideWithValue(testDevice),
      profileProvider.overrideWith((ref) => main()),
      secondaryPremiumProvider.overrideWith((ref) => second()),
    ],
  );
  if (guest) container.read(configProvider.notifier).set('videosWithoutAccount', true);
  container.listen(markPremiumVoicesProvider, (_, _) {});
  await Future<void>.delayed(const Duration(milliseconds: 10));
  return container.read(markPremiumVoicesProvider);
}

Profile account(int? days) =>
    Profile(id: '1', name: 'n', email: '', avatar: '', premiumDays: days);

void main() {
  test('premium voices are told apart, under the identifiers used so far', () {
    final Film film = parseFilmPage(
      '''<html><body><div class="b-post__title"><h1>Film</h1></div>
<a class="b-translator__item active" title="Dub" data-translator_id="56"></a>
<a class="b-translator__item b-prem_translator" title="4K" data-translator_id="7"
  data-director="1"></a></body></html>''',
      link: '/films/1.html',
      provider: 'https://site.example',
      includeBookmarks: false,
    );
    expect([for (final v in film.voices) v.isPremium], [false, true]);
    expect([for (final v in film.voices) v.identifier], ['56-0-0-false-0', '7-1-0-false-0']);
  });

  test('the premium left is read off any page', () {
    expect(parsePremiumDays('<div class="b-tophead-premuser">Осталось 220 дней</div>'), 220);
    expect(parsePremiumDays('<div></div>'), isNull);
  });

  test('marked without premium on either account', () async {
    expect(await marked(main: () => null, second: () => null), isTrue);
    expect(await marked(main: () => account(null), second: () => null), isTrue);
    expect(await marked(main: () => account(0), second: () => 0), isTrue);
  });

  test('not marked with premium on one of them', () async {
    expect(await marked(main: () => account(220), second: () => null), isFalse);
    expect(await marked(main: () => account(null), second: () => 220), isFalse);
    expect(await marked(main: () => null, second: () => 220), isFalse);
  });

  test('marked whatever the accounts have when videos are requested without one', () async {
    expect(await marked(main: () => account(220), second: () => 220, guest: true), isTrue);
  });

  test('not marked while it is not known', () async {
    final Completer<int?> loading = Completer();
    expect(await marked(main: () => null, second: () => loading.future), isFalse);
    expect(await marked(main: () => throw Exception('offline'), second: () => null), isFalse);
  });
}
