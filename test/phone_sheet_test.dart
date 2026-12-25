import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/widgets/phone_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// The comment form is a sheet's footer: the keyboard must not cover it.
void main() {
  Future<void> check(WidgetTester tester, Size size, double keyboard) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    late BuildContext page;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        page = context;
        return const SizedBox.expand();
      }),
    ));
    showPhoneSheet<void>(
      page,
      title: 'Comments',
      builder: (context, controller) => ListView.builder(
        controller: controller,
        itemBuilder: (context, index) => SizedBox(height: 80, child: Text('$index')),
      ),
      footer: const SizedBox(key: ValueKey('form'), height: 110, width: double.infinity),
    );
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.byKey(const ValueKey('form'))).dy, size.height);

    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getBottomLeft(find.byKey(const ValueKey('form'))).dy,
        moreOrLessEquals(size.height - keyboard));
  }

  testWidgets('the footer stays above the keyboard', (tester) =>
      check(tester, const Size(411, 890), 320));
  testWidgets('also with the phone on its side', (tester) =>
      check(tester, const Size(890, 411), 230));
}
