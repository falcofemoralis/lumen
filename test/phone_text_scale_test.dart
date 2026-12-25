import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/widgets/phone_text_scale.dart';

void main() {
  Future<TextScaler> scalerOn(
    WidgetTester tester, {
    required Size size,
    bool enabled = true,
    TextScaler system = TextScaler.noScaling,
  }) async {
    late TextScaler scaler;
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(size: size, textScaler: system),
        child: PhoneTextScale(
          enabled: enabled,
          child: Builder(
            builder: (context) {
              scaler = MediaQuery.textScalerOf(context);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    return scaler;
  }

  testWidgets('text is as large as in the RN app', (tester) async {
    // 427 dp wide: moderateScale makes everything 1.11 times larger, in whole sizes.
    for (final Size size in const [Size(427, 952), Size(952, 427)]) {
      final TextScaler scaler = await scalerOn(tester, size: size);
      expect([10, 12, 14, 16, 20].map((s) => scaler.scale(s.toDouble())), [11, 13, 16, 18, 22]);
    }
    expect((await scalerOn(tester, size: const Size(350, 700))).scale(14), 14);
  });

  testWidgets('the text size of the system comes on top', (tester) async {
    final TextScaler scaler =
        await scalerOn(tester, size: const Size(427, 952), system: const TextScaler.linear(1.5));
    expect(scaler.scale(14), 24);
  });

  testWidgets('a TV keeps its sizes', (tester) async {
    final TextScaler scaler =
        await scalerOn(tester, size: const Size(960, 540), enabled: false);
    expect(scaler.scale(14), 14);
  });
}
