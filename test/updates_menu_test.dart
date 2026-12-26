import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/api/models.dart';
import 'package:lumen/api/providers.dart';
import 'package:lumen/api/rezka/rezka_api.dart';
import 'package:lumen/core/config.dart';
import 'package:lumen/core/local_library.dart';
import 'package:lumen/core/notifications.dart';
import 'package:lumen/core/providers.dart';
import 'package:lumen/core/session.dart';
import 'package:lumen/net/http.dart';
import 'package:lumen/screens/notifications_screen.dart';
import 'package:lumen/tv/tv_focus_region.dart';
import 'package:lumen/widgets/film_card_tile.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

String _link(int film) => 'https://site.example/series/$film-film.html';

NotificationItem _update(int film, int episode) =>
    NotificationItem(name: 'Film $film', link: _link(film), info: '(1 сезон) - $episode серия (Voice 56)');

FilmCard _card(String link) {
  final String id = filmKeyOf(link);
  return FilmCard(
    id: id,
    link: link,
    type: FilmType.series,
    poster: '/x.jpg',
    title: 'Film $id',
    subtitle: '2026',
  );
}

class _Api implements RezkaApi {
  bool signedIn = true;
  bool fails = false;
  List<NotificationGroup> listed = [
    NotificationGroup(date: 'today', items: [_update(1, 5), _update(2, 1), _update(3, 1)]),
    NotificationGroup(date: 'yesterday', items: [_update(1, 4), _update(4, 1)]),
  ];

  /// The account's history: a link with the voice in it, and an id that is not the film's.
  final Map<int, bool> history = {1: false, 2: true, 3: false};
  final List<String> calls = [];

  @override
  bool get isSignedIn => signedIn;

  @override
  Future<UserData> getUserData() async => UserData(notifications: listed, updates: listed);

  @override
  Future<List<NotificationGroup>> getFilmsFromNotifications(List<NotificationGroup> groups) async =>
      [
        for (final g in groups)
          NotificationGroup(date: g.date, items: [
            for (final i in g.items)
              NotificationItem(name: i.name, link: i.link, info: i.info, film: _card(i.link)),
          ]),
      ];

  @override
  Future<RecentItem?> findRecent(String link) async {
    if (fails) throw HttpException('no');
    final int film = int.parse(filmKeyOf(link));
    final bool? watched = history[film];
    return watched == null
        ? null
        : RecentItem(id: 'save$film', link: link, image: '', date: '', name: '', isWatched: watched);
  }

  @override
  Future<ApiResult> hideRecent(String filmId) async {
    calls.add('hide $filmId');
    return const ApiResult(success: true, message: '');
  }

  @override
  Future<void> removeRecent(String filmId) async => calls.add('remove $filmId');

  @override
  bool updateProfilePremium(int? days) => false;

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Api api;
  late MemoryStorage storage;
  late ProviderContainer container;

  void open({required bool isTV, bool local = false}) {
    storage = MemoryStorage();
    storage.config.save(DeviceConfig.storageKey,
        {'isConfigured': true, 'isTV': isTV, 'isLocalLibrary': local, 'numberOfColumnsTV': 3});
    container = ProviderContainer(overrides: [
      storageProvider.overrideWithValue(storage),
      deviceProvider.overrideWithValue(testDevice),
      apiProvider.overrideWithValue(api),
    ]);
  }

  setUp(() => api = _Api());

