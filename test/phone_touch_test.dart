import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:lumen/tv/tv_focusable.dart';
import 'package:lumen/widgets/phone_poster_row.dart';
import 'package:lumen/widgets/phone_sheet.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const Key box = ValueKey('box');

  Widget focusable({VoidCallback? onSelect, VoidCallback? onLongSelect}) => MaterialApp(
        home: Center(
          child: TvFocusable(
            onSelect: onSelect,
            onLongSelect: onLongSelect,
            ripple: const BorderRadius.all(Radius.circular(8)),
            builder: (context, focused) => const SizedBox(key: box, width: 120, height: 40),
          ),
        ),
      );

  testWidgets('a rippling widget is tapped and held, and keeps its size', (tester) async {
    touchRipples = true;
    addTearDown(() => touchRipples = false);
    int taps = 0;
    int holds = 0;
    await tester.pumpWidget(focusable(onSelect: () => taps++, onLongSelect: () => holds++));
    expect(find.byType(InkWell), findsOneWidget);
    expect(tester.getSize(find.byType(InkWell)), const Size(120, 40));
    await tester.tap(find.byKey(box), warnIfMissed: false);
    await tester.longPress(find.byKey(box), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect((taps, holds), (1, 1));
  });

  testWidgets('a TV has no ripple', (tester) async {
    int taps = 0;
    await tester.pumpWidget(focusable(onSelect: () => taps++));
    expect(find.byType(InkWell), findsNothing);
    await tester.tap(find.byKey(box), warnIfMissed: false);
    expect(taps, 1);
  });

  testWidgets("a row's buttons do not open the film", (tester) async {
    int opened = 0;
    int removed = 0;
    await tester.pumpWidget(MaterialApp(
      home: Align(
        alignment: Alignment.topCenter,
        child: PhonePosterRow(
          poster: '',
          onTap: () => opened++,
          actions: [PhoneRowButton(icon: LucideIcons.trash2, label: 'Remove', onTap: () => removed++)],
          children: const [Text('Film')],
        ),
      ),
    ));
    await tester.tap(find.byIcon(LucideIcons.trash2));
    expect((opened, removed), (0, 1));
    await tester.tap(find.text('Film'));
    expect((opened, removed), (1, 1));
  });

  testWidgets('a form is as tall as it needs and above the keyboard', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(411, 890);
    addTearDown(tester.view.reset);
    late BuildContext page;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        page = context;
        return const SizedBox.expand();
      }),
    ));
    showPhoneForm<void>(
      page,
      builder: (context) => const SizedBox(key: ValueKey('form'), height: 300, width: double.infinity),
    );
    await tester.pumpAndSettle();
    final Finder form = find.byKey(const ValueKey('form'));
    expect(tester.getBottomLeft(form).dy, 890);
    expect(tester.getSize(form).height, 300);
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getBottomLeft(form).dy, 570);
  });
}
