import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/api/models.dart';
import 'package:lumen/api/providers.dart';
import 'package:lumen/api/rezka/rezka_api.dart';
import 'package:lumen/core/config.dart';
import 'package:lumen/core/local_library.dart';
import 'package:lumen/core/providers.dart';
import 'package:lumen/screens/recent_screen.dart';
import 'package:lumen/tv/tv_back_to_top.dart';
import 'package:lumen/tv/tv_focus_region.dart';
import 'package:lumen/tv/tv_focusable.dart';
import 'package:lumen/widgets/film_card_tile.dart';
import 'package:lumen/widgets/film_pager.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

class _Api implements RezkaApi {
  @override
  bool get isSignedIn => false;

  @override
  void unloadRecent() {}

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

FilmCard _card(int i) => FilmCard(
      id: '$i',
      link: '/films/$i.html',
      type: FilmType.film,
      poster: '/x.jpg',
      title: 'Film $i',
      subtitle: '2026',
    );

/// The delete key of a remote in the lists of a TV.
void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(overrides: [
      storageProvider.overrideWithValue(MemoryStorage()),
      deviceProvider.overrideWithValue(testDevice),
      apiProvider.overrideWithValue(_Api()),
    ]);
    container.read(configProvider.notifier)
      ..set('isTV', true)
      ..set('isLocalLibrary', true);
  });
  tearDown(() => container.dispose());

  Future<void> show(WidgetTester tester, Widget child) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(888, 540);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: Material(child: TvFocusRegion(child: child))),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key, [int times = 1]) async {
    for (int i = 0; i < times; i++) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
  }

  bool focused(Finder within) => find
      .ancestor(
        of: find.byElementPredicate((e) => e == FocusManager.instance.primaryFocus?.context),
        matching: within,
      )
      .evaluate()
      .isNotEmpty;

  double offset(WidgetTester tester) =>
      tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;

  Finder card(int id) => find.byWidgetPredicate((w) => w is FilmCardTile && w.card.id == '$id');

  testWidgets('a grid goes back to its first film, not to the tabs', (tester) async {
    await show(
      tester,
      FilmPager(
        menu: const [MenuItem(id: 'a', title: 'A', path: '/'), MenuItem(id: 'b', title: 'B', path: '/b')],
        fetch: (menu, page, sort) async =>
            FilmList(films: [for (int i = 0; i < 36; i++) _card(page * 100 + i)], totalPages: 5),
      ),
    );
    expect(focused(card(100)), isTrue);
    await press(tester, LogicalKeyboardKey.arrowDown, 9);
    await press(tester, LogicalKeyboardKey.arrowRight, 2);
    expect(offset(tester), greaterThan(1000));
    expect(card(100), findsNothing);

    await press(tester, LogicalKeyboardKey.backspace);
    expect(focused(card(100)), isTrue);
    final double top = offset(tester);
    expect(top, lessThan(100));

    // Nothing to do there: it stays. And the tabs are above it as ever.
    await press(tester, LogicalKeyboardKey.backspace);
    expect(focused(card(100)), isTrue);
    expect(offset(tester), top);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focused(card(100)), isFalse);
  });

  testWidgets('the history goes back to its first film from a button of a row', (tester) async {
    final LocalHistoryNotifier history = container.read(localHistoryProvider.notifier);
    for (int i = 20; i >= 1; i--) {
      history.record(testFilm('$i', poster: '/x.jpg'), testVoice('56', '1', '1'));
    }
    await show(tester, const RecentScreen());
    await press(tester, LogicalKeyboardKey.arrowDown, 12);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(offset(tester), greaterThan(500));

    await press(tester, LogicalKeyboardKey.backspace);
    final Finder first = find.byKey(const ValueKey('1'));
    expect(focused(first), isTrue);
    expect(focused(find.descendant(of: first, matching: find.byType(TvFocusable)).first), isTrue);
    expect(offset(tester), lessThan(50));
    expect(container.read(localHistoryProvider), hasLength(20));
  });

  testWidgets('in a text field it deletes', (tester) async {
    final TextEditingController text = TextEditingController(text: 'abc');
    addTearDown(text.dispose);
    await show(
      tester,
      TvBackToTop(
        child: ListView(children: [
          TvFocusable(onSelect: () {}, builder: (_, _) => const SizedBox(height: 40)),
          TextField(controller: text, autofocus: true),
        ]),
      ),
    );
    await press(tester, LogicalKeyboardKey.backspace);
    expect(text.text, 'ab');
    expect(focused(find.byType(TextField)), isTrue);
  });
}
