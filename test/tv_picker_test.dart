import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/player/player_utils.dart';
import 'package:lumen/widgets/tv_picker.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<double Function()> open(WidgetTester tester, {required int count, String? selected}) async {
    await tester.pumpWidget(MaterialApp(
      home: TvSidePanel(
        child: TvOptionList<String>(
          title: 'Speed',
          options: [for (int i = 0; i < count; i++) TvPickerOption('row $i', 'row $i')],
          selected: selected,
          onSelect: (_) {},
        ),
      ),
    ));
    return () => tester.widget<ListView>(find.byType(ListView)).controller!.offset;
  }

  testWidgets('five rows, opened with the selected one in the middle', (tester) async {
    final offset = await open(tester, count: 12, selected: 'row 6');
    expect(tester.getSize(find.byType(ListView)).height, 5 * kTvListRowHeight);
    expect(offset(), 4 * kTvListRowHeight);
    // Nothing moves once it is open.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(offset(), 4 * kTvListRowHeight);
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(offset(), 5 * kTvListRowHeight);
  });

  testWidgets('a short list is only as high as its rows', (tester) async {
    final offset = await open(tester, count: 3, selected: 'row 2');
    expect(tester.getSize(find.byType(ListView)).height, 3 * kTvListRowHeight);
    expect(offset(), 0);
  });

  testWidgets('the ends of the list are not scrolled past', (tester) async {
    final offset = await open(tester, count: 12, selected: 'row 11');
    expect(offset(), 7 * kTvListRowHeight);
  });

  testWidgets('on a phone it is in the middle, or at the right when held sideways', (tester) async {
    Future<Rect> show(Size size) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      await tester.pumpWidget(MaterialApp(
        key: ValueKey(size),
        home: PhonePanel(
          child: TvOptionList<String>(
            title: 'Quality',
            phone: true,
            options: [for (int i = 0; i < 12; i++) TvPickerOption('row $i', 'row $i')],
            selected: 'row 6',
            onSelect: (_) {},
          ),
        ),
      ));
      expect(tester.getSize(find.byType(ListView)).height, 5 * kTvListRowHeight);
      return tester.getRect(find.byType(Material).last);
    }

    addTearDown(tester.view.reset);
    final Rect upright = await show(const Size(400, 900));
    expect((upright.left, upright.right), (8, 392));
    final Rect sideways = await show(const Size(900, 400));
    expect((sideways.left, sideways.right), (490, 810));
  });

  test('the clock of the player has the date', () {
    final DateTime time = DateTime(2026, 12, 24, 21, 5);
    expect(formatClockDate(time, language: 'ru'), 'чт 24 дек. 21:05');
    expect(formatClockDate(time, language: 'uk'), 'чт 24 груд. 21:05');
    expect(formatClockDate(time, language: 'en'), 'Thu 24 Dec 21:05');
  });
}
