import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/widgets/tv_button.dart';
import 'package:lumen/widgets/tv_text_field.dart';
import 'package:material_ui/material_ui.dart';

/// The remote and the on-screen keyboard: which of them the D-pad is for.
void main() {
  const MethodChannel ime = MethodChannel('lumen/ime');

  /// What the system says of the keyboard; null: Android 10, which says nothing.
  bool? shown;
  final FocusNode button = FocusNode();
  final GlobalKey<TvTextFieldState> field = GlobalKey();

  Future<void> report(WidgetTester tester, bool visible) async {
    shown = visible;
    // Answered only half a second later: not waited for.
    tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      ime.name,
      ime.codec.encodeMethodCall(MethodCall('visibility', visible)),
      (_) {},
    );
    await tester.pump();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pump();
    await tester.pump();
  }

  /// OK on the field.
  Future<void> open(WidgetTester tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(ime, (call) async => shown);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(ime, null));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Row(
          children: [
            SizedBox(
              width: 300,
              child: TvTextField(key: field, controller: TextEditingController(), autofocus: true),
            ),
            TvButton(label: 'Search', focusNode: button, onPressed: () {}),
          ],
        ),
      ),
    ));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.select);
    expect(field.currentState!.editing, isTrue);
  }

  setUp(() => shown = null);

  testWidgets('the D-pad does not end the typing while the keyboard is opening', (tester) async {
    shown = false;
    await open(tester);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(seconds: 2));
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(field.currentState!.editing, isTrue);
    expect(button.hasFocus, isFalse);
  });

  testWidgets('nor when an open keyboard lets a key through', (tester) async {
    await open(tester);
    await report(tester, true);
    await tester.pump(const Duration(seconds: 10));
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(field.currentState!.editing, isTrue);
  });

  testWidgets('it moves on once the keyboard is closed', (tester) async {
    await open(tester);
    await report(tester, true);
    await report(tester, false);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(field.currentState!.editing, isFalse);
    expect(button.hasFocus, isTrue);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('and on Android 10, once it had the time to open', (tester) async {
    await open(tester);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(field.currentState!.editing, isTrue);
    await tester.pump(const Duration(seconds: 5));
    await press(tester, LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(field.currentState!.editing, isFalse);
    expect(button.hasFocus, isTrue);
  });
}
