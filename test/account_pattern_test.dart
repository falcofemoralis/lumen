import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/api/models.dart';
import 'package:lumen/core/config.dart';
import 'package:lumen/core/providers.dart';
import 'package:lumen/screens/account_screen.dart';
import 'package:lumen/widgets/account_pattern.dart';
import 'package:lumen/widgets/account_pattern_touch.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

void main() {
  late MemoryStorage storage;

  Future<void> pump(WidgetTester tester, {bool shown = true, int? premiumDays}) =>
      tester.pumpWidget(
        ProviderScope(
          overrides: [
            storageProvider.overrideWithValue(storage),
            deviceProvider.overrideWithValue(testDevice),
          ],
          child: MaterialApp(
            home: TickerMode(
              enabled: shown,
              child: PatternTouchArea(
                child: Center(
                  child: ProfileAvatar(
                    profile: Profile(
                        id: '1', name: 'me', email: '', avatar: '', premiumDays: premiumDays),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  void configure({required bool isTV, bool? pattern}) {
    storage = MemoryStorage();
    storage.config.save(
        DeviceConfig.storageKey, {'isConfigured': true, 'isTV': isTV, 'accountPattern': ?pattern});
  }

  /// Whether anything is still drawn some seconds later.
  Future<bool> moves(WidgetTester tester) async {
    for (int i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 100));
    // The timer of the endless movement asks for a frame only when it fires.
    bool asked = tester.binding.hasScheduledFrame;
    await tester.binding.delayed(const Duration(milliseconds: 100));
    asked |= tester.binding.hasScheduledFrame;
    return asked;
  }

  testWidgets('no pattern when it is turned off', (tester) async {
    configure(isTV: false, pattern: false);
    await pump(tester);
    expect(find.byType(AccountAvatar), findsOneWidget);
    expect(find.byType(AccountPattern), findsNothing);
  });

  testWidgets('a TV draws nothing more once it has opened', (tester) async {
    configure(isTV: true);
    await pump(tester);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isTrue);
    expect(await moves(tester), isFalse);
  });

  testWidgets('on a phone it moves only while it is seen', (tester) async {
    configure(isTV: false);
    await pump(tester);
    expect(await moves(tester), isTrue);
    await pump(tester, shown: false);
    expect(await moves(tester), isFalse);
    await pump(tester);
    expect(await moves(tester), isTrue);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    expect(await moves(tester), isFalse);
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    expect(await moves(tester), isTrue);
  });

  testWidgets('it is as large as the avatar, and knows of premium', (tester) async {
    configure(isTV: true);
    await pump(tester, premiumDays: 3);
    expect(tester.getSize(find.byType(AccountPattern)), const Size.square(96));
    expect(tester.widget<AccountPattern>(find.byType(AccountPattern)).isPremium, isTrue);
    await pump(tester, premiumDays: 0);
    expect(tester.widget<AccountPattern>(find.byType(AccountPattern)).isPremium, isFalse);
  });

  testWidgets('the icons make way for a finger and come back', (tester) async {
    configure(isTV: false);
    await pump(tester);
    /// Frames asked for at the screen's rate, and not by the slow timer.
    int frames() => tester.binding.transientCallbackCount;
    await tester.pump(const Duration(milliseconds: 100));
    for (int i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(frames(), 0);
    final Offset middle = tester.getCenter(find.byType(AccountPattern));

    final TestGesture gesture = await tester.startGesture(middle - const Offset(90, 40));
    expect(frames(), 1);
    await gesture.moveBy(const Offset(30, -20));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up();
    for (int i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(frames(), 0);

    // Below are the page's buttons.
    await tester.tapAt(middle + const Offset(0, 200));
    expect(frames(), 0);

    // Gone from the page with the finger still on it.
    final TestGesture held = await tester.startGesture(middle);
    await pump(tester, shown: false);
    await tester.pump(const Duration(milliseconds: 16));
    expect(frames(), 0);
    await held.up();
    await tester.pumpWidget(const SizedBox());
  });

  test('springs: away from the finger, further the nearer it is, and back', () {
    final IconSprings springs =
        IconSprings(const [Offset(20, 0), Offset(-60, 0), Offset(0, 300), Offset.zero]);
    void run(double seconds) {
      for (double t = 0; t < seconds; t += 1 / 60) {
        springs.advance(1 / 60);
      }
    }

    springs.press(Offset.zero);
    run(0.05);
    expect(springs.shiftOf(0).dx, greaterThan(5));
    run(3);
    expect(springs.advance(1 / 60), isFalse);
    expect(springs.shiftOf(0).dx, greaterThan(-springs.shiftOf(1).dx));
    expect(springs.shiftOf(1).dx, lessThan(-5));
    expect(springs.shiftOf(2), Offset.zero);
    expect(springs.shiftOf(3).isFinite, isTrue);

    springs.finger = null;
    run(3);
    expect(springs.advance(1 / 60), isFalse);
    for (int i = 0; i < 4; i++) {
      expect(springs.shiftOf(i), Offset.zero);
    }
  });
}
