import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumen/core/config.dart';
import 'package:lumen/core/providers.dart';
import 'package:lumen/screens/search_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

const MethodChannel _channel = MethodChannel('lumen/speech');

void main() {
  late Completer<Object?> answer;
  late List<String> calls;
  late MemoryStorage storage;

  Future<void> open(WidgetTester tester, {required bool tv}) async {
    answer = Completer();
    calls = [];
    storage = MemoryStorage();
    storage.config.save(DeviceConfig.storageKey, {'isTV': tv, 'isConfigured': true});
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call.method);
      if (call.method == 'recognize') return answer.future;
      // As the native side does.
      if (call.method == 'cancel' && !answer.isCompleted) answer.complete(null);
      return null;
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        storageProvider.overrideWithValue(storage),
        deviceProvider.overrideWithValue(testDevice),
      ],
      child: const MaterialApp(home: SearchScreen()),
    ));
    await tester.pump();
  }

  String field(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).controller!.text;
  String? hint(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).decoration!.hintText;

  Future<void> hear(WidgetTester tester, String words) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      _channel.name,
      _channel.codec.encodeMethodCall(MethodCall('words', words)),
      (_) {},
    );
    await tester.pump();
  }

  Future<void> press(WidgetTester tester) async {
    await tester.tap(find.byIcon(LucideIcons.mic));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  for (final bool tv in [true, false]) {
    final String on = tv ? 'on a TV' : 'on a phone';

    testWidgets('the words show as they are heard, pressing again ends it $on', (tester) async {
      await open(tester, tv: tv);
      await press(tester);
      expect(hint(tester), 'Listening…');
      await hear(tester, 'терми');
      await hear(tester, 'терминатор');
      expect(field(tester), 'терминатор');
      // Not searched for yet.
      expect(storage.misc.load('suggestions'), isNull);

      await press(tester);
      expect(calls, ['recognize', 'stop']);
      answer.complete('Терминатор 2');
      await tester.pump();
      await tester.pump();
      expect(field(tester), 'Терминатор 2');
      expect(hint(tester), 'Search');
      expect(storage.misc.load('suggestions'), ['Терминатор 2']);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('nothing said leaves the field as it was $on', (tester) async {
      await open(tester, tv: tv);
      tester.widget<TextField>(find.byType(TextField)).controller!.text = 'Дюна';
      await press(tester);
      expect(field(tester), '');
      answer.complete(null);
      await tester.pump();
      await tester.pump();
      expect(field(tester), 'Дюна');
      expect(storage.misc.load('suggestions'), isNull);
    });
  }

  testWidgets('typing ends the listening, and what was said is dropped', (tester) async {
    await open(tester, tv: false);
    await press(tester);
    await tester.enterText(find.byType(TextField), 'Дюна');
    expect(calls, ['recognize', 'cancel']);
    await hear(tester, 'терминатор');
    expect(field(tester), 'Дюна');
    await tester.pumpWidget(const SizedBox());
  });
}
