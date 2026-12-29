import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:lumen/core/config.dart';
import 'package:lumen/player/native_player.dart';
import 'package:lumen/player/phone_player_controls.dart';
import 'package:material_ui/material_ui.dart';

class _Config extends ConfigNotifier {
  _Config(this.values);

  final Map<String, Object?> values;

  @override
  DeviceConfig build() => DeviceConfig.fromStored(values);

  @override
  void set(String key, Object? value) => state = state.copyWith(key, value);
}

/// What fingers do in the player of a phone, on a screen of 900x400.
void main() {
  const MethodChannel channel = MethodChannel('lumen/player');
  late List<(String, Object?)> calls;
  late List<Object> events;
  late NativePlayer player;
  late ValueNotifier<int?> scrub;
  late ProviderContainer container;

  Future<void> pump(
    WidgetTester tester, {
    bool visible = false,
    bool locked = false,
    Map<String, Object?> config = const {},
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 400);
    addTearDown(tester.view.reset);
    calls = [];
    events = [];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add((call.method, (call.arguments as Map?)?.values.first));
      return switch (call.method) { 'getVolume' || 'getBrightness' => 0.5, _ => null };
    });
    messenger.setMockStreamHandler(
      const EventChannel('lumen/player/events'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    player = NativePlayer()
      ..status.value = const PlayerStatus(
        state: PlaybackState.ready,
        isPlaying: true,
        playWhenReady: true,
      )
      ..progress.value = const PlayerProgress(position: 60000, buffered: 90000, duration: 1000000);
    scrub = ValueNotifier(null);
    container = ProviderContainer(
      overrides: [configProvider.overrideWith(() => _Config(config))],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: PhonePlayerControls(
            player: player,
            scrub: scrub,
            visible: visible,
            locked: locked,
            isLoading: (_) => false,
            title: 'Film',
            lines: const [Text('2020')],
            quality: '720p',
            speed: 1.25,
            storyboard: null,
            hasEpisodes: true,
            topActions: [PhonePlayerAction(LucideIcons.gauge, () => events.add('speed'))],
            bottomActions: [
              for (int i = 0; i < 8; i++) PhonePlayerAction(LucideIcons.settings2, () => events.add(i)),
            ],
            onToggle: (show) => events.add(show),
            onInteraction: () {},
            onBack: () => events.add('back'),
            onLock: () => events.add('lock'),
            onPlayPause: () => events.add('play'),
            onRewind: (direction) => events.add(direction),
            onEpisode: (direction) => events.add('episode $direction'),
          ),
        ),
      ),
    ));
  }

  /// Past the wait for a second tap, the shown seconds and the clock's timer.
  Future<void> finish(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpWidget(const SizedBox());
  }

  Future<void> doubleTap(WidgetTester tester, Offset at) async {
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(at);
    await tester.pump();
  }

  testWidgets('a tap shows the controls at once', (tester) async {
    await pump(tester);
    await tester.tapAt(const Offset(200, 200));
    expect(events, [true]);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tapAt(const Offset(200, 200));
    expect(events, [true, true]);
    await finish(tester);
  });

  testWidgets('a double tap winds to its side, and the seconds add up', (tester) async {
    await pump(tester, config: {'playerRewindSeconds': 15, 'playerBackwardRewindSeconds': 5});
    await doubleTap(tester, const Offset(700, 200));
    expect(find.text('15 seconds'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    await doubleTap(tester, const Offset(700, 200));
    expect(find.text('30 seconds'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    await doubleTap(tester, const Offset(100, 200));
    expect(find.text('-5 seconds'), findsOneWidget);
    // The first tap of all showed the controls; each winding hides them.
    expect(events, [true, 1, false, 1, false, -1, false]);
    await finish(tester);
  });

  testWidgets('a second tap does not press the button under it', (tester) async {
    await pump(tester, visible: true);
    final Offset next = tester.getCenter(find.byIcon(LucideIcons.skipForward));
    // Beside the button, then on it.
    await doubleTap(tester, next + const Offset(40, 0));
    events.clear();
    await tester.tapAt(next + const Offset(40, 0));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(next);
    expect(events, [1, false]);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tapAt(next);
    expect(events.last, 'episode 1');
    await finish(tester);
  });

  testWidgets('holding plays faster, then as fast as before', (tester) async {
    await pump(tester, config: {'playerLongPressSpeed': 2});
    final TestGesture finger = await tester.startGesture(const Offset(450, 200));
    await tester.pump(const Duration(milliseconds: 600));
    expect(calls, [('setSpeed', 2.0)]);
    await finger.up();
    expect(calls.last, ('setSpeed', 1.25));
    expect(events, isEmpty);
    await finish(tester);
  });

  testWidgets('a hold taken away by the system ends too', (tester) async {
    await pump(tester);
    final TestGesture finger = await tester.startGesture(const Offset(450, 200));
    await tester.pump(const Duration(milliseconds: 600));
    await finger.cancel();
    expect(calls.last, ('setSpeed', 1.25));
    await finish(tester);
  });

  testWidgets('the lock leaves only its button', (tester) async {
    await pump(tester, visible: true, locked: true, config: {'playerVolumeGesture': true});
    await doubleTap(tester, const Offset(700, 200));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.dragFrom(const Offset(700, 250), const Offset(0, -150));
    await tester.longPressAt(const Offset(450, 200));
    await tester.tapAt(tester.getCenter(find.byIcon(LucideIcons.gauge)));
    await tester.tapAt(tester.getCenter(find.byType(PhoneSeekBar)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(calls, isEmpty);
    expect(events.where((e) => e is! bool), isEmpty);
    expect(find.byIcon(LucideIcons.arrowLeft), findsNothing);
    await tester.tap(find.byIcon(LucideIcons.lockKeyhole));
    expect(events.last, 'lock');
    await finish(tester);
  });

  testWidgets('slides are off until switched on', (tester) async {
    await pump(tester);
    await tester.dragFrom(const Offset(700, 250), const Offset(0, -150));
    await tester.pump();
    expect(calls, isEmpty);
    await finish(tester);
  });

  Future<List<String>> slide(WidgetTester tester, double x, Offset by) async {
    calls.clear();
    await tester.timedDragFrom(Offset(x, 200), by, const Duration(milliseconds: 300));
    await tester.pump(const Duration(seconds: 1));
    return [for (final (String method, _) in calls) method];
  }

  testWidgets('each side has its level, and they swap', (tester) async {
    await pump(tester, config: {
      'playerVolumeGesture': true,
      'playerBrightnessGesture': true,
      'playerSaveBrightness': true,
    });
    expect(await slide(tester, 700, const Offset(0, -150)), contains('setVolume'));
    expect(calls.last.$2, greaterThan(0.8));
    expect(await slide(tester, 100, const Offset(0, 100)), contains('setBrightness'));
    expect(calls.last.$2, lessThan(0.3));
    expect(container.read(configProvider)['playerSavedBrightness'], lessThan(0.3));

    container.read(configProvider.notifier).set('playerSwapGestureSides', true);
    await tester.pump();
    expect(await slide(tester, 100, const Offset(0, -100)), contains('setVolume'));

    // Mostly sideways, and from the very edge: Android's own.
    expect(await slide(tester, 300, const Offset(300, -40)), isEmpty);

    // Handed back to the system on the way out.
    calls.clear();
    await finish(tester);
    expect(calls, [('setBrightness', null)]);
  });

  testWidgets('one gesture alone owns the whole width', (tester) async {
    await pump(tester, config: {'playerVolumeGesture': true, 'playerSwapGestureSides': true});
    expect(await slide(tester, 100, const Offset(0, -100)), contains('setVolume'));
    expect(await slide(tester, 700, const Offset(0, -100)), contains('setVolume'));
    await finish(tester);
  });

  testWidgets('the bar winds the film when the finger lifts', (tester) async {
    await pump(tester, visible: true);
    final Rect bar = tester.getRect(find.byType(PhoneSeekBar));
    final TestGesture finger = await tester.startGesture(bar.centerLeft + const Offset(10, 0));
    await finger.moveBy(const Offset(40, 0));
    await finger.moveTo(bar.center);
    await tester.pump();
    expect(scrub.value, closeTo(500000, 2000));
    expect(calls, isEmpty);
    await finger.up();
    expect(scrub.value, isNull);
    expect(calls.single.$1, 'seekTo');
    expect(calls.single.$2, closeTo(500000, 2000));
    await finish(tester);
  });

  group('a camera at the side', () {
    /// A camera [bounds] in the screen, and the room the system asks for because of it.
    void camera(WidgetTester tester, Rect bounds, {double left = 0, double right = 0}) {
      tester.view.padding = FakeViewPadding(left: left, right: right);
      tester.view.displayFeatures = [
        DisplayFeature(
          bounds: bounds,
          type: DisplayFeatureType.cutout,
          state: DisplayFeatureState.unknown,
        ),
      ];
    }

    (double, double, double, double) edges(WidgetTester tester) {
      final Rect bar = tester.getRect(find.byType(PhoneSeekBar));
      return (
        tester.getRect(find.byIcon(LucideIcons.arrowLeft)).center.dx,
        900 - tester.getRect(find.byIcon(LucideIcons.lockKeyholeOpen)).center.dx,
        bar.left,
        900 - bar.right,
      );
    }

    testWidgets('halfway up does not move the controls, whichever side it is on', (tester) async {
      await pump(tester, visible: true);
      final plain = edges(tester);
      expect(plain.$3, 16);
      expect(plain.$4, 16);

      camera(tester, const Rect.fromLTWH(0, 180, 42, 40), left: 42);
      await tester.pump();
      expect(edges(tester), plain);

      camera(tester, const Rect.fromLTWH(858, 180, 42, 40), right: 42);
      await tester.pump();
      expect(edges(tester), plain);
      await finish(tester);
    });

    testWidgets('in a corner moves only the bar it is over', (tester) async {
      await pump(tester, visible: true);
      final plain = edges(tester);

      camera(tester, const Rect.fromLTWH(0, 10, 42, 40), left: 42);
      await tester.pump();
      expect(edges(tester), (plain.$1 + 42, plain.$2, plain.$3, plain.$4));
      await finish(tester);
    });

    testWidgets('room asked for by something else is kept', (tester) async {
      await pump(tester, visible: true);
      final plain = edges(tester);

      tester.view.padding = const FakeViewPadding(right: 48);
      await tester.pump();
      expect(edges(tester), (plain.$1, plain.$2 + 48, plain.$3, plain.$4 + 48));
      await finish(tester);
    });
  });
}
