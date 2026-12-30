import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lumen/core/config.dart';
import 'package:lumen/core/i18n.dart';
import 'package:lumen/screens/settings/setting_tiles.dart';
import 'package:lumen/widgets/tv_button.dart';
import 'package:lumen/widgets/tv_dialog.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

/// The buttons of a dialog stay in it, whatever the language and the font size.
void main() {
  final Map<String, void Function(BuildContext)> dialogs = {
    'a setting': (page) => showSettingValueDialog(
      page,
      title: 'Provider',
      value: 'https://site',
      presets: ['https://site'],
    ),
    'a confirmation': (page) => showTvConfirm(page, title: 'Sure?'),
  };

  for (final String language in I18n.languages) {
    for (final MapEntry(key: name, value: show) in dialogs.entries) {
      testWidgets('the buttons of $name fit a narrow phone in $language', (tester) async {
        await tester.runAsync(() async {
          final MemoryStorage storage = MemoryStorage();
          await I18n.init(storage);
          await I18n.setLanguage(storage, language);
        });
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.reset);
        late BuildContext page;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [isTvProvider.overrideWithValue(false)],
            child: MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
                child: child!,
              ),
              home: Builder(
                builder: (context) {
                  page = context;
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        );
        show(page);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(TvButton), findsNWidgets(2));
        final Rect row = tester.getRect(find.byType(DialogButtons));
        for (final Element button in find.byType(TvButton).evaluate()) {
          final Rect rect = tester.getRect(find.byWidget(button.widget));
          expect(rect.left, greaterThanOrEqualTo(row.left));
          expect(rect.right, lessThanOrEqualTo(row.right));
        }
      });
    }
  }
}