  Future<void> show(WidgetTester tester) async {
    addTearDown(() => container.dispose());
    // All of the films at once.
    tester.view.physicalSize = const Size(2400, 3600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: TvFocusRegion(child: Material(child: NotificationsScreen())),
      ),
    ));
    await tester.pumpAndSettle(const Duration(seconds: 4));
  }

  Future<void> choose(WidgetTester tester, String option) async {
    await tester.tap(find.text(option));
    await tester.pumpAndSettle();
  }

  test('links of the same film', () {
    expect(filmKeyOf('https://a.example/series/comedy/1877-name-2007-latest.html'), '1877');
    expect(filmKeyOf('/series/comedy/1877-name-2007-latest/238-dub/3-season/2-episode.html#t:5'), '1877');
    expect(filmKeyOf('/series/1.html'), '/series/1.html');
  });

  test('an update is hidden in every voice, the next episode is not', () {
    NotificationItem item(String info) =>
        NotificationItem(name: '', link: _link(1), info: info);
    final Set<String> hidden = {updateKeyOf(item('(1 сезон) - 2 серия (Dub)'))};
    final List<NotificationGroup> left = withoutHiddenUpdates([
      NotificationGroup(date: 'today', items: [
        item('(1 сезон) - 3 серия (Dub)'),
        item('(1 сезон) - 2 серия (Sub)'),
        item('(2 сезон) - 2 серия (Dub)'),
      ]),
      NotificationGroup(date: 'yesterday', items: [item('(1 сезон) - 2 серия (Dub)')]),
    ], hidden);
    expect(left.single.items.map((i) => i.info),
        ['(1 сезон) - 3 серия (Dub)', '(2 сезон) - 2 серия (Dub)']);
  });

  testWidgets('hiding takes the film off for good, but not its next episode', (tester) async {
    open(isTV: false);
    await show(tester);
    expect(find.text('Film 1'), findsNWidgets(2));
    await tester.longPress(find.text('Film 1').first);
    await tester.pumpAndSettle();
    await choose(tester, 'Hide from updates');
    expect(find.text('Film 1'), findsNothing);
    expect(api.calls, isEmpty);

    Future<List<String>> loadAnew() async {
      storage.misc.remove(kUserDataCacheKey);
      final groups = await container.read(notificationsProvider.notifier).load();
      return [for (final g in groups) for (final i in g.items) '${i.name} ${i.info}'];
    }

    expect((await loadAnew()).where((i) => i.startsWith('Film 1')), isEmpty);
    api.listed = [
      NotificationGroup(date: 'today', items: [_update(1, 6)]),
    ];
    expect(await loadAnew(), ['Film 1 (1 сезон) - 6 серия (Voice 56)']);
    expect(storage.misc.load(kHiddenUpdatesKey), isNull, reason: 'the site lists it no more');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the account: marked and removed by the id in its history', (tester) async {
    open(isTV: false);
    await show(tester);
    Future<void> act(String film, String option, String confirm) async {
      await tester.longPress(find.text(film).first);
      await tester.pumpAndSettle();
      await choose(tester, option);
      await choose(tester, confirm);
    }

    await act('Film 1', 'Mark as watched', 'Cancel');
    expect(find.text('Film 1'), findsNWidgets(2));
    await act('Film 1', 'Mark as watched', 'Accept');
    expect(find.text('Film 1'), findsNothing);
    // Marked already: the site would switch it back.
    await act('Film 2', 'Mark as watched', 'Accept');
    expect(find.text('Film 2'), findsNothing);
    expect(api.calls, ['hide save1']);

    await act('Film 4', 'Delete save', 'Remove');
    expect(find.text('Film 4'), findsOneWidget, reason: 'not in the history');
    api.fails = true;
    await act('Film 3', 'Delete save', 'Remove');
    expect(find.text('Film 3'), findsOneWidget, reason: 'it did not work');
    api.fails = false;
    await act('Film 3', 'Delete save', 'Remove');
    expect(find.text('Film 3'), findsNothing);
    expect(api.calls, ['hide save1', 'remove save3']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the local mode: the history on this device', (tester) async {
    api.signedIn = false;
    open(isTV: false, local: true);
    for (final int film in [1, 2]) {
      container.read(localHistoryProvider.notifier).record(
          testFilm('$film'), testVoice('56', '1', '1'));
    }
    await show(tester);
    await tester.longPress(find.text('Film 1').first);
    await tester.pumpAndSettle();
    await choose(tester, 'Mark as watched');
    await choose(tester, 'Accept');
    await tester.longPress(find.text('Film 2').first);
    await tester.pumpAndSettle();
    await choose(tester, 'Delete save');
    await choose(tester, 'Remove');
    final history = container.read(localHistoryProvider);
    expect([for (final i in history) (i.id, i.isWatched)], [('1', true)]);
    expect(find.text('No notifications'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('with a remote: held OK, and the focus stays among the films', (tester) async {
    open(isTV: true);
    await show(tester);
    String? focused() {
      final BuildContext? context = FocusManager.instance.primaryFocus?.context;
      return context?.findAncestorWidgetOfExactType<FilmCardTile>()?.card.title;
    }

    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    Future<void> hide() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 700));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Hide from updates'), findsOneWidget);
      await press(LogicalKeyboardKey.arrowDown);
      await press(LogicalKeyboardKey.enter);
    }

    expect(focused(), 'Film 1');
    await press(LogicalKeyboardKey.arrowRight);
    await hide();
    expect(focused(), 'Film 3', reason: 'the one that took its place');
    await hide();
    expect(focused(), 'Film 1', reason: 'the nearest one');
    await hide();
    expect(focused(), 'Film 4');
    await hide();
    expect(find.text('No notifications'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
