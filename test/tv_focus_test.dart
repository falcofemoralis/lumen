import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:lumen/api/models.dart';
import 'package:lumen/api/providers.dart';
import 'package:lumen/api/rezka/rezka_api.dart';
import 'package:lumen/core/config.dart';
import 'package:lumen/core/local_library.dart';
import 'package:lumen/core/providers.dart';
import 'package:lumen/screens/actor_screen.dart';
import 'package:lumen/screens/recent_screen.dart';
import 'package:lumen/tv/tv_focus_region.dart';
import 'package:lumen/tv/tv_focusable.dart';
import 'package:lumen/widgets/tv_button.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

class _Api implements RezkaApi {
  /// Made in the test, whose clock it has to follow.
  late Completer<Actor> actor;

  @override
  Future<Actor> getActorDetails(String link) => actor.future;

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

void main() {
  late _Api api;
  late ProviderContainer container;

  setUp(() {
    api = _Api();
    container = ProviderContainer(overrides: [
      storageProvider.overrideWithValue(MemoryStorage()),
      deviceProvider.overrideWithValue(testDevice),
      apiProvider.overrideWithValue(api),
    ]);
    container.read(configProvider.notifier)
      ..set('isTV', true)
      ..set('isLocalLibrary', true);
  });
  tearDown(() => container.dispose());

  /// As large as a TV is laid out.
  Future<void> show(WidgetTester tester, Widget child) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(888, 540);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: Material(child: child)),
    ));
  }

  bool focused(WidgetTester tester, Finder within) => find
      .ancestor(of: find.byElementPredicate((e) => e == FocusManager.instance.primaryFocus?.context), matching: within)
      .evaluate()
      .isNotEmpty;

  group('the history', () {
    Finder trash(int film) => find.descendant(
          of: find.byKey(ValueKey('$film')),
          matching: find.widgetWithIcon(TvFocusable, LucideIcons.trash2),
        );

    testWidgets('after removing a film, Remove of the one below is next', (tester) async {
      final LocalHistoryNotifier history = container.read(localHistoryProvider.notifier);
      for (int i = 3; i >= 1; i--) {
        history.record(testFilm('$i', poster: '/x.jpg'), testVoice('56', '1', '1'));
      }
      await show(tester, const TvFocusRegion(child: RecentScreen()));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(focused(tester, trash(1)), isTrue);

      Future<void> remove() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(focused(tester, trash(2)), isTrue);
      await remove();
      expect(focused(tester, trash(3)), isTrue);
      // The last one: the one above.
      await remove();
      expect(focused(tester, trash(1)), isTrue);
      await remove();
      expect(container.read(localHistoryProvider), isEmpty);
    });
  });

  testWidgets('an actor opens with the first film focused and the page still', (tester) async {
    api.actor = Completer();
    await show(tester, const ActorScreen(link: '/person/1.html'));
    api.actor.complete(Actor(
      name: 'Name',
      originalName: 'Original',
      photo: '/x.jpg',
      roles: [ActorRole(role: 'Actor', films: [for (int i = 0; i < 40; i++) _card(i)])],
    ));
    for (int i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final Finder view = find.byType(CustomScrollView);
      if (view.evaluate().isEmpty) continue;
      expect(tester.widget<CustomScrollView>(view).controller!.offset, 0, reason: 'frame $i');
    }
    expect(
      find.descendant(
        of: find.byElementPredicate((e) => e == FocusManager.instance.primaryFocus?.context),
        matching: find.text('Film 0'),
      ),
      findsOneWidget,
    );
  });

  group('content that arrives while the drawer is open', () {
    final GlobalKey<TvFocusRegionState> content = GlobalKey();
    late ValueNotifier<bool> loaded;

    Future<void> open(WidgetTester tester) async {
      loaded = ValueNotifier(false);
      await show(
        tester,
        Row(children: [
          TvFocusRegion(
            keepsFocus: true,
            onEdge: (d) => d == TraversalDirection.right && content.currentState!.requestEntry(),
            child: TvButton(label: 'You', autofocus: true, onPressed: () {}),
          ),
          TvFocusRegion(
            key: content,
            child: TvFocusRegion(
              child: ValueListenableBuilder(
                valueListenable: loaded,
                builder: (context, loaded, _) => !loaded
                    ? const SizedBox()
                    : Column(children: [
                        TvButton(label: 'Subscription', onPressed: () {}),
                        TvButton(label: 'Downloads', autofocus: true, onPressed: () {}),
                      ]),
              ),
            ),
          ),
        ]),
      );
      await tester.pumpAndSettle();
      expect(focused(tester, find.widgetWithText(TvButton, 'You')), isTrue);
    }

    testWidgets('leaves the focus there, and is entered where it wanted it', (tester) async {
      await open(tester);
      loaded.value = true;
      await tester.pumpAndSettle();
      expect(focused(tester, find.widgetWithText(TvButton, 'You')), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(focused(tester, find.widgetWithText(TvButton, 'Downloads')), isTrue);
    });

    testWidgets('a dialog over the drawer still takes it', (tester) async {
      await open(tester);
      unawaited(showDialog<void>(
        context: content.currentContext!,
        builder: (context) => TvFocusRegion(
          child: TvButton(label: 'OK', autofocus: true, onPressed: () => Navigator.pop(context)),
        ),
      ));
      await tester.pumpAndSettle();
      expect(focused(tester, find.widgetWithText(TvButton, 'OK')), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(focused(tester, find.widgetWithText(TvButton, 'You')), isTrue);
    });
  });
}
