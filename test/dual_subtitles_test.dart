import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/api/models.dart';
import 'package:lumen/core/config.dart';
import 'package:lumen/player/subtitle_choice.dart';
import 'package:lumen/player/subtitle_style.dart';
import 'package:lumen/widgets/subtitle_style_panel.dart';
import 'package:material_ui/material_ui.dart';

class _Config extends ConfigNotifier {
  _Config(this.values);

  final Map<String, Object?> values;

  @override
  DeviceConfig build() => DeviceConfig.fromStored(values);

  @override
  void set(String key, Object? value) => state = state.copyWith(key, value);
}

Subtitle _subtitle(String code, {bool isDefault = false, String? url}) =>
    Subtitle(name: code, languageCode: code, url: url ?? 'https://x/$code.vtt', isDefault: isDefault);

FilmVideo _video(List<Subtitle> subtitles) => FilmVideo(streams: const [], subtitles: subtitles);

(String?, String?) _codes(SubtitleChoice choice) =>
    (choice.main?.languageCode, choice.second?.languageCode);

void main() {
  final FilmVideo video = _video([_subtitle('ru', isDefault: true), _subtitle('uk'), _subtitle('en')]);

  group('the choice', () {
    test('with one subtitle is the one the site marks, whatever was picked before', () {
      final DeviceConfig config =
          DeviceConfig.fromStored({kMainSubtitleKey: 'en', kSecondSubtitleKey: 'uk'});
      expect(_codes(chooseSubtitles(video, config)), ('ru', null));
      expect(_codes(chooseSubtitles(_video([_subtitle('en')]), config)), (null, null));
    });

    test('with two is the languages last picked', () {
      final DeviceConfig config = DeviceConfig.fromStored(
          {'playerDualSubtitles': true, kMainSubtitleKey: 'en', kSecondSubtitleKey: 'uk'});
      expect(_codes(chooseSubtitles(video, config)), ('en', 'uk'));
      expect(_codes(chooseSubtitles(video, config, mainOff: true)), (null, 'uk'));
      // Not every episode has them all.
      expect(
          _codes(chooseSubtitles(_video([_subtitle('ru', isDefault: true), _subtitle('uk')]), config)),
          ('ru', 'uk'));
      expect(
          _codes(chooseSubtitles(_video([_subtitle('en'), _subtitle('uk', url: '')]), config)),
          ('en', null));
    });

    test('is never the same one twice', () {
      final DeviceConfig config =
          DeviceConfig.fromStored({'playerDualSubtitles': true, kSecondSubtitleKey: 'ru'});
      expect(_codes(chooseSubtitles(video, config)), ('ru', null));
    });
  });

  test('the two are styled apart', () {
    final DeviceConfig config = DeviceConfig.fromStored({
      'playerSubtitlesCustomStyle': true,
      'playerSubtitlesColor': '#00FFFF',
      'playerSubtitlesSizeScale': 1,
    });
    expect(secondSubtitleStyleOf(config), isNull);

    final DeviceConfig dual = config.copyWith('playerDualSubtitles', true);
    final Map<String, Object?> second = secondSubtitleStyleOf(dual)!;
    expect(subtitleStyleOf(dual)!['foregroundColor'], '#00FFFF');
    expect(second['foregroundColor'], '#FFFF00');
    expect(second['textSizeFraction'], closeTo(0.0533 * 0.85, 1e-9));
    expect(second['arrangement'], 'above');
    // Every default is one of the values offered.
    for (final SubtitleStyleSetting setting in secondSubtitleStyleSettings()) {
      expect(setting.selectedIn(DeviceConfig.fromStored(null)), isNot(-1), reason: setting.key);
    }
  });

  test('every language has the strings', () {
    final List<Map<String, dynamic>> all = [
      for (final String language in ['en', 'ru', 'uk', 'es'])
        jsonDecode(File('assets/i18n/$language.json').readAsStringSync()) as Map<String, dynamic>,
    ];
    for (final String key in [
      'Two subtitles at once', 'Second subtitles', 'Main subtitles', 'Above the main ones',
      'Below the main ones', 'At the top of the picture', 'The second subtitles failed to load',
      'Size', 'Color', 'Background', 'Letter outline', 'Position', 'Offset',
      'From the main subtitles, or from the top of the picture.',
      'The list of subtitles in the player gets a second one. The languages picked are remembered.',
    ]) {
      expect(all.every((strings) => strings.containsKey(key)), isTrue, reason: key);
    }
  });

  group('the style panel', () {
    late ProviderContainer container;

    Future<void> open(WidgetTester tester, Size size, {bool hasMain = true, bool hasSecond = true}) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      container = ProviderContainer(overrides: [
        configProvider.overrideWith(() => _Config({'isTV': true, 'playerDualSubtitles': true})),
      ]);
      addTearDown(container.dispose);
      late BuildContext at;
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: Builder(builder: (context) {
          at = context;
          return const SizedBox.expand();
        })),
      ));
      showSubtitleStylePanel(at, hasMain: hasMain, hasSecond: hasSecond, onChanged: () {});
      await tester.pumpAndSettle();
    }

    testWidgets('goes over to the second one, and changes only that', (tester) async {
      await open(tester, const Size(960, 540));
      expect(find.text('Main subtitles'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('Second subtitles'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(container.read(configProvider)['playerSecondSubtitlesArrangement'], 'below');
      expect(container.read(configProvider)['playerSubtitlesBottomOffset'], 0.08);
    });

    testWidgets('fits a phone held sideways, down to its last row', (tester) async {
      await open(tester, const Size(780, 340));
      expect(tester.takeException(), isNull);
      for (int i = 0; i < 7; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
      }
      expect(tester.getRect(find.text('Subtitles position')).bottom, lessThan(320));
    });

    testWidgets('says that it is the second one when only that can be styled', (tester) async {
      await open(tester, const Size(960, 540), hasMain: false);
      expect(find.text('Second subtitles'), findsOneWidget);
      expect(find.text('Subtitles style'), findsNothing);
      expect(find.text('Position'), findsOneWidget);
    });

    testWidgets('has nothing to pick with one subtitle', (tester) async {
      await open(tester, const Size(960, 540), hasSecond: false);
      expect(find.text('Main subtitles'), findsNothing);
      expect(find.text('Subtitles size'), findsOneWidget);
    });
  });
}
