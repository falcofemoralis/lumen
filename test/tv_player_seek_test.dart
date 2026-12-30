import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:lumen/api/models.dart';
import 'package:lumen/api/providers.dart';
import 'package:lumen/api/rezka/rezka_api.dart';
import 'package:lumen/core/providers.dart';
import 'package:lumen/core/config.dart';
import 'package:lumen/screens/player_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

class _Api implements RezkaApi {
  @override
  Map<String, String> get videoHeaders => const {};

  @override
  bool get isSignedIn => false;

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A mouse and the media keys of a remote in the player of a TV, on a screen of 960x540. The bar is 48 from both sides.
void main() {
  const String events = 'lumen/player/events';
  const double left = 48;
  const double width = 960 - 2 * left;
  const int duration = 1000000;

  late List<(String, Object?)> calls;

  /// What the player was created with.
  late Map<Object?, Object?> options;
  late MockStreamHandlerEventSink sink;

  Iterable<Object?> seeks() => calls.where((c) => c.$1 == 'seekTo').map((c) => c.$2);

  Finder button(IconData icon) => find.byIcon(icon);

  /// Whether the controls are on screen, all of them.
  bool shown(WidgetTester tester) => tester
      .widgetList<AnimatedOpacity>(
        find.ancestor(of: find.byType(Row).last, matching: find.byType(AnimatedOpacity)),
      )
      .every((w) => w.opacity == 1);

  Future<void> start(
    WidgetTester tester, {
    bool switches = false,
    FilmVoice? voice,
    bool isTV = true,
  }) async {
    final MemoryStorage storage = MemoryStorage();
    if (switches) storage.config.save(DeviceConfig.storageKey, {'playerTrackKeysEpisodesTV': true});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(960, 540);
    addTearDown(tester.view.reset);
    calls = [];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('lumen/player'), (call) async {
      calls.add((call.method, (call.arguments as Map?)?.values.first));
      if (call.method == 'create') options = call.arguments as Map<Object?, Object?>;
      return null;
    });
    messenger.setMockStreamHandler(
      const EventChannel(events),
      MockStreamHandler.inline(onListen: (_, s) {
        sink = s;
      }),
    );

    await tester.pumpWidget(ProviderScope(
      overrides: [
        storageProvider.overrideWithValue(storage),
        deviceProvider.overrideWithValue(testDevice),
        isTvProvider.overrideWithValue(isTV),
        apiProvider.overrideWithValue(_Api()),
      ],
      child: MaterialApp(
        home: PlayerScreen(
          film: testFilm('1'),
          video: const FilmVideo(streams: [FilmStream(url: '/film.mp4', quality: '720p')]),
          voice: voice ?? testVoice('56', '1', '2'),
          isOffline: true,
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    sink
      ..success({'type': 'state', 'state': 'ready', 'isPlaying': true, 'playWhenReady': true})
      ..success({'type': 'progress', 'position': 60000, 'buffered': 90000, 'duration': duration});
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<Offset> pump(WidgetTester tester, {bool switches = false, FilmVoice? voice}) async {
    await start(tester, switches: switches, voice: voice);
    calls.clear();

    // The bar is right above the lower row of buttons.
    final Rect buttons = tester.getRect(button(LucideIcons.settings2));
    return Offset(left, buttons.top - 28);
  }

  Future<void> settle(WidgetTester tester) => tester.pump(const Duration(milliseconds: 600));

  Future<void> open(WidgetTester tester) async {
    await tester.tapAt(const Offset(480, 60), kind: PointerDeviceKind.mouse);
    await settle(tester);
    expect(shown(tester), isTrue);
  }

  testWidgets('a click on the bar goes there', (tester) async {
    final Offset bar = await pump(tester);
    await open(tester);
    await tester.tapAt(bar + const Offset(width * 0.5, 0), kind: PointerDeviceKind.mouse);
    await settle(tester);
    expect(seeks(), [duration ~/ 2]);
    expect(shown(tester), isTrue);
  });

  testWidgets('a drag shows the time on its way and seeks once, when let go', (tester) async {
    final Offset bar = await pump(tester);
    await open(tester);
    final TestGesture mouse = await tester.startGesture(
      bar + const Offset(width * 0.1, 0),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveTo(bar + const Offset(width * 0.3, 0));
    await mouse.moveTo(bar + const Offset(width * 0.75, 0));
    await settle(tester);
    expect(seeks(), isEmpty);
    expect(find.textContaining('12:30 / '), findsOneWidget);
    expect(calls.map((c) => c.$1), isNot(contains('pause')));

    // Held still for longer than the controls stay by themselves.
    await tester.pump(const Duration(seconds: 20));
    expect(find.textContaining('12:30 / '), findsOneWidget);

    await mouse.moveTo(bar + const Offset(width * 0.25, 0));
    await mouse.up();
    await settle(tester);
    expect(seeks(), [duration ~/ 4]);
    expect(shown(tester), isTrue);
  });

  testWidgets('hidden controls are not pressed: a click brings them up', (tester) async {
    final Offset bar = await pump(tester);
    await tester.tapAt(bar + const Offset(width * 0.5, 0), kind: PointerDeviceKind.mouse);
    await settle(tester);
    expect(seeks(), isEmpty);
    expect(shown(tester), isTrue);
  });

  testWidgets('the remote still winds after the mouse', (tester) async {
    final Offset bar = await pump(tester);
    await open(tester);
    await tester.tapAt(bar + const Offset(width * 0.5, 0), kind: PointerDeviceKind.mouse);
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settle(tester);
    expect(seeks(), [duration ~/ 2, duration ~/ 2 + 10000]);
  });

  for (final (LogicalKeyboardKey key, int step) in [
    (LogicalKeyboardKey.mediaTrackPrevious, -10000),
    (LogicalKeyboardKey.mediaRewind, -10000),
    (LogicalKeyboardKey.mediaTrackNext, 10000),
    (LogicalKeyboardKey.mediaFastForward, 10000),
  ]) {
    testWidgets('${key.debugName} of a remote winds', (tester) async {
      await pump(tester);
      await tester.sendKeyEvent(key);
      await settle(tester);
      expect(seeks(), [60000 + step]);

      // From a button too, and it goes on for as long as the key is held.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await settle(tester);
      calls.clear();
      await tester.sendKeyDownEvent(key);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 1));
      expect(seeks(), isEmpty);
      await tester.sendKeyUpEvent(key);
      await settle(tester);
      expect(seeks(), hasLength(1));
      final int moved = (seeks().single! as int) - (60000 + step);
      expect(moved.sign, step.sign);
      expect(moved.abs(), greaterThan(10000));
    });
  }

  testWidgets('Next and Previous switch the episode when the settings say so', (tester) async {
    // The first episode of one: there is nowhere to go, which it says instead of winding.
    final FilmVoice voice = testVoice('56', '1', '1').copyWith(seasons: const [
      Season(seasonId: '1', name: '1', episodes: [Episode(episodeId: '1', name: '1')]),
    ]);
    final List<Object?> toasts = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('lumen/toast'),
      (call) async => toasts.add(call.arguments),
    );
    await pump(tester, switches: true, voice: voice);
    for (final key in [LogicalKeyboardKey.mediaTrackNext, LogicalKeyboardKey.mediaTrackPrevious]) {
      toasts.clear();
      await tester.sendKeyEvent(key);
      await settle(tester);
      expect('$toasts', contains('No more episodes available'));
    }
    expect(seeks(), isEmpty);

    // The keys made for winding still do.
    await tester.sendKeyEvent(LogicalKeyboardKey.mediaRewind);
    await settle(tester);
    expect(seeks(), [50000]);
  });

  for (final bool switches in [false, true]) {
    testWidgets('the media session of a phone asks for episodes: $switches', (tester) async {
      const FilmVideo video = FilmVideo(streams: [FilmStream(url: '/2.mp4', quality: '720p')]);
      final FilmVoice voice = testVoice('56', '1', '1').copyWith(seasons: const [
        Season(seasonId: '1', name: '1', episodes: [
          Episode(episodeId: '1', name: '1', video: video),
          Episode(episodeId: '2', name: '2', video: video),
        ]),
      ]);
      await start(tester, switches: switches, voice: voice, isTV: false);
      expect(options['mediaSession'], isTrue);
      expect(options['episodeKeys'], switches);
      if (!switches) return;

      calls.clear();
      sink.success({'type': 'episode', 'direction': 1});
      await settle(tester);
      expect(calls.where((c) => c.$1 == 'setSource').map((c) => '${c.$2}'), [endsWith('/2.mp4')]);
    });
  }

  testWidgets('the delete key of a remote goes to the beginning', (tester) async {
    await pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await settle(tester);
    expect(seeks(), [0]);
  });
}
