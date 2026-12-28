import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/api/rezka/rezka_api.dart';
import 'package:lumen/core/backup.dart';
import 'package:lumen/core/config.dart';
import 'package:lumen/core/i18n.dart';
import 'package:lumen/core/ordering.dart';
import 'package:lumen/core/providers.dart';
import 'package:lumen/player/player_storage.dart';
import 'package:lumen/screens/settings/reorder_dialog.dart';
import 'package:lumen/screens/settings/setting_tiles.dart';
import 'package:lumen/theme.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

class _NoApi implements RezkaApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('every language has every string, with the same placeholders', () {
    Map<String, String> load(String language) =>
        (jsonDecode(File('assets/i18n/$language.json').readAsStringSync()) as Map).cast();
    final RegExp placeholder = RegExp(r'\{\{\w+\}\}');
    List<String> placeholders(String text) =>
        [for (final m in placeholder.allMatches(text)) m[0]!]..sort();
    final Map<String, String> en = load('en');
    for (final String language in I18n.languages) {
      final Map<String, String> strings = load(language);
      expect(strings.keys.toSet(), en.keys.toSet(), reason: language);
      for (final MapEntry<String, String> e in strings.entries) {
        expect(placeholders(e.value), placeholders(en[e.key]!), reason: '$language: ${e.key}');
      }
    }
  });

  test('an order of items, and what it does not know of', () {
    String self(String id) => id;
    expect(inOrder(['a', 'b', 'c'], const [], self), ['a', 'b', 'c']);
    expect(inOrder(['a', 'b', 'c'], ['c', 'a', 'b'], self), ['c', 'a', 'b']);
    expect(inOrder(['a', 'b', 'c'], [''], self), ['a', 'b', 'c']);
    expect(inOrder(['a', 'b', 'c'], ['c', 'gone', 'a', 'a'], self), ['c', 'a', 'b']);
    expect(inOrder(['new', 'a', 'b'], ['b', 'a'], self), ['new', 'b', 'a']);
  });

  test('the tab to start on', () {
    const List<String> tabs = ['Home', 'Search', 'Downloads'];
    expect(startRoute('Home', tabs, const [], const ['Search']), 'Home');
    expect(startRoute('Home', tabs, const [], const ['Home']), 'Search');
    expect(startRoute('Home', tabs, const ['Downloads', 'Home', 'Search'], const ['Home']),
        'Downloads');
    expect(startRoute('Home', tabs, const [], tabs), 'Account');
    expect(startRoute('Settings', tabs, const [], const ['Home']), 'Settings');
  });

  test('a reset film has no progress', () {
    final MemoryStorage storage = MemoryStorage();
    final PlayerStorage player = PlayerStorage(storage);
    player.save('7', testVoice('56', '1', '2'), 100, 10);
    player.save('8', testVoice('56', '1', '2'), 100, 10);
    player.reset('7', DateTime.now());
    expect(player.hasProgress('7'), isFalse);
    expect(player.lastWatched('7'), isNull);
    expect(player.resumeTime('7', testVoice('56', '1', '2')), 0);
    expect(player.hasProgress('8'), isTrue);
  });

  test('accents: the standard one changes nothing, others are made once', () {
    expect(AccentColor.of(null), AccentColor.standard);
    expect(AccentColor.of('#123456'), AccentColor.standard);
    expect(AppPalette.dark.withAccent(AccentColor.standard), same(AppPalette.dark));
    final AppPalette green = AppPalette.dark.withAccent(AccentColor.green);
    expect(green, same(AppPalette.dark.withAccent(AccentColor.green)));
    expect(green.secondary, AccentColor.green.color);
    expect(green.background, AppPalette.dark.background);
  });

  test('text stays readable on what an accent colors', () {
    double contrast(Color a, Color b) {
      final List<double> l = [a.computeLuminance(), b.computeLuminance()]..sort();
      return (l[1] + 0.05) / (l[0] + 0.05);
    }

    for (final AccentColor accent in AccentColor.values) {
      for (final AppPalette theme in [AppPalette.dark, AppPalette.light]) {
        final AppPalette p = theme.withAccent(accent);
        expect(contrast(p.primary, p.text), greaterThan(4.5), reason: '$accent ${p.isDark}');
        expect(contrast(p.tertiary, p.textOnTertiary), greaterThan(4.5), reason: '$accent ${p.isDark}');
      }
    }
  });

  test('backup: the history and the progress are carried over', () async {
    final Map<String, Object?> film = {
      'filmId': '7',
      'lastVoiceId': '56',
      'voices': {
        '56': {
          'lastSeasonId': '1',
          'lastEpisodeId': '2',
          'timestamps': {
            '1-2': {'time': 61.5, 'progress': 4.2, 'deviceId': 'other'},
          },
        },
      },
    };
    final Map<String, Object?> watched = {
      'id': '7', 'link': '/films/7.html', 'poster': '', 'title': 'Film', 'updatedAt': 5, 'isWatched': false, //
    };
    BackupService service(MemoryStorage storage) =>
        BackupService(storage: storage, api: _NoApi(), player: PlayerStorage(storage));

    final MemoryStorage from = MemoryStorage();
    from.player.save('playerTime-7', film);
    from.player.saveString('playerQuality', '1080p');
    from.localLibrary.save('localHistory', [watched, {'id': 'broken'}]);
    final BackupService source = service(from);
    expect(source.count(BackupSection.playerTime), 1);
    expect(source.count(BackupSection.watchHistory), 1);
    final String text = source.export(
      const [BackupSection.watchHistory, BackupSection.playerTime],
      appVersion: '2',
    );

    final MemoryStorage to = MemoryStorage();
    to.player.save('playerTime-1', {'filmId': '1', 'voices': <String, Object?>{}});
    to.player.saveString('playerQuality', '480p');
    await service(to).apply(Backup.parse(text)!);
    expect(to.player.load('playerTime-7'), film);
    expect(to.player.keys, isNot(contains('playerTime-1')), reason: 'replaced, not added to');
    expect(to.player.loadString('playerQuality'), '480p');
    expect(to.localLibrary.load('localHistory'), [watched]);
  });

  test('backup: broken progress is left out', () {
    expect(sanitizePlayerTime('x'), isNull);
    expect(
      sanitizePlayerTime([
        {'filmId': 7, 'voices': <String, Object?>{}},
        {
          'filmId': '8',
          'lastVoiceId': 5,
          'voices': {
            'a': 'x',
            'b': {
              'lastSeasonId': 1,
              'timestamps': {'0': {'time': 'x', 'progress': 1}, '1-1': {'time': 1, 'progress': 1}},
            },
          },
        },
      ]),
      [
        {
          'filmId': '8',
          'lastVoiceId': null,
          'voices': {
            'b': {
              'lastEpisodeId': null,
              'timestamps': {'1-1': {'time': 1, 'progress': 1}},
            },
          },
        },
      ],
    );
  });

  Future<List<List<String>>> open(
    WidgetTester tester, {
    required bool isTV,
    ValueChanged<List<String>>? onHidden,
  }) async {
    final MemoryStorage storage = MemoryStorage();
    storage.config.save(DeviceConfig.storageKey, {'isConfigured': true, 'isTV': isTV});
    final List<List<String>> reported = [];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        storageProvider.overrideWithValue(storage),
        deviceProvider.overrideWithValue(testDevice),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Center(
            child: TextButton(
              autofocus: true,
              onPressed: () => showSettingReorder(
                context,
                title: 'Order',
                items: const [
                  (id: 'a', label: 'Aa', icon: null),
                  (id: 'b', label: 'Bb', icon: null),
                  (id: 'c', label: 'Cc', icon: null),
                ],
                order: const [],
                onChanged: reported.add,
                hidden: const ['c'],
                hiddenByDefault: const ['c'],
                locked: const {'b'},
                onHiddenChanged: onHidden,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return reported;
  }

  testWidgets('reorder with a remote: pick up, move, put down', (tester) async {
    final List<List<String>> reported = await open(tester, isTV: true);
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    // Without anything held the keys only move the focus.
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.enter);
    await press(LogicalKeyboardKey.arrowUp);
    await press(LogicalKeyboardKey.arrowUp);
    await press(LogicalKeyboardKey.enter);
    expect(reported, [['b', 'a', 'c']]);

    // The focus went along: the same item goes back.
    await press(LogicalKeyboardKey.enter);
    await press(LogicalKeyboardKey.arrowDown);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(reported.last, isEmpty, reason: 'the default order again');
    expect(find.text('Bb'), findsOneWidget, reason: 'Back only put it down');

    // Up from the last one leads to the one above it now, not to where focus was before.
    await press(LogicalKeyboardKey.arrowUp);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.enter);
    await press(LogicalKeyboardKey.arrowUp);
    await press(LogicalKeyboardKey.enter);
    expect(reported.last, ['a', 'c', 'b']);
    await press(LogicalKeyboardKey.arrowUp);
    await press(LogicalKeyboardKey.enter);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.enter);
    expect(reported.last, ['c', 'a', 'b']);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Bb'), findsNothing);
  });

  testWidgets('tabs on and off with a remote', (tester) async {
    List<String>? hidden;
    final List<List<String>> reported =
        await open(tester, isTV: true, onHidden: (ids) => hidden = ids);
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    expect(find.byType(SettingToggle), findsNWidgets(2), reason: 'one is locked');
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.enter);
    expect(hidden, unorderedEquals(['a', 'c']));
    await press(LogicalKeyboardKey.enter);
    expect(hidden, ['c']);
    // Past the locked one, which has no switch.
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.enter);
    expect(hidden, isEmpty);
    expect(reported, isEmpty, reason: 'the order is left alone');
    // Moving still works next to the switches.
    await press(LogicalKeyboardKey.arrowLeft);
    await press(LogicalKeyboardKey.enter);
    await press(LogicalKeyboardKey.arrowUp);
    await press(LogicalKeyboardKey.enter);
    expect(reported, [['a', 'c', 'b']]);

    await tester.tap(find.text('Default'));
    await tester.pumpAndSettle();
    expect(reported.last, isEmpty);
    expect(hidden, ['c']);
  });

  testWidgets('tabs on and off on a phone', (tester) async {
    List<String>? hidden;
    final List<List<String>> reported =
        await open(tester, isTV: false, onHidden: (ids) => hidden = ids);
    await tester.tap(find.byType(SettingToggle).first);
    await tester.pumpAndSettle();
    expect(hidden, unorderedEquals(['a', 'c']));
    expect(reported, isEmpty);
  });

  testWidgets('reorder on a phone: drag', (tester) async {
    final List<List<String>> reported = await open(tester, isTV: false);
    await tester.timedDrag(find.text('Aa'), const Offset(0, 100), const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(reported, [['b', 'c', 'a']]);
  });
}
